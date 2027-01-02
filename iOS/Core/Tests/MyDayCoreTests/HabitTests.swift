import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import XCTest
@testable import MyDayCore

private struct Transport: HTTPTransport {
    let handler: @Sendable (URLRequest) throws -> String

    func data(for request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        (Data(try handler(request).utf8), HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!)
    }
}

final class HabitTests: XCTestCase {
    private let id = "aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee"
    private let day = Calendar.current.date(from: DateComponents(year: 2027, month: 1, day: 10, hour: 12))!

    private func client(_ handler: @escaping @Sendable (URLRequest) throws -> String) throws -> MyDayClient {
        try MyDayClient(baseURL: URL(string: "https://myday.example")!, token: "t", transport: Transport(handler: handler))
    }

    private func habit(unit: String, target: Double, amount: Double, done: Bool) throws -> Habit {
        try JSONDecoder().decode(Habit.self, from: Data("""
        {"id":"\(id)","title":"X","icon":"new-icon","unit":"\(unit)","target":\(target),"streak":3,"week":{"2027-01-10":{"amount":\(amount),"done":\(done)}}}
        """.utf8))
    }

    func testReportUsesLocalDayAndDecodes() async throws {
        let json = #"{"streak":4,"habits":[{"id":"\#(id)","title":"Water","icon":"water","unit":"glasses","target":8.0,"streak":2,"week":{"2027-01-10":{"amount":3.0,"done":false}}}]}"#
        let report = try await client { request in
            XCTAssertEqual(request.url?.path, "/api/v1/habits")
            XCTAssertEqual(request.url?.query, "today=2027-01-10&days=182")
            return json
        }.habits(today: day)
        XCTAssertEqual(report.streak, 4)
        XCTAssertEqual(report.habits[0].status(on: day), "3 / 8 glasses")
        XCTAssertEqual(report.habits[0].progress(on: day), 0.375)
    }

    func testTapsAndStatus() throws {
        let water = try habit(unit: "glasses", target: 8, amount: 8, done: true)
        XCTAssertEqual(water.amountAfterTap(on: day), 9, "A full glass count keeps going")
        XCTAssertEqual(water.progress(on: day), 1)
        let reading = try habit(unit: "min", target: 20, amount: 12.5, done: false)
        XCTAssertEqual(reading.status(on: day), "12.5m / 20m")
        XCTAssertEqual(reading.amountAfterTap(on: day), 20)
        let finished = reading.setting(20, on: day)
        XCTAssertTrue(finished.isDone(on: day))
        XCTAssertEqual(finished.amountAfterTap(on: day), 0)
        XCTAssertEqual(try habit(unit: "once", target: 1, amount: 1, done: true).status(on: day), "Done")
    }

    func testGridEndsTodayAndCountsGoalsMet() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.locale = Locale(identifier: "en_US")
        calendar.timeZone = .current
        calendar.firstWeekday = 1
        // 2027-01-10 is a Sunday, so it starts a new column by itself.
        var grid = HabitGrid(today: day, calendar: calendar)
        XCTAssertEqual(grid.columns.count, 26)
        XCTAssertEqual(grid.columns.last, ["2027-01-10"])
        XCTAssertEqual(grid.columns[24].first, "2027-01-03")
        XCTAssertEqual(grid.columns[0].first, "2026-07-19")
        XCTAssertEqual(grid.months[23], "Jan")
        calendar.firstWeekday = 2
        grid = HabitGrid(today: day, calendar: calendar)
        XCTAssertEqual(grid.columns.last?.first, "2027-01-04")
        XCTAssertEqual(grid.columns.last?.count, 7)

        let partly = try habit(unit: "min", target: 20, amount: 5, done: false)
        XCTAssertEqual(partly.level(on: "2027-01-10"), 0.25)
        XCTAssertEqual(partly.level(on: "2027-01-09"), 0)
        XCTAssertEqual(grid.met(partly), 0)
        XCTAssertEqual(grid.met(partly.setting(20, on: day)), 1)
        // Met under an earlier, lower goal.
        XCTAssertEqual(try habit(unit: "min", target: 60, amount: 20, done: true).level(on: "2027-01-10"), 1)
    }

    func testChangesSendTheRightRequests() async throws {
        let id = id
        try await client { request in
            XCTAssertEqual(request.httpMethod, "PUT")
            XCTAssertEqual(request.url?.path, "/api/v1/habits/\(id)/days/2027-01-10")
            XCTAssertEqual(request.httpBody.map { String(decoding: $0, as: UTF8.self) }, #"{"amount":5}"#)
            return ""
        }.logHabit(id, amount: 5, on: day)
        try await client { request in
            XCTAssertEqual(request.httpMethod, "POST")
            XCTAssertEqual(request.url?.path, "/api/v1/habits")
            return "{}"
        }.saveHabit(HabitFields.starters[0])
        do {
            try await client { _ in XCTFail("Must not be sent"); return "" }.deleteHabit("../entries")
            XCTFail("Expected the id to be rejected")
        } catch { XCTAssertEqual(error as? MyDayError, .invalidResponse) }
    }
}
