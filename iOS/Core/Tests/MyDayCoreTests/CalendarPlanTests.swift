import XCTest
@testable import MyDayCore

final class CalendarPlanTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)
    private var window: ClosedRange<Date> { now.addingTimeInterval(-86_400)...now.addingTimeInterval(86_400) }

    private func fields(_ title: String, _ offset: TimeInterval = 0) -> CalendarFields {
        CalendarFields(title: title, details: "", start: now.addingTimeInterval(offset))
    }

    private func plan(_ entry: CalendarFields?, _ event: CalendarFields?, _ last: CalendarFields?, eventIsNewer: Bool = false) -> [CalendarAction] {
        planCalendarSync(entries: entry.map { ["a": CalendarSide(fields: $0, modified: now)] } ?? [:],
                         events: event.map { ["a": CalendarSide(fields: $0, modified: now.addingTimeInterval(eventIsNewer ? 5 : -5))] } ?? [:],
                         last: last.map { ["a": $0] } ?? [:], window: window)
    }

    func testEditsFlowBothWays() {
        let old = fields("Old"), new = fields("New"), other = fields("Other")
        XCTAssertEqual(plan(old, old, old), [])
        XCTAssertEqual(plan(old, old, nil), [.remember("a")])
        XCTAssertEqual(plan(new, old, old), [.updateEvent("a")])
        XCTAssertEqual(plan(old, new, old), [.updateEntry("a")])
        XCTAssertEqual(plan(new, other, old), [.updateEvent("a")])
        XCTAssertEqual(plan(new, other, old, eventIsNewer: true), [.updateEntry("a")])
    }

    func testCreateAndDelete() {
        let old = fields("Old"), new = fields("New"), past = fields("Past", -900_000)
        XCTAssertEqual(plan(old, nil, nil), [.createEvent("a")])
        XCTAssertEqual(plan(old, nil, old), [.deleteEntry("a")])
        XCTAssertEqual(plan(nil, old, old), [.deleteEvent("a")])
        XCTAssertEqual(plan(new, nil, old), [.createEvent("a")], "an edit outranks a deletion")
        XCTAssertEqual(plan(nil, nil, old), [.forget("a")])
        XCTAssertEqual(plan(past, nil, nil), [])
        XCTAssertEqual(plan(past, nil, past), [.forget("a")], "old entries are never deleted")
    }

    func testEmptyCalendarNeverDeletesEverything() {
        let item = fields("Event"), ids = ["a", "b", "c"]
        let entries = Dictionary(uniqueKeysWithValues: ids.map { ($0, CalendarSide(fields: item, modified: now)) })
        let last = Dictionary(uniqueKeysWithValues: ids.map { ($0, item) })
        XCTAssertEqual(planCalendarSync(entries: entries, events: [:], last: last, window: window), ids.map { .createEvent($0) })
        XCTAssertEqual(planCalendarSync(entries: entries, events: ["a": entries["a"]!], last: last, window: window), [.deleteEntry("b"), .deleteEntry("c")])
    }

    func testClearedDateIsSent() throws {
        let json = String(decoding: try JSONEncoder().encode(EntryDraft(kind: .event, title: "T")), as: UTF8.self)
        XCTAssertTrue(json.contains(#""startsAt":null"#), json)
    }
}
