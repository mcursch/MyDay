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

final class ConnectionDecodingTests: XCTestCase {
    func testServerPayloadsDecode() throws {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        let row = #"{"source":"oura","external_id":"d","kind":"health","title":"T","detail":"","day":"2026-12-31","starts_at":null,"ends_at":null,"all_day":false,"data":{"sleep_score":82},"synced_at":"x"}"#
        let finance = try decoder.decode(FinanceSummary.self, from: Data(#"{"accounts":[\#(row)],"holdings":[],"transactions":[]}"#.utf8))
        XCTAssertEqual(finance.accounts[0].data["sleep_score"], 82, "metric names must survive snake case conversion")
        let status = try decoder.decode([Connection].self, from: Data(#"[{"provider":"oura","title":"Oura","configured":true,"connected":false,"last_sync":null,"error":null}]"#.utf8))
        XCTAssertNil(status[0].lastSync)
    }
}
