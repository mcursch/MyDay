import Foundation

extension Calendar {
    /// The days of the month containing `date`, with nil for the blanks before the 1st.
    public func monthGrid(for date: Date) -> [Date?] {
        guard let month = dateInterval(of: .month, for: date), let count = range(of: .day, in: .month, for: date)?.count else { return [] }
        let blanks = (component(.weekday, from: month.start) - firstWeekday + 7) % 7
        return Array(repeating: nil, count: blanks) + (0..<count).map { self.date(byAdding: .day, value: $0, to: month.start) }
    }

    /// Every day an event touches. An event ending at midnight does not touch the next day.
    public func days(from start: Date, to end: Date?) -> [Date] {
        let first = startOfDay(for: start)
        let last = startOfDay(for: max(start, (end ?? start).addingTimeInterval(-1)))
        return (0...min(366, dateComponents([.day], from: first, to: last).day ?? 0)).compactMap { date(byAdding: .day, value: $0, to: first) }
    }
}
