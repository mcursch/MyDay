import XCTest
@testable import MyDayCore

final class PortfolioTests: XCTestCase {
    func testRanges() throws {
        let now = Date(timeIntervalSince1970: 1_800_000_000), day = 86_400.0
        let points = [(400.0, 100.0), (20, 150), (3, 180), (0.5, 200)].map { #"{"t":\#(Int(now.timeIntervalSince1970 - $0.0 * day)),"v":\#($0.1)}"# }.joined(separator: ",")
        let portfolio = try JSONDecoder().decode(Portfolio.self, from: Data(#"{"currency":"USD","estimated":true,"mixed":false,"points":[\#(points)]}"#.utf8))
        let values = { (range: Portfolio.Range) in portfolio.points(in: range, now: now).map(\.value) }
        XCTAssertEqual(values(.day), [180, 200, 200])
        XCTAssertEqual(values(.week), [150, 180, 200, 200])
        XCTAssertEqual(values(.month), [100, 150, 180, 200, 200])
        XCTAssertEqual(values(.year), [100, 150, 180, 200, 200])
        XCTAssertEqual(values(.all), [100, 150, 180, 200, 200])
        XCTAssertEqual(portfolio.points(in: .day, now: now).first?.date, now.addingTimeInterval(-day))
        XCTAssertEqual(portfolio.points(in: .all, now: now).last?.date, now)
    }
}
