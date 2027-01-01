import XCTest
@testable import MyDayCore

final class StrengthTests: XCTestCase {
    func testDecodesServerReport() throws {
        let json = #"{"profile":null,"ranks":["Newbie"],"overall":null,"uncounted":["Sled"],"muscles":[{"id":"lower_back","title":"Lower back","level":0,"rank":"Newbie","progress":0.5,"best":"Deadlift: 60 kg × 5 reps","best_at":"2026-01-01T10:00:00Z","next":"Novice"},{"id":"abs","title":"Abs","level":null,"rank":null,"progress":0,"best":null,"best_at":null,"next":null}]}"#
        let report = try JSONDecoder().decode(StrengthReport.self, from: Data(json.utf8))
        XCTAssertEqual(report.muscles[0].level, 0)
        XCTAssertNil(report.muscles[1].rank)
        XCTAssertNil(report.profile)
    }
}
