import XCTest
@testable import MyDayCore

final class MonthGridTests: XCTestCase {
    private var calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/New_York")!
        calendar.firstWeekday = 1
        return calendar
    }()

    private func date(_ month: Int, _ day: Int, _ hour: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: 2027, month: month, day: day, hour: hour))!
    }

    func testMonthGrid() {
        let january = calendar.monthGrid(for: date(1, 15)) // January 1, 2027 is a Friday.
        XCTAssertEqual(january.prefix { $0 == nil }.count, 5)
        XCTAssertEqual(january.compactMap { $0 }.count, 31)
        calendar.firstWeekday = 2
        XCTAssertEqual(calendar.monthGrid(for: date(1, 15)).prefix { $0 == nil }.count, 4)
        // The clocks change on March 14; every cell is still midnight of its own day.
        XCTAssertEqual(calendar.monthGrid(for: date(3, 1)).compactMap { $0 }.map { calendar.component(.day, from: $0) }, Array(1...31))
    }

    func testDaysAnEventTouches() {
        XCTAssertEqual(calendar.days(from: date(1, 1, 9), to: nil), [date(1, 1)])
        XCTAssertEqual(calendar.days(from: date(1, 1), to: date(1, 2)), [date(1, 1)])
        XCTAssertEqual(calendar.days(from: date(1, 1, 22), to: date(1, 3, 1)), [date(1, 1), date(1, 2), date(1, 3)])
    }
}
