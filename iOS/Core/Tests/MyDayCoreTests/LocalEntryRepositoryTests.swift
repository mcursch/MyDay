import Foundation
import XCTest
@testable import MyDayCore

final class LocalEntryRepositoryTests: XCTestCase {
    func testEntriesSurviveReloadAndCompletion() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let repository = LocalEntryRepository(fileURL: directory.appendingPathComponent("MyDay/entries.json"))
        XCTAssertTrue(try repository.load().isEmpty)
        let entry = Entry.local(EntryDraft(kind: .workout, title: "Run", details: "30 minutes"))
        try repository.save([entry])
        let reloaded = try LocalEntryRepository(fileURL: repository.fileURL).load()
        XCTAssertEqual(reloaded, [entry])
        let completed = reloaded[0].withCompleted(true)
        try repository.save([completed])
        XCTAssertTrue(try repository.load()[0].completed)
        XCTAssertEqual(try repository.load()[0].createdAt, entry.createdAt)
        try repository.save([])
        XCTAssertTrue(try repository.load().isEmpty)
    }

    func testCorruptFileIsNotSilentlyDiscarded() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let file = directory.appendingPathComponent("entries.json")
        try Data("not JSON".utf8).write(to: file)
        let repository = LocalEntryRepository(fileURL: file)
        XCTAssertThrowsError(try repository.load())
        XCTAssertEqual(try String(contentsOf: file, encoding: .utf8), "not JSON")
    }
}
