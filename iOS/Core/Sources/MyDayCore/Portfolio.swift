import Foundation

/// Total investment value over time, oldest first.
public struct Portfolio: Decodable, Sendable, Equatable {
    public struct Point: Decodable, Sendable, Equatable, Identifiable {
        public let date: Date
        public let value: Double
        public var id: Date { date }

        public init(date: Date, value: Double) {
            self.date = date
            self.value = value
        }

        private enum CodingKeys: String, CodingKey { case t, v }

        public init(from decoder: Decoder) throws {
            let values = try decoder.container(keyedBy: CodingKeys.self)
            self.init(date: Date(timeIntervalSince1970: try values.decode(Double.self, forKey: .t)), value: try values.decode(Double.self, forKey: .v))
        }
    }

    public enum Range: String, CaseIterable, Identifiable, Sendable {
        case day = "1D", week = "1W", month = "1M", quarter = "3M", year = "1Y", all = "All"
        public var id: String { rawValue }

        public var title: String {
            switch self {
            case .day: "past day"
            case .week: "past week"
            case .month: "past month"
            case .quarter: "past 3 months"
            case .year: "past year"
            case .all: "all time"
            }
        }

        func start(before now: Date, _ calendar: Calendar) -> Date? {
            switch self {
            case .day: calendar.date(byAdding: .day, value: -1, to: now)
            case .week: calendar.date(byAdding: .day, value: -7, to: now)
            case .month: calendar.date(byAdding: .month, value: -1, to: now)
            case .quarter: calendar.date(byAdding: .month, value: -3, to: now)
            case .year: calendar.date(byAdding: .year, value: -1, to: now)
            case .all: nil
            }
        }
    }

    public let currency: String
    /// Some of the points are the provider's estimates from before MyDay started recording.
    public let estimated: Bool
    /// Accounts in other currencies are left out.
    public let mixed: Bool
    public let points: [Point]

    /// The points to draw. The line begins at the range's start with the value known then, and ends now.
    public func points(in range: Range, now: Date = .now, calendar: Calendar = .current) -> [Point] {
        guard let last = points.last else { return [] }
        var shown = points
        if let start = range.start(before: now, calendar) {
            shown = points.filter { $0.date > start }
            if let before = points.last(where: { $0.date <= start }) { shown.insert(Point(date: start, value: before.value), at: 0) }
        }
        if last.date < now { shown.append(Point(date: now, value: last.value)) }
        return shown
    }
}
