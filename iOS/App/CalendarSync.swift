import EventKit
import EventKitUI
import MyDayCore
import SwiftUI

/// Keeps MyDay's own events and the iPhone calendar in step. Each event carries a link back to its
/// entry, so the pair is recognized after a reinstall or on another device.
@MainActor
final class CalendarSync {
    static let shared = CalendarSync()
    /// Kept alive so iOS reports calendar changes.
    let store = EKEventStore()

    private struct Link: Codable {
        var fields: CalendarFields
        var eventId: String
        var calendarId: String?
    }

    private static let linksKey = "calendarLinks"
    private var links: [String: Link] {
        get { UserDefaults.standard.data(forKey: Self.linksKey).flatMap { try? JSONDecoder().decode([String: Link].self, from: $0) } ?? [:] }
        set { UserDefaults.standard.set(try? JSONEncoder().encode(newValue), forKey: Self.linksKey) }
    }

    func forgetAll() { UserDefaults.standard.removeObject(forKey: Self.linksKey) }

    /// Syncs against a complete, freshly loaded list of entries. Returns true when MyDay itself changed.
    func sync(_ entries: [Entry], server: URL, client: MyDayClient) async throws -> Bool {
        guard EKEventStore.authorizationStatus(for: .event) == .fullAccess else { throw DeviceImportError.calendarDenied }
        store.refreshSourcesIfNecessary()
        let today = Calendar.current.startOfDay(for: .now)
        func day(_ offset: Int) -> Date { Calendar.current.date(byAdding: .day, value: offset, to: today)! }

        var (events, repeating) = try linkedEvents(from: day(-365), to: day(900), server: server)
        // When the calendar itself is gone, its events were lost rather than deleted: add them again.
        for (id, link) in links where events[id] == nil && !repeating.contains(id) {
            if let calendar = link.calendarId, store.calendar(withIdentifier: calendar) == nil { links[id] = nil }
        }
        // A linked event made to repeat in the calendar has no equivalent in MyDay, so leave both sides alone.
        let dated = entries.filter { $0.kind == .event && $0.date != nil && !repeating.contains($0.id) }
        let byId = Dictionary(dated.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let entrySides = byId.mapValues { CalendarSide(fields: Self.fields($0), modified: Entry.date(from: $0.updatedAt) ?? .distantPast) }
        let plan = planCalendarSync(
            entries: entrySides,
            events: events.mapValues { CalendarSide(fields: Self.fields($0), modified: $0.lastModifiedDate ?? .distantPast) },
            last: links.filter { !repeating.contains($0.key) }.mapValues(\.fields), window: day(-30)...day(730))

        var changedMyDay = false
        var calendar: EKCalendar?
        for action in plan {
            switch action {
            case .createEvent(let id):
                guard let fields = entrySides[id]?.fields else { continue }
                if calendar == nil { calendar = try myDayCalendar() }
                let event = EKEvent(eventStore: store)
                event.calendar = calendar
                event.url = Self.link(id, server)
                event.startDate = fields.startDate
                event.endDate = fields.startDate.addingTimeInterval(3600)
                try write(fields, to: event, id: id)
                events[id] = event
            case .updateEvent(let id):
                guard let fields = entrySides[id]?.fields, let event = events[id] else { continue }
                try write(fields, to: event, id: id)
            case .deleteEvent(let id):
                if let event = events[id], event.calendar.allowsContentModifications { try store.remove(event, span: .thisEvent) }
                links[id] = nil
            case .updateEntry(let id):
                guard let event = events[id] else { continue }
                let fields = Self.fields(event)
                let draft = EntryDraft(kind: .event, title: fields.title, details: fields.details, date: fields.startDate)
                do { _ = try await client.create(draft, replacing: id) } catch MyDayError.server(404) { continue }
                links[id] = Self.linked(event)
                changedMyDay = true
            case .deleteEntry(let id):
                do { try await client.delete(id: id) } catch MyDayError.server(404) {}
                links[id] = nil
                changedMyDay = true
            case .remember(let id):
                if let event = events[id] { links[id] = Self.linked(event) }
            case .forget(let id): links[id] = nil
            }
        }
        return changedMyDay
    }

    /// True for calendar events that are already in MyDay as entries, so they are not shown twice.
    func isLinked(_ event: EKEvent, server: URL) -> Bool {
        guard !event.hasRecurrenceRules else { return false }
        return Self.entryId(event.url, server) != nil || links.values.contains { $0.eventId == event.calendarItemIdentifier }
    }

    /// The calendar event behind an imported row, when this iPhone has it and it can be edited.
    func editableEvent(for item: ImportedItem) -> EKEvent? {
        guard item.source == ImportSource.appleCalendar.rawValue, let start = item.startDate,
              EKEventStore.authorizationStatus(for: .event) == .fullAccess,
              let id = item.externalId.split(separator: "|").first.map(String.init) else { return nil }
        let nearby = store.predicateForEvents(withStart: start.addingTimeInterval(-1), end: start.addingTimeInterval(86_400), calendars: nil)
        return store.events(matching: nearby).first {
            $0.calendarItemIdentifier == id && abs($0.startDate.timeIntervalSince(start)) < 1 && $0.calendar.allowsContentModifications
        }
    }

    private func linkedEvents(from first: Date, to last: Date, server: URL) throws -> (events: [String: EKEvent], repeating: Set<String>) {
        let calendars = store.calendars(for: .event).filter { $0.type != .birthday && $0.type != .subscription }
        guard !calendars.isEmpty else { return ([:], []) }
        let known = Dictionary(links.map { ($0.value.eventId, $0.key) }, uniquingKeysWith: { first, _ in first })
        var found: [String: [EKEvent]] = [:]
        var repeating: Set<String> = []
        for event in store.events(matching: store.predicateForEvents(withStart: first, end: last, calendars: calendars)) where event.status != .canceled {
            guard let id = Self.entryId(event.url, server) ?? known[event.calendarItemIdentifier] else { continue }
            if event.hasRecurrenceRules || event.isDetached { repeating.insert(id) } else { found[id, default: []].append(event) }
        }
        var result: [String: EKEvent] = [:]
        for (id, copies) in found where !repeating.contains(id) {
            let ordered = copies.sorted { $0.calendarItemIdentifier < $1.calendarItemIdentifier }
            let original = ordered.first { $0.calendarItemIdentifier == links[id]?.eventId } ?? ordered[0]
            result[id] = original
            for copy in ordered where copy.calendarItemIdentifier != original.calendarItemIdentifier && copy.calendar.allowsContentModifications {
                if Self.fields(copy) == Self.fields(original) {
                    try store.remove(copy, span: .thisEvent) // Two devices added the same entry.
                } else {
                    copy.url = nil // Duplicated by hand in the calendar: from now on it is its own event.
                    try store.save(copy, span: .thisEvent)
                }
            }
        }
        // Events moved far away are outside the search but still exist.
        for (id, link) in links where result[id] == nil && !repeating.contains(id) {
            if let event = store.calendarItem(withIdentifier: link.eventId) as? EKEvent, event.status != .canceled {
                if event.hasRecurrenceRules { repeating.insert(id) } else { result[id] = event }
            }
        }
        return (result, repeating)
    }

    private func write(_ fields: CalendarFields, to event: EKEvent, id: String) throws {
        let current = Self.fields(event)
        if current.title != fields.title || event.title == nil { event.title = fields.title }
        if current.details != fields.details { event.notes = fields.details.isEmpty ? nil : fields.details }
        if current.start != fields.start {
            let length = event.endDate.timeIntervalSince(event.startDate)
            if event.isAllDay, fields.startDate != Calendar.current.startOfDay(for: fields.startDate) {
                event.isAllDay = false
                event.startDate = fields.startDate
                event.endDate = fields.startDate.addingTimeInterval(3600)
            } else {
                event.startDate = fields.startDate
                event.endDate = fields.startDate.addingTimeInterval(length)
            }
        }
        try store.save(event, span: .thisEvent)
        links[id] = Self.linked(event)
    }

    private func myDayCalendar() throws -> EKCalendar {
        if let existing = store.calendars(for: .event).first(where: { $0.title == "MyDay" && $0.allowsContentModifications }) { return existing }
        // Google and some other accounts accept a new calendar and then drop it, so only iCloud and this iPhone are used.
        let sources = store.sources.filter { $0.sourceType == .calDAV && $0.title == "iCloud" } + store.sources.filter { $0.sourceType == .local }
        for source in sources {
            let calendar = EKCalendar(for: .event, eventStore: store)
            calendar.title = "MyDay"
            calendar.source = source
            calendar.cgColor = UIColor.systemGreen.cgColor
            if (try? store.saveCalendar(calendar, commit: true)) != nil { return calendar }
        }
        guard let fallback = store.defaultCalendarForNewEvents else { throw DeviceImportError.noCalendar }
        return fallback
    }

    private static func linked(_ event: EKEvent) -> Link {
        Link(fields: fields(event), eventId: event.calendarItemIdentifier, calendarId: event.calendar?.calendarIdentifier)
    }

    private static func fields(_ entry: Entry) -> CalendarFields { CalendarFields(title: entry.title, details: entry.details, start: entry.date ?? .distantPast) }
    private static func fields(_ event: EKEvent) -> CalendarFields { CalendarFields(title: event.title ?? "", details: event.notes ?? "", start: event.startDate) }
    private static func link(_ id: String, _ server: URL) -> URL { server.appending(queryItems: [URLQueryItem(name: "event", value: id)]) }

    private static func entryId(_ url: URL?, _ server: URL) -> String? {
        guard let url, url.host() == server.host() else { return nil }
        return URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first { $0.name == "event" }?.value
    }
}

/// Apple's own event editor, for events that came from the calendar.
struct CalendarEventEditor: UIViewControllerRepresentable {
    let event: EKEvent
    let onClose: @MainActor @Sendable () -> Void

    func makeCoordinator() -> Coordinator { Coordinator(onClose: onClose) }

    func makeUIViewController(context: Context) -> EKEventEditViewController {
        let controller = EKEventEditViewController()
        controller.eventStore = CalendarSync.shared.store
        controller.event = event
        controller.editViewDelegate = context.coordinator
        return controller
    }

    func updateUIViewController(_ controller: EKEventEditViewController, context: Context) {}

    final class Coordinator: NSObject, EKEventEditViewDelegate {
        let onClose: @MainActor @Sendable () -> Void
        init(onClose: @escaping @MainActor @Sendable () -> Void) { self.onClose = onClose }

        nonisolated func eventEditViewController(_ controller: EKEventEditViewController, didCompleteWith action: EKEventEditViewAction) {
            let close = onClose
            MainActor.assumeIsolated { close() }
        }
    }
}
