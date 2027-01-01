import Foundation

/// Atomic JSON persistence in the app sandbox; no network or account required.
public struct LocalRepository<Item: Codable> {
    public let fileURL: URL

    public init(fileURL: URL) {
        self.fileURL = fileURL
    }

    public func load() throws -> [Item] {
        guard FileManager.default.fileExists(atPath: fileURL.path) else { return [] }
        return try JSONDecoder().decode([Item].self, from: Data(contentsOf: fileURL))
    }

    public func save(_ items: [Item]) throws {
        try FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(),
                                                withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(items).write(to: fileURL, options: .atomic)
    }
}

public typealias LocalEntryRepository = LocalRepository<Entry>
