import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

public enum EntryKind: String, Codable, CaseIterable, Identifiable, Sendable {
    case event, workout, journal
    public var id: String { rawValue }
    public var title: String { rawValue.capitalized }
}

public struct Entry: Codable, Identifiable, Sendable, Equatable {
    public let id: String
    public let kind: EntryKind
    public let title: String
    public let details: String
    public let startsAt: String?
    public let completed: Bool
    public let createdAt: String
    public let updatedAt: String
    /// Missing in caches written by earlier versions.
    public var exercises: [Exercise]?

    public var date: Date? { startsAt.flatMap(Self.parseDate) }
    public var createdDate: Date? { Self.parseDate(createdAt) }

    public static func local(_ draft: EntryDraft, now: Date = Date()) -> Entry {
        let timestamp = ISO8601DateFormatter().string(from: now)
        return Entry(id: UUID().uuidString, kind: draft.kind, title: draft.title,
                     details: draft.details, startsAt: draft.startsAt, completed: false,
                     createdAt: timestamp, updatedAt: timestamp, exercises: draft.exercises)
    }

    public func withCompleted(_ value: Bool, now: Date = Date()) -> Entry {
        Entry(id: id, kind: kind, title: title, details: details, startsAt: startsAt,
              completed: value, createdAt: createdAt,
              updatedAt: ISO8601DateFormatter().string(from: now), exercises: exercises)
    }

    public static func date(from value: String) -> Date? { parseDate(value) }

    private static func parseDate(_ value: String) -> Date? {
        let withFractions = ISO8601DateFormatter()
        withFractions.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return withFractions.date(from: value) ?? ISO8601DateFormatter().date(from: value)
    }
}

public struct EntryDraft: Encodable, Sendable {
    public var kind: EntryKind
    public var title: String
    public var details: String
    public var startsAt: String?
    public var exercises: [Exercise]

    public init(kind: EntryKind, title: String, details: String = "", date: Date? = nil, exercises: [Exercise] = []) {
        self.exercises = exercises
        self.kind = kind
        self.title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        self.details = details
        self.startsAt = date.map { ISO8601DateFormatter().string(from: $0) }
    }

    private enum CodingKeys: String, CodingKey { case kind, title, details, startsAt, exercises }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(kind, forKey: .kind)
        try container.encode(title, forKey: .title)
        try container.encode(details, forKey: .details)
        try container.encode(startsAt, forKey: .startsAt) // Sent even when nil, so an edit can clear the date.
        try container.encode(exercises, forKey: .exercises)
    }
}

public enum MyDayError: Error, Equatable, LocalizedError, Sendable {
    case invalidURL, missingToken, readOnlyToken, emptyTitle, unauthorized, server(Int), invalidResponse, rejected(String)

    public var errorDescription: String? {
        switch self {
        case .invalidURL: "MyDay requires a valid HTTPS server URL."
        case .missingToken: "Sign in to MyDay."
        case .readOnlyToken: "This sign-in cannot make changes."
        case .emptyTitle: "Enter a title."
        case .unauthorized: "Your session ended. Sign in again."
        case .server(let code): "MyDay returned HTTP \(code)."
        case .rejected(let reason): reason
        case .invalidResponse: "MyDay returned an unexpected response."
        }
    }
}

public protocol HTTPTransport: Sendable {
    func data(for request: URLRequest) async throws -> (Data, HTTPURLResponse)
}

public struct LiveHTTPTransport: HTTPTransport {
    public init() {}
    public func data(for request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let response = response as? HTTPURLResponse else { throw MyDayError.invalidResponse }
        return (data, response)
    }
}

public struct MyDayClient: Sendable {
    private let baseURL: URL
    private let token: String
    private let transport: any HTTPTransport

    public init(baseURL: URL, token: String, transport: any HTTPTransport = LiveHTTPTransport()) throws {
        guard baseURL.scheme?.lowercased() == "https", baseURL.host != nil else { throw MyDayError.invalidURL }
        guard !token.isEmpty else { throw MyDayError.missingToken }
        self.baseURL = baseURL
        self.token = token
        self.transport = transport
    }

    public func listEntries(kind: EntryKind? = nil) async throws -> [Entry] {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        var entries: [Entry] = []
        var seen = Set<String>()
        var offset = 0
        let pageSize = 200
        while true {
            var query = [URLQueryItem(name: "limit", value: String(pageSize)),
                         URLQueryItem(name: "offset", value: String(offset))]
            if let kind { query.append(URLQueryItem(name: "kind", value: kind.rawValue)) }
            let data = try await send(path: "api/v1/entries", query: query)
            let page = try decoder.decode([Entry].self, from: data)
            let previousCount = seen.count
            for entry in page where seen.insert(entry.id).inserted { entries.append(entry) }
            offset += page.count
            if page.count < pageSize { break }
            guard seen.count > previousCount else { throw MyDayError.invalidResponse }
        }
        return entries
    }

