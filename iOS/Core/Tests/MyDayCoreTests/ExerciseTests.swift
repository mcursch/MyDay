import XCTest
@testable import MyDayCore

final class ExerciseTests: XCTestCase {
    func testSummaryGroupsSets() {
        let ten = ExerciseSet(reps: 10, weight: 135)
        XCTAssertEqual(Exercise(name: "Bench", type: .strength, unit: "lb", sets: [ten, ten, ExerciseSet(reps: 8, weight: 137.5)]).summary,
                       "2 × 10 @ 135 lb, 1 × 8 @ 137.5 lb")
        XCTAssertEqual(Exercise(name: "Push-up", type: .strength, unit: "lb", sets: [ExerciseSet(reps: 20)]).summary, "1 × 20")
        XCTAssertEqual(Exercise(name: "Run", type: .cardio, unit: "mi", sets: [ExerciseSet(seconds: 3725, distance: 6.2)]).summary, "1:02:05 · 6.2 mi")
        XCTAssertEqual(Exercise(name: "Plank", type: .timed, unit: "lb", sets: [ExerciseSet(seconds: 60), ExerciseSet(seconds: 60)]).summary, "2 × 1:00")
    }

    func testNumberInput() {
        XCTAssertEqual(Exercise.value(from: " 137,5 "), 137.5)
        for bad in ["", "-5", "1.2.3", "abc", "1e5"] { XCTAssertNil(Exercise.value(from: bad), bad) }
    }

    func testServerRoundTripAndOldCache() throws {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        let base = #""id":"a","kind":"workout","title":"T","details":"","starts_at":null,"completed":false,"created_at":"x","updated_at":"x""#
        XCTAssertNil(try decoder.decode(Entry.self, from: Data("{\(base)}".utf8)).exercises)
        let json = "{\(base)," + #""exercises":[{"name":"Run","type":"cardio","unit":"km","sets":[{"reps":null,"weight":null,"seconds":60,"distance":1.5}]}]}"#
        let entry = try decoder.decode(Entry.self, from: Data(json.utf8))
        XCTAssertEqual(entry.exercises?[0].sets, [ExerciseSet(seconds: 60, distance: 1.5)])
        XCTAssertEqual(Exercise.lastTime("run", in: [entry])?.unit, "km")
        XCTAssertNil(Exercise.lastTime("run", in: [entry], except: "a"))
    }
}
