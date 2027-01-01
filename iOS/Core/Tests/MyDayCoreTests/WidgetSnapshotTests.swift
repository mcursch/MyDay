import XCTest
@testable import MyDayCore

final class WidgetSnapshotTests: XCTestCase {
    private let calendar = Calendar.current
    private func at(_ month: Int, _ day: Int, _ hour: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: 2027, month: month, day: day, hour: hour))!
    }
    private func expense(_ day: String, _ cents: Int) throws -> Expense {
        try JSONDecoder().decode(Expense.self, from: Data(#"{"id":"\#(day)\#(cents)","title":"x","amountCents":\#(cents),"category":"Other","spentOn":"\#(day)","notes":""}"#.utf8))
    }

    func testSnapshotFollowsTheDay() throws {
        let now = at(1, 1, 12)
        let snapshot = WidgetSnapshot(theme: "blue", expenses: [try expense("2026-12-31", 900), try expense("2027-01-01", 1250), try expense("2027-01-20", 250)],
            events: [.init(title: "Later", start: at(1, 2, 9)), .init(title: "Breakfast", start: at(1, 1, 8)), .init(title: "Rent due", start: at(1, 1), end: at(1, 2), allDay: true),
                     .init(title: "Trip", start: at(1, 1, 22), end: at(1, 3, 10)), .init(title: "Gone", start: at(1, 1).addingTimeInterval(-90_000)), .init(title: "Far", start: at(5, 1))],
            workouts: [at(1, 1, 7), at(1, 1).addingTimeInterval(-60)], notes: [], now: now, calendar: calendar)
        XCTAssertEqual(snapshot.spent(in: now), 1500)
        XCTAssertEqual(snapshot.spent(in: at(2, 1)), 0)
        XCTAssertEqual(snapshot.upcoming(at: now).map(\.title), ["Rent due", "Trip", "Later"])
        XCTAssertEqual(snapshot.summary(of: now), "3 events, 1 workout")
        XCTAssertEqual(snapshot.summary(of: at(1, 2)), "2 events")
        XCTAssertNil(snapshot.summary(of: at(1, 9)))
        XCTAssertEqual(snapshot.changes(after: now, days: 2), [at(1, 1, 22), at(1, 2), at(1, 2, 9), at(1, 2, 10), at(1, 3)])
        XCTAssertEqual(try JSONDecoder().decode(WidgetSnapshot.self, from: JSONEncoder().encode(snapshot)), snapshot)
    }
}