    /// Exchanges a username and password for a session token. The password is never stored.
    public static func signIn(baseURL: URL, username: String, password: String,
                              transport: any HTTPTransport = LiveHTTPTransport()) async throws -> String {
        try await openSession("login", ["username": username, "password": password], baseURL, transport)
    }

    /// Creates the server's one account. The setup code is its write token.
    public static func createAccount(baseURL: URL, username: String, password: String, setupCode: String,
                                     transport: any HTTPTransport = LiveHTTPTransport()) async throws -> String {
        try await openSession("setup", ["username": username, "password": password, "setup_code": setupCode], baseURL, transport)
    }

    /// Whether the server still waits for its account to be created.
    public static func needsAccount(baseURL: URL, transport: any HTTPTransport = LiveHTTPTransport()) async throws -> Bool {
        struct Reply: Decodable { let setup_required: Bool }
        let data = try await MyDayClient(baseURL: baseURL, token: "sign-in", transport: transport).send(path: "api/v1/auth/session")
        return try JSONDecoder().decode(Reply.self, from: data).setup_required
    }

    private static func openSession(_ endpoint: String, _ fields: [String: String], _ baseURL: URL, _ transport: any HTTPTransport) async throws -> String {
        struct Reply: Decodable { let token: String? }
        // These endpoints ignore this placeholder; it only satisfies the client's non-empty rule.
        let client = try MyDayClient(baseURL: baseURL, token: "sign-in", transport: transport)
        let body = try JSONEncoder().encode(fields.merging(["client": "ios"]) { $1 })
        let data = try await client.send(path: "api/v1/auth/" + endpoint, method: "POST", body: body)
        guard let token = try JSONDecoder().decode(Reply.self, from: data).token, !token.isEmpty else { throw MyDayError.invalidResponse }
        return token
    }

    public func signOut() async throws {
        _ = try await send(path: "api/v1/auth/logout", method: "POST")
    }

    public func requireWriteAccess() async throws {
        struct Access: Decodable { let canWrite: Bool }
        let data = try await send(path: "api/v1/access")
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        guard try decoder.decode(Access.self, from: data).canWrite else { throw MyDayError.readOnlyToken }
    }

    /// Creates an entry, or updates the one with `id` when given.
    public func create(_ draft: EntryDraft, replacing id: String? = nil) async throws -> Entry {
        guard !draft.title.isEmpty else { throw MyDayError.emptyTitle }
        let encoder = JSONEncoder()
        encoder.keyEncodingStrategy = .convertToSnakeCase
        let payload = try encoder.encode(draft)
        let data = try await send(path: id.map(entryPath) ?? "api/v1/entries", method: id == nil ? "POST" : "PATCH", body: payload)
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        return try decoder.decode(Entry.self, from: data)
    }

    public func setCompleted(id: String, to completed: Bool) async throws -> Entry {
        let path = try entryPath(id)
        let payload = try JSONEncoder().encode(["completed": completed])
        let data = try await send(path: path, method: "PATCH", body: payload)
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        return try decoder.decode(Entry.self, from: data)
    }

    public func delete(id: String) async throws {
        _ = try await send(path: entryPath(id), method: "DELETE")
    }

    private func entryPath(_ id: String) throws -> String {
        guard UUID(uuidString: id) != nil else { throw MyDayError.invalidResponse }
        return "api/v1/entries/\(id)"
    }

    func send(path: String, method: String = "GET", body: Data? = nil,
                      query: [URLQueryItem] = []) async throws -> Data {
        guard var components = URLComponents(url: baseURL, resolvingAgainstBaseURL: false) else { throw MyDayError.invalidURL }
        components.path = "/" + path
        components.queryItems = query.isEmpty ? nil : query
        guard let url = components.url else { throw MyDayError.invalidURL }
        var request = URLRequest(url: url)
        request.httpMethod = method
        request.timeoutInterval = 20
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        if let body {
            request.httpBody = body
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        let (data, response) = try await transport.data(for: request)
        if response.statusCode == 401 { throw MyDayError.unauthorized }
        if [403, 409, 429].contains(response.statusCode), let detail = try? JSONDecoder().decode([String: String].self, from: data)["detail"] {
            throw MyDayError.rejected(detail)
        }
        guard (200...299).contains(response.statusCode) else { throw MyDayError.server(response.statusCode) }
        return data
    }
}
