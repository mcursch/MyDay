import Foundation

/// What a habit is; its progress is in `Habit`.
public struct HabitFields: Codable, Sendable, Equatable {
    public enum Unit: String, Codable, CaseIterable, Identifiable, Sendable {
        case once, glasses, min, hours, pages, times
        public var id: String { rawValue }
        public var title: String { self == .once ? "Just once" : self == .min ? "minutes" : rawValue }
    }

    public var title: String
    /// One of the server's icon names. An unknown one is kept as it is.
    public var icon: String
    public var unit: Unit
    public var target: Double

    public init(title: String, icon: String, unit: Unit, target: Double) {
        self.title = title
        self.icon = icon
        self.unit = unit
        self.target = target
    }

    public static let icons = ["water", "gym", "sleep", "sun", "leaf", "work", "savings", "book", "heart", "star"]
    public static let starters = [
        HabitFields(title: "Drink water", icon: "water", unit: .glasses, target: 8),
        HabitFields(title: "Gym / workout", icon: "gym", unit: .min, target: 45),
        HabitFields(title: "Sleep", icon: "sleep", unit: .hours, target: 8),
        HabitFields(title: "Skincare", icon: "sun", unit: .once, target: 1),
        HabitFields(title: "Meditation", icon: "leaf", unit: .min, target: 10),
        HabitFields(title: "Read", icon: "book", unit: .min, target: 20),
    ]
}

public struct Habit: Decodable, Identifiable, Sendable, Equatable {
    public struct Day: Codable, Sendable, Equatable {
        public let amount: Double
        /// Judged by the goal at the time.
        public let done: Bool
    }

    public let id: String
    public let title: String
    public let icon: String
    public let unit: HabitFields.Unit
    public let target: Double
    public let streak: Int
    /// The days asked for, by yyyy-MM-dd. Days without progress are missing.
    public private(set) var week: [String: Day]

    public var fields: HabitFields { HabitFields(title: title, icon: icon, unit: unit, target: target) }

    public func amount(on day: Date = .now) -> Double { week[Expense.day(from: day)]?.amount ?? 0 }
    public func isDone(on day: Date = .now) -> Bool { week[Expense.day(from: day)]?.done ?? false }
    public func progress(on day: Date = .now) -> Double { Swift.min(1, amount(on: day) / target) }

    /// The day's total after one tap: another glass, or done and not done.
    public func amountAfterTap(on day: Date = .now) -> Double {
        unit == .glasses ? amount(on: day) + 1 : amount(on: day) >= target ? 0 : target
    }

    /// "3 / 8 glasses", "10m / 20m", "Done"
    public func status(on day: Date = .now) -> String {
        let amount = Exercise.number(amount(on: day)), goal = Exercise.number(target)
        switch unit {
        case .once: return isDone(on: day) ? "Done" : "Not yet"
        case .min: return "\(amount)m / \(goal)m"
        default: return "\(amount) / \(goal) \(unit.rawValue)"
        }
    }

    /// For the grid, by yyyy-MM-dd: 0 for nothing, 1 for a goal met, and between for a part of it.
    public func level(on key: String) -> Double {
        guard let day = week[key] else { return 0 }
        return day.done ? 1 : Swift.min(0.99, day.amount / target)
    }

    public func setting(_ amount: Double, on day: Date) -> Habit {
        var copy = self
        copy.week[Expense.day(from: day)] = Day(amount: amount, done: amount >= target)
        return copy
    }
}

public struct HabitReport: Decodable, Sendable, Equatable {
    /// Days in a row with at least one habit done.
    public let streak: Int
    public var habits: [Habit]

    public var doneToday: Int { habits.filter { $0.isDone() }.count }
    /// Ten for each habit done today, as on the website.
    public var xpToday: Int { doneToday * 10 }
}

/// The days of a contribution grid: a column for each week, ending with this one.
public struct HabitGrid: Sendable, Equatable {
    public static let weeks = 26

    /// yyyy-MM-dd from the first day of the week down. This week stops at today.
    public let columns: [[String]]
    /// The columns in which a month begins, with its short name.
    public let months: [Int: String]

    public init(today: Date = .now, calendar: Calendar = .current) {
        let noon = calendar.date(bySettingHour: 12, minute: 0, second: 0, of: today) ?? today
        let row = (calendar.component(.weekday, from: noon) - calendar.firstWeekday + 7) % 7
        let formatter = Expense.dayFormatter()
        var columns: [[String]] = [], months: [Int: String] = [:]
        for column in 0..<Self.weeks {
            var days: [String] = []
            for line in 0..<7 {
                let offset = (column - Self.weeks + 1) * 7 + line - row
                guard offset <= 0, let day = calendar.date(byAdding: .day, value: offset, to: noon) else { continue }
                days.append(formatter.string(from: day))
                let parts = calendar.dateComponents([.month, .day], from: day)
                if parts.day == 1, let month = parts.month { months[column] = calendar.shortMonthSymbols[month - 1] }
            }
            columns.append(days)
        }
        self.columns = columns
        self.months = months
    }

    public func met(_ habit: Habit) -> Int { columns.joined().filter { habit.level(on: $0) == 1 }.count }
}

extension MyDayClient {
    public func habits(today: Date = .now) async throws -> HabitReport {
        let data = try await send(path: "api/v1/habits", query: [
            URLQueryItem(name: "today", value: Expense.day(from: today)), URLQueryItem(name: "days", value: String(HabitGrid.weeks * 7))])
        return try JSONDecoder().decode(HabitReport.self, from: data)
    }

    /// Creates a habit, or changes the one with `id` when given.
    public func saveHabit(_ fields: HabitFields, id: String? = nil) async throws {
        _ = try await send(path: id.map(habitPath) ?? "api/v1/habits", method: id == nil ? "POST" : "PUT", body: JSONEncoder().encode(fields))
    }

    /// Sets the day's total, so sending it twice is harmless.
    public func logHabit(_ id: String, amount: Double, on day: Date) async throws {
        _ = try await send(path: habitPath(id) + "/days/" + Expense.day(from: day), method: "PUT", body: JSONEncoder().encode(["amount": amount]))
    }

    public func deleteHabit(_ id: String) async throws {
        _ = try await send(path: habitPath(id), method: "DELETE")
    }

    /// The signed-in person's name, for the greeting.
    public func username() async throws -> String? {
        struct Reply: Decodable { let username: String? }
        return try JSONDecoder().decode(Reply.self, from: await send(path: "api/v1/auth/session")).username
    }

    private func habitPath(_ id: String) throws -> String {
        guard UUID(uuidString: id) != nil else { throw MyDayError.invalidResponse }
        return "api/v1/habits/\(id)"
    }
}
