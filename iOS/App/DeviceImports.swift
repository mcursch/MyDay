import EventKit
import Foundation
import HealthKit
import MyDayCore

struct ImportWindow {
    let first: Date
    let last: Date
    /// Midnight after `last`.
    var end: Date { Calendar.current.date(byAdding: .day, value: 1, to: last)! }

    init(daysBack: Int, daysAhead: Int) {
        let today = Calendar.current.startOfDay(for: .now)
        first = Calendar.current.date(byAdding: .day, value: -daysBack, to: today)!
        last = Calendar.current.date(byAdding: .day, value: daysAhead, to: today)!
    }
}

enum DeviceImportError: LocalizedError {
    case healthUnavailable, calendarDenied, noCalendar

    var errorDescription: String? {
        switch self {
        case .healthUnavailable: "Apple Health is not available on this device."
        case .calendarDenied: "Calendar access is off. Allow full access in Settings > Apps > MyDay."
        case .noCalendar: "This iPhone has no calendar that MyDay can add events to."
        }
    }
}

@MainActor
enum CalendarImporter {
    static func requestAccess() async throws {
        guard try await CalendarSync.shared.store.requestFullAccessToEvents() else { throw DeviceImportError.calendarDenied }
        CalendarSync.shared.store.reset() // A store opened before access was granted can keep looking empty.
    }

    static func items(in window: ImportWindow, server: URL) throws -> [ImportedItem] {
        guard EKEventStore.authorizationStatus(for: .event) == .fullAccess else { throw DeviceImportError.calendarDenied }
        let store = CalendarSync.shared.store
        let calendars = store.calendars(for: .event).filter { $0.type != .birthday }
        guard !calendars.isEmpty else { return [] }
        let predicate = store.predicateForEvents(withStart: window.first, end: window.end, calendars: calendars)
        // Show every occurrence in the next month; after that, one per repeating event is enough.
        let soon = Calendar.current.date(byAdding: .day, value: 31, to: .now)!
        var series: Set<String> = []
        let events = store.events(matching: predicate).sorted { $0.startDate < $1.startDate }.filter { event in
            guard event.status != .canceled, !CalendarSync.shared.isLinked(event, server: server) else { return false }
            return series.insert(event.calendarItemIdentifier).inserted || event.startDate < soon
        }
        return events.prefix(5000).map { event in
            // Occurrences of a repeating event share an identifier, so the start time is part of the key.
            let key = "\(event.calendarItemIdentifier)|\(Int(event.startDate.timeIntervalSince1970))"
            let detail = [event.calendar.title, event.location ?? ""].filter { !$0.isEmpty }.joined(separator: " · ")
            return ImportedItem(externalId: key, kind: "event", title: event.title ?? "Untitled", detail: detail,
                                day: max(event.startDate, window.first), start: event.startDate, end: event.endDate,
                                allDay: event.isAllDay)
        }
    }
}

enum HealthImporter {
    private static let store = HKHealthStore()
    private static let steps = HKQuantityType(.stepCount)
    private static let energy = HKQuantityType(.activeEnergyBurned)
    private static let restingRate = HKQuantityType(.restingHeartRate)
    private static let variability = HKQuantityType(.heartRateVariabilitySDNN)
    private static let sleep = HKCategoryType(.sleepAnalysis)

    /// iOS never reveals whether reading was denied; a denied type simply returns no samples.
    static func requestAccess() async throws {
        guard HKHealthStore.isHealthDataAvailable() else { throw DeviceImportError.healthUnavailable }
        try await store.requestAuthorization(toShare: [], read: [HKWorkoutType.workoutType(), steps, energy, restingRate, variability, sleep])
    }

    static func items(in window: ImportWindow) async throws -> [ImportedItem] {
        let range = HKQuery.predicateForSamples(withStart: window.first, end: window.end, options: .strictEndDate)
        let workouts = try await HKSampleQueryDescriptor(predicates: [.workout(range)], sortDescriptors: []).result(for: store)
        var items = workouts.filter { $0.startDate >= window.first }.map { workout in
            var data = ["minutes": workout.duration / 60]
            if let burned = workout.statistics(for: energy)?.sumQuantity() { data["kcal"] = burned.doubleValue(for: .kilocalorie()) }
            return ImportedItem(externalId: workout.uuid.uuidString, kind: "workout", title: workout.workoutActivityType.label,
                                detail: workout.sourceRevision.source.name, day: workout.startDate,
                                start: workout.startDate, end: workout.endDate, data: data)
        }

        var days: [Date: [String: Double]] = [:]
        let bpm = HKUnit.count().unitDivided(by: .minute())
        let metrics: [(String, HKQuantityType, HKStatisticsOptions, HKUnit)] = [
            ("steps", steps, .cumulativeSum, .count()), ("kcal", energy, .cumulativeSum, .kilocalorie()),
            ("rhr", restingRate, .discreteAverage, bpm), ("hrv", variability, .discreteAverage, .secondUnit(with: .milli))]
        for (name, type, options, unit) in metrics {
            let collection = try await HKStatisticsCollectionQueryDescriptor(
                predicate: .quantitySample(type: type, predicate: range), options: options,
                anchorDate: window.first, intervalComponents: DateComponents(day: 1)).result(for: store)
            for statistics in collection.statistics() {
                let quantity = options == .cumulativeSum ? statistics.sumQuantity() : statistics.averageQuantity()
                if let quantity { days[Calendar.current.startOfDay(for: statistics.startDate), default: [:]][name] = quantity.doubleValue(for: unit) }
            }
        }

        let asleep = Set(HKCategoryValueSleepAnalysis.allAsleepValues.map(\.rawValue))
        let nights = try await HKSampleQueryDescriptor(predicates: [.categorySample(type: sleep, predicate: range)], sortDescriptors: [])
            .result(for: store).filter { asleep.contains($0.value) }
        // Sleep between 6 PM and 6 PM belongs to the day you wake up.
        let byDay = Dictionary(grouping: nights) { Calendar.current.startOfDay(for: $0.endDate.addingTimeInterval(6 * 3600)) }
        for (day, samples) in byDay where day < window.end {
            days[day, default: [:]]["sleep"] = mergedDuration(samples.map { DateInterval(start: $0.startDate, end: $0.endDate) }) / 60
        }
        items += days.map { day, data in
            ImportedItem(externalId: "day-\(Expense.day(from: day))", kind: "health", title: "Daily health", day: day, data: data)
        }
        return items
    }
}

private extension HKWorkoutActivityType {
    var label: String {
        switch self {
        case .running: "Run"
        case .walking: "Walk"
        case .cycling: "Ride"
        case .hiking: "Hike"
        case .swimming: "Swim"
        case .yoga: "Yoga"
        case .rowing: "Row"
        case .elliptical: "Elliptical"
        case .pilates: "Pilates"
        case .traditionalStrengthTraining, .functionalStrengthTraining: "Strength training"
        case .highIntensityIntervalTraining: "HIIT"
        case .coreTraining: "Core training"
        case .tennis: "Tennis"
        case .basketball: "Basketball"
        case .soccer: "Soccer"
        case .golf: "Golf"
        default: "Workout"
        }
    }
}
