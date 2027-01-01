import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import XCTest
@testable import MyDayCore

private struct StubTransport: HTTPTransport {
    let handler: @Sendable (URLRequest) throws -> (Int, String)

    func data(for request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let (status, body) = try handler(request)
        return (Data(body.utf8), HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!)
    }
}

final class ExpenseTests: XCTestCase {
    private static let id = "aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee"
    private static let json = """
    {"id":"\(id)","title":"Lunch","amount_cents":1250,"category":"Dining","spent_on":"2026-12-31",\
    "notes":"","created_at":"2026-12-31T10:00:00Z","updated_at":"2026-12-31T10:00:00Z"}
    """

    private func client(_ handler: @escaping @Sendable (URLRequest) throws -> (Int, String)) throws -> MyDayClient {
        try MyDayClient(baseURL: URL(string: "https://myday.example")!, token: "write-test",
                        transport: StubTransport(handler: handler))
    }

    func testAmountParsing() {
        for (text, cents) in [("12", 1200), ("12.5", 1250), ("12.50", 1250), (" 12,05 ", 1205), ("0.01", 1), ("19.99", 1999)] {
            XCTAssertEqual(Expense.cents(from: text), cents, text)
        }
        for text in ["", "0", "0.00", "-5", "1,234", "1.2.3", "abc", "12.", ".5", "123456789"] {
            XCTAssertNil(Expense.cents(from: text), text)
        }
    }

    func testCalendarDayRoundTrips() {
        let now = Date()
        XCTAssertTrue(Calendar.current.isDate(try! XCTUnwrap(expense(on: Expense.day(from: now)).date), inSameDayAs: now))
    }

    private func expense(on day: String) -> Expense {
        Expense(id: Self.id, title: "Lunch", amountCents: 1, category: "Other", spentOn: day, notes: "")
    }

    func testListCreateUpdateAndDeleteRequests() async throws {
        let api = try client { request in
            let path = request.url!.path
            switch request.httpMethod {
            case "GET":
                XCTAssertEqual(path, "/api/v1/expenses")
                return (200, "[\(Self.json)]")
            case "DELETE":
                XCTAssertEqual(path, "/api/v1/expenses/\(Self.id)")
                return (204, "")
            case let method:
                XCTAssertEqual(path, method == "POST" ? "/api/v1/expenses" : "/api/v1/expenses/\(Self.id)")
                let body = try XCTUnwrap(JSONSerialization.jsonObject(with: request.httpBody!) as? [String: Any])
                XCTAssertEqual(body["amount_cents"] as? Int, 1250)
                XCTAssertEqual(body["title"] as? String, "Lunch")
                XCTAssertNotNil(body["spent_on"])
                return (method == "POST" ? 201 : 200, Self.json)
            }
        }
        let listed = try await api.listExpenses()
        XCTAssertEqual(listed.map(\.amountCents), [1250])
        let draft = ExpenseDraft(title: " Lunch ", amountCents: 1250, category: "Dining", date: Date())
        let created = try await api.saveExpense(draft)
        let updated = try await api.saveExpense(draft, id: Self.id)
        XCTAssertEqual(created, updated)
        try await api.deleteExpense(id: Self.id)
    }
}
