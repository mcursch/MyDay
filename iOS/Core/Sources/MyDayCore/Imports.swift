import Foundation

/// A record copied from another app. `day` is the local calendar date it belongs to.
public struct ImportedItem: Codable, Sendable, Equatable, Identifiable {
    public var source: String?
    public let externalId: String
    public let kind: String
    public let title: String
    public let detail: String
    public let day: String
    public let startsAt: String?
    public let endsAt: String?
    public let allDay: Bool
    public let data: [String: Double]

    public var id: String { "\(source ?? "")|\(externalId)" }
    public var startDate: Date? { startsAt.flatMap { ISO8601DateFormatter().date(from: $0) } }

    public init(externalId: String, kind: String, title: String, detail: String = "", day: Date,
                start: Date? = nil, end: Date? = nil, allDay: Bool = false, data: [String: Double] = [:]) {
        self.externalId = String(externalId.prefix(400))
        self.kind = kind
        self.title = String(title.prefix(500))
        self.detail = String(detail.prefix(1000))
        self.day = Expense.day(from: day)
        startsAt = start.map { ISO8601DateFormatter().string(from: $0) }
        endsAt = end.map { ISO8601DateFormatter().string(from: $0) }
        self.allDay = allDay
        self.data = data
    }
}

public enum ImportSource: String, CaseIterable, Identifiable, Sendable {
    case appleHealth = "apple_health"
    case appleCalendar = "apple_calendar"
    public var id: String { rawValue }
    public var title: String { self == .appleHealth ? "Apple Health" : "Apple Calendar" }
}

/// Total covered time. Overlaps count once, so a ring and a watch recording the same night do not double it.
public func mergedDuration(_ intervals: [DateInterval]) -> TimeInterval {
    var total: TimeInterval = 0
    var current: DateInterval?
    for interval in intervals.sorted(by: { $0.start < $1.start }) {
        if let open = current, interval.start <= open.end {
            current = DateInterval(start: open.start, end: max(open.end, interval.end))
        } else {
            total += current?.duration ?? 0
            current = interval
        }
    }
    return total + (current?.duration ?? 0)
}

extension MyDayClient {
    private struct Snapshot: Encodable {
        let firstDay: String
        let lastDay: String
        let items: [ImportedItem]
    }

    public func listImports(from first: Date, to last: Date) async throws -> [ImportedItem] {
        let data = try await send(path: "api/v1/imports", query: [
            URLQueryItem(name: "first_day", value: Expense.day(from: first)),
            URLQueryItem(name: "last_day", value: Expense.day(from: last))])
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        return try decoder.decode([ImportedItem].self, from: data)
    }

    public func replaceImports(_ source: ImportSource, from first: Date, to last: Date, items: [ImportedItem]) async throws {
        let encoder = JSONEncoder()
        encoder.keyEncodingStrategy = .convertToSnakeCase
        let body = try encoder.encode(Snapshot(firstDay: Expense.day(from: first), lastDay: Expense.day(from: last), items: items))
        _ = try await send(path: "api/v1/imports/\(source.rawValue)", method: "PUT", body: body)
    }

    public func deleteImports(_ source: ImportSource) async throws {
        _ = try await send(path: "api/v1/imports/\(source.rawValue)", method: "DELETE")
    }
}
