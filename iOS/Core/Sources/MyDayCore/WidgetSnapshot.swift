import Foundation
import Security

/// What the Home Screen widget shows. The app writes it after each sync; the widget never contacts the server.
public struct WidgetSnapshot: Codable, Sendable, Equatable {
    public struct Event: Codable, Sendable, Equatable {
        public let title: String
        public let start: Date
        public let end: Date
        public let allDay: Bool

        /// A timed event without an end counts as one hour.
        public init(title: String, start: Date, end: Date? = nil, allDay: Bool = false) {
            self.title = String(title.prefix(80))
            self.start = start
            self.allDay = allDay
            self.end = end.flatMap { $0 > start ? $0 : nil } ?? start.addingTimeInterval(allDay ? 86_400 : 3_600)
        }
    }

    public var theme: String
    /// Cents by month, such as "2027-01".
    public var spent: [String: Int]
    public var events: [Event]
    public var workouts: [Date]
    public var notes: [Date]

    /// Keeps what the widget can show over the next two months, so it stays right while the app is closed.
    public init(theme: String, expenses: [Expense], events: [Event], workouts: [Date], notes: [Date], now: Date = .now, calendar: Calendar = .current) {
        let today = calendar.startOfDay(for: now)
        let limit = calendar.date(byAdding: .day, value: 60, to: today) ?? today
        self.theme = theme
        let month = Expense.day(from: now).prefix(7)
        spent = expenses.filter { $0.spentOn.prefix(7) >= month }.reduce(into: [:]) { $0[String($1.spentOn.prefix(7)), default: 0] += $1.amountCents }
        self.events = Array(events.filter { $0.end > today && $0.start < limit }.sorted { ($0.start, $0.title) < ($1.start, $1.title) }.prefix(60))
        self.workouts = workouts.filter { $0 >= today }
        self.notes = notes.filter { $0 >= today }
    }

    public func spent(in date: Date) -> Int { spent[String(Expense.day(from: date).prefix(7))] ?? 0 }

    public func upcoming(at now: Date) -> [Event] { events.filter { $0.end > now } }

    /// "2 events, 1 workout", or nil on an empty day.
    public func summary(of date: Date, calendar: Calendar = .current) -> String? {
        let day = calendar.startOfDay(for: date)
        let parts = [(events.filter { calendar.days(from: $0.start, to: $0.end).contains(day) }.count, "event"),
                     (workouts.filter { calendar.isDate($0, inSameDayAs: date) }.count, "workout"),
                     (notes.filter { calendar.isDate($0, inSameDayAs: date) }.count, "note")]
            .filter { $0.0 > 0 }.map { "\($0.0) \($0.1)\($0.0 == 1 ? "" : "s")" }
        return parts.isEmpty ? nil : parts.joined(separator: ", ")
    }

    /// The moments at which the picture changes: midnights, and when events start or end.
    public func changes(after now: Date, days: Int, calendar: Calendar = .current) -> [Date] {
        let today = calendar.startOfDay(for: now)
        let midnights = (1...days).compactMap { calendar.date(byAdding: .day, value: $0, to: today) }
        guard let last = midnights.last else { return [] }
        return Array(Set(midnights + events.flatMap { [$0.start, $0.end] }.filter { $0 > now && $0 < last })).sorted()
    }
}

/// Passes the snapshot from the app to the widget through a shared Keychain group. Unlike an App Group,
/// that needs no registration with Apple, and the data stays encrypted on this iPhone.
public enum WidgetShelf {
    public static let group = "com.mcursch.myday.shared"
    private static var query: [String: Any] {
        [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: group, kSecAttrAccount as String: "snapshot"]
    }

    public static func read() -> WidgetSnapshot? {
        var item: CFTypeRef?
        let search = query.merging([kSecReturnData as String: true]) { $1 }
        guard SecItemCopyMatching(search as CFDictionary, &item) == errSecSuccess, let data = item as? Data else { return nil }
        return try? JSONDecoder().decode(WidgetSnapshot.self, from: data)
    }

    /// Returns whether it was stored. `bundleId` is the app's own, used to find the team prefix.
    @discardableResult
    public static func save(_ snapshot: WidgetSnapshot, bundleId: String) -> Bool {
        guard let data = try? JSONEncoder().encode(snapshot), let prefix = teamPrefix(bundleId) else { return false }
        clear()
        let item = query.merging([kSecValueData as String: data, kSecAttrAccessGroup as String: prefix + group,
                                  kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly]) { $1 }
        return SecItemAdd(item as CFDictionary, nil) == errSecSuccess
    }

    public static func clear() { SecItemDelete(query as CFDictionary) }

    /// Keychain groups start with the Apple team ID, which the app can only learn from an item it stored.
    private static func teamPrefix(_ bundleId: String) -> String? {
        let probe: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: group + ".probe", kSecAttrAccount as String: "probe"]
        SecItemDelete(probe as CFDictionary)
        defer { SecItemDelete(probe as CFDictionary) }
        var item: CFTypeRef?
        let add = probe.merging([kSecValueData as String: Data(), kSecReturnAttributes as String: true]) { $1 }
        guard SecItemAdd(add as CFDictionary, &item) == errSecSuccess,
              let found = (item as? [String: Any])?[kSecAttrAccessGroup as String] as? String, found.hasSuffix(bundleId) else { return nil }
        return String(found.dropLast(bundleId.count))
    }
}
