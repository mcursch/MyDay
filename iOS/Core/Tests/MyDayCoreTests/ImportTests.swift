import XCTest
@testable import MyDayCore

final class ImportTests: XCTestCase {
    func testOverlappingSleepIsCountedOnce() {
        func span(_ start: Double, _ end: Double) -> DateInterval {
            DateInterval(start: Date(timeIntervalSince1970: start), end: Date(timeIntervalSince1970: end))
        }
        XCTAssertEqual(mergedDuration([]), 0)
        XCTAssertEqual(mergedDuration([span(50, 120), span(0, 100), span(10, 20), span(200, 260)]), 180)
    }

    func testItemMatchesServerShape() throws {
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        let item = ImportedItem(externalId: "a", kind: "workout", title: "Run", day: start, start: start, data: ["minutes": 30])
        let encoder = JSONEncoder()
        encoder.keyEncodingStrategy = .convertToSnakeCase
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: encoder.encode(item)) as? [String: Any])
        XCTAssertEqual(json["external_id"] as? String, "a")
        XCTAssertEqual(json["all_day"] as? Bool, false)
        XCTAssertEqual(json["data"] as? [String: Double], ["minutes": 30])
        XCTAssertEqual(item.startDate, start)
    }
}
