import XCTest
@testable import MyDayCore

final class StrengthTests: XCTestCase {
    func testDecodesServerReport() throws {
        let json = #"{"profile":null,"ranks":["Newbie"],"overall":null,"uncounted":["Sled"],"maxes":[{"id":"bench press","title":"Bench press","group":"Chest","bodyweight":false,"weight":185,"reps":5,"unit":"lb","one_rep_max":216,"source":"log","at":"x"},{"id":"dip","title":"Dip","group":"Chest","bodyweight":true,"weight":null,"reps":10,"unit":"lb","one_rep_max":null,"source":"set","at":"x"},{"id":"snatch","title":"Snatch","group":"Shoulders","bodyweight":false,"weight":null,"reps":null,"unit":null,"one_rep_max":null,"source":null,"at":null}],"muscles":[{"id":"lower_back","title":"Lower back","level":0,"rank":"Newbie","progress":0.5,"best":"Deadlift: 60 kg × 5 reps","best_at":"2026-01-01T10:00:00Z","next":"Novice"},{"id":"abs","title":"Abs","level":null,"rank":null,"progress":0,"best":null,"best_at":null,"next":null}]}"#
        let report = try JSONDecoder().decode(StrengthReport.self, from: Data(json.utf8))
        XCTAssertEqual(report.muscles[0].level, 0)
        XCTAssertNil(report.muscles[1].rank)
        XCTAssertNil(report.profile)
        XCTAssertEqual(report.maxes.map(\.summary), ["185 lb × 5", "10 reps", nil])
        XCTAssertEqual(report.maxes.map(\.estimate), ["about 216 lb for 1", nil, nil])
    }

    func testMaxPathIsEncoded() async throws {
        struct Stub: HTTPTransport {
            func data(for request: URLRequest) async throws -> (Data, HTTPURLResponse) {
                XCTAssertEqual(request.url?.absoluteString, "https://myday.example/api/v1/strength/maxes/bench%20press")
                XCTAssertEqual(request.httpMethod, "PUT")
                return (Data(), HTTPURLResponse(url: request.url!, statusCode: 500, httpVersion: nil, headerFields: nil)!)
            }
        }
        let client = try MyDayClient(baseURL: URL(string: "https://myday.example")!, token: "t", transport: Stub())
        do { _ = try await client.setMax("bench press", weight: 225, reps: 1, unit: "lb"); XCTFail("Expected an error") }
        catch { XCTAssertEqual(error as? MyDayError, .server(500)) }
    }
}
