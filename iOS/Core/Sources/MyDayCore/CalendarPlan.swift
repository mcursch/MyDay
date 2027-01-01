import Foundation

/// The parts of an event that MyDay and the calendar both hold, in a form that compares reliably.
public struct CalendarFields: Codable, Sendable, Equatable {
    public let title: String
    public let details: String
    /// Whole seconds since 1970.
    public let start: Int

    public init(title: String, details: String, start: Date) {
        let name = title.trimmingCharacters(in: .whitespacesAndNewlines)
        self.title = name.isEmpty ? "Untitled" : String(name.prefix(200))
        self.details = String(details.replacingOccurrences(of: "\r\n", with: "\n").trimmingCharacters(in: .whitespacesAndNewlines).prefix(10_000))
        self.start = Int(start.timeIntervalSince1970)
    }

    public var startDate: Date { Date(timeIntervalSince1970: TimeInterval(start)) }
}

public struct CalendarSide: Sendable {
    public let fields: CalendarFields
    public let modified: Date

    public init(fields: CalendarFields, modified: Date) {
        self.fields = fields
        self.modified = modified
    }
}

public enum CalendarAction: Sendable, Equatable {
    /// Toward the calendar.
    case createEvent(String), updateEvent(String), deleteEvent(String)
    /// Toward MyDay.
    case updateEntry(String), deleteEntry(String)
    /// Both sides agree, or the pair no longer exists.
    case remember(String), forget(String)
}

/// Decides how to bring MyDay entries and their calendar events back in step. Keys are entry ids.
/// `last` holds what both sides looked like after the previous sync, which tells an edit from a deletion.
public func planCalendarSync(entries: [String: CalendarSide], events: [String: CalendarSide],
                             last: [String: CalendarFields], window: ClosedRange<Date>) -> [CalendarAction] {
    func inWindow(_ fields: CalendarFields) -> Bool { window.contains(fields.startDate) }
    let missing = last.filter { entries[$0.key] != nil && events[$0.key] == nil && inWindow($0.value) }
    // Losing every event at once looks like a calendar that is reloading, not like deletions.
    let calendarLooksReset = missing.count >= 3 && !last.keys.contains { events[$0] != nil }

    return Set(entries.keys).union(events.keys).union(last.keys).sorted().compactMap { id in
        switch (entries[id], events[id], last[id]) {
        case let (entry?, event?, previous):
            if entry.fields == event.fields { return previous == entry.fields ? nil : .remember(id) }
            if event.fields == previous { return .updateEvent(id) }
            if entry.fields == previous { return .updateEntry(id) }
            return entry.modified >= event.modified ? .updateEvent(id) : .updateEntry(id)
        case let (entry?, nil, previous?):
            guard inWindow(previous) else { return inWindow(entry.fields) ? .createEvent(id) : .forget(id) }
            // An edit in MyDay wins over a deletion in the calendar.
            if calendarLooksReset || entry.fields != previous { return inWindow(entry.fields) ? .createEvent(id) : .forget(id) }
            return .deleteEntry(id)
        case let (entry?, nil, nil): return inWindow(entry.fields) ? .createEvent(id) : nil
        case (nil, _?, _): return .deleteEvent(id)
        case (nil, nil, _): return .forget(id)
        }
    }
}
