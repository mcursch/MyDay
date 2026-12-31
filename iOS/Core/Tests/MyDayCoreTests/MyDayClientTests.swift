import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import XCTest
@testable import MyDayCore

private struct MockTransport: HTTPTransport {
    let handler: @Sendable (URLRequest) throws -> (Data, HTTPURLResponse)

    func data(for request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        try handler(request)
    }
}

final class MyDayClientTests: XCTestCase {
    private let entryJSON = """
    {"id":"aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee","kind":"event","title":"Meeting",\
    "details":"Discuss plans","starts_at":"2026-12-31T15:00:00Z","completed":false,\
    "created_at":"2026-12-30T10:00:00Z","updated_at":"2026-12-30T10:00:00Z"}
    """

    func testListUsesBearerHeaderAndDecodesServerFields() async throws {
        let data = Data("[\(entryJSON)]".utf8)
        let client = try MyDayClient(
            baseURL: URL(string: "https://myday.example/mcp/")!, token: "write-test",
            transport: MockTransport { request in
                XCTAssertEqual(request.url?.path, "/api/v1/entries")
                XCTAssertEqual(request.url?.query, "limit=200&offset=0&kind=event")
                XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), "Bearer write-test")
                return (data, HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!)
            })
        let entries = try await client.listEntries(kind: .event)
        XCTAssertEqual(entries.count, 1)
        XCTAssertEqual(entries[0].kind, .event)
        XCTAssertEqual(entries[0].title, "Meeting")
        XCTAssertNotNil(entries[0].date)
        XCTAssertNotNil(entries[0].createdDate)
    }

    func testCreateSendsSnakeCaseDateAndValidatedTitle() async throws {
        let responseData = Data(entryJSON.utf8)
        let client = try MyDayClient(
            baseURL: URL(string: "https://myday.example")!, token: "write-test",
            transport: MockTransport { request in
                XCTAssertEqual(request.httpMethod, "POST")
                XCTAssertEqual(request.value(forHTTPHeaderField: "Content-Type"), "application/json")
                let payload = try XCTUnwrap(JSONSerialization.jsonObject(with: request.httpBody!) as? [String: Any])
                XCTAssertEqual(payload["title"] as? String, "Meeting")
                XCTAssertEqual(payload["kind"] as? String, "event")
                XCTAssertNotNil(payload["starts_at"])
                return (responseData, HTTPURLResponse(url: request.url!, statusCode: 201, httpVersion: nil, headerFields: nil)!)
            })
        let draft = EntryDraft(kind: .event, title: "  Meeting  ", date: Date(timeIntervalSince1970: 1_800_000_000))
        let created = try await client.create(draft)
        XCTAssertEqual(created.title, "Meeting")
        do {
            _ = try await client.create(EntryDraft(kind: .event, title: "  "))
            XCTFail("Expected empty title rejection")
        } catch {
            XCTAssertEqual(error as? MyDayError, .emptyTitle)
        }
    }

    func testUnauthorizedAndInsecureURLAreRejected() async throws {
        XCTAssertThrowsError(try MyDayClient(baseURL: URL(string: "http://myday.example")!, token: "key"))
        let client = try MyDayClient(
            baseURL: URL(string: "https://myday.example")!, token: "invalid",
            transport: MockTransport { request in
                (Data(), HTTPURLResponse(url: request.url!, statusCode: 401, httpVersion: nil, headerFields: nil)!)
            })
        do {
            _ = try await client.listEntries()
            XCTFail("Expected unauthorized")
        } catch {
            XCTAssertEqual(error as? MyDayError, .unauthorized)
        }
    }

    func testCompleteAndDeleteSendCorrectRequests() async throws {
        let completedJSON = Data(entryJSON.replacingOccurrences(of: "\"completed\":false", with: "\"completed\":true").utf8)
        let id = "aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee"
        let client = try MyDayClient(
            baseURL: URL(string: "https://myday.example")!, token: "write-test",
            transport: MockTransport { request in
                XCTAssertEqual(request.url?.path, "/api/v1/entries/\(id)")
                if request.httpMethod == "PATCH" {
                    let payload = try XCTUnwrap(JSONSerialization.jsonObject(with: request.httpBody!) as? [String: Bool])
                    XCTAssertEqual(payload["completed"], true)
                    return (completedJSON, HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!)
                }
                XCTAssertEqual(request.httpMethod, "DELETE")
                return (Data(), HTTPURLResponse(url: request.url!, statusCode: 204, httpVersion: nil, headerFields: nil)!)
            })
        let completed = try await client.setCompleted(id: id, to: true)
        XCTAssertTrue(completed.completed)
        try await client.delete(id: id)
    }

    func testWriteAccessCheckRejectsReadOnlyToken() async throws {
        for (canWrite, expectedError) in [(true, false), (false, true)] {
            let client = try MyDayClient(
                baseURL: URL(string: "https://myday.example")!, token: "key",
                transport: MockTransport { request in
                    XCTAssertEqual(request.url?.path, "/api/v1/access")
                    let data = Data("{\"can_write\":\(canWrite)}".utf8)
                    return (data, HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!)
                })
            do {
                try await client.requireWriteAccess()
                XCTAssertFalse(expectedError)
            } catch {
                XCTAssertTrue(expectedError)
                XCTAssertEqual(error as? MyDayError, .readOnlyToken)
            }
        }
    }

    func testListFetchesAllPages() async throws {
        let encoder = JSONEncoder()
        encoder.keyEncodingStrategy = .convertToSnakeCase
        let firstPage = try encoder.encode((0..<200).map { Entry.local(EntryDraft(kind: .journal, title: "Entry \($0)")) })
        let finalPage = try encoder.encode([Entry.local(EntryDraft(kind: .journal, title: "Last"))])
        let client = try MyDayClient(
            baseURL: URL(string: "https://myday.example")!, token: "write-test",
            transport: MockTransport { request in
                let offset = URLComponents(url: request.url!, resolvingAgainstBaseURL: false)?.queryItems?.first(where: { $0.name == "offset" })?.value
                XCTAssertTrue(offset == "0" || offset == "200")
                let data = offset == "0" ? firstPage : finalPage
                return (data, HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!)
            })
        let all = try await client.listEntries()
        XCTAssertEqual(all.count, 201)
        XCTAssertEqual(all.last?.title, "Last")
    }
}
