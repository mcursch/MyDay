import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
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

final class SignInTests: XCTestCase {
    private struct Stub: HTTPTransport {
        let status: Int
        let body: String
        func data(for request: URLRequest) async throws -> (Data, HTTPURLResponse) {
            XCTAssertEqual(request.url?.path, "/api/v1/auth/login")
            XCTAssertNil(request.url?.query, "credentials must never be in the URL")
            let sent = try JSONDecoder().decode([String: String].self, from: request.httpBody!)
            XCTAssertEqual(sent, ["username": "me", "password": "pw", "client": "ios"])
            return (Data(body.utf8), HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!)
        }
    }

    private struct SetupStub: HTTPTransport {
        func data(for request: URLRequest) async throws -> (Data, HTTPURLResponse) {
            XCTAssertNil(request.url?.query, "credentials must never be in the URL")
            let body: String
            if request.httpMethod == "POST" {
                XCTAssertEqual(request.url?.path, "/api/v1/auth/setup")
                XCTAssertEqual(try JSONDecoder().decode([String: String].self, from: request.httpBody!),
                               ["username": "me", "password": "pw", "setup_code": "code", "client": "ios"])
                body = #"{"token":"new"}"#
            } else {
                XCTAssertEqual(request.url?.path, "/api/v1/auth/session")
                body = #"{"username":null,"setup_required":true}"#
            }
            return (Data(body.utf8), HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!)
        }
    }

    func testCreateAccount() async throws {
        let url = URL(string: "https://myday.example")!
        let needed = try await MyDayClient.needsAccount(baseURL: url, transport: SetupStub())
        XCTAssertTrue(needed)
        let token = try await MyDayClient.createAccount(baseURL: url, username: "me", password: "pw", setupCode: "code", transport: SetupStub())
        XCTAssertEqual(token, "new")
    }

    func testSignIn() async throws {
        let url = URL(string: "https://myday.example")!
        let token = try await MyDayClient.signIn(baseURL: url, username: "me", password: "pw", transport: Stub(status: 200, body: #"{"token":"abc"}"#))
        XCTAssertEqual(token, "abc")
        do {
            _ = try await MyDayClient.signIn(baseURL: url, username: "me", password: "pw", transport: Stub(status: 403, body: #"{"detail":"Wrong username or password"}"#))
            XCTFail("Expected rejection")
        } catch { XCTAssertEqual(error as? MyDayError, .rejected("Wrong username or password")) }
    }
}
