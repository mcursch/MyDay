import Foundation

public struct StrengthProfile: Codable, Sendable, Equatable {
    public var bodyweight: Double
    public var unit: String
    public var standard: String

    public init(bodyweight: Double, unit: String, standard: String) {
        self.bodyweight = bodyweight
        self.unit = unit
        self.standard = standard
    }
}

public struct MuscleRank: Decodable, Sendable, Equatable, Identifiable {
    public let id: String
    public let title: String
    public let level: Int?
    public let rank: String?
    public let progress: Double
    public let best: String?
    public let next: String?
}

public struct StrengthReport: Decodable, Sendable, Equatable {
    public let profile: StrengthProfile?
    public let ranks: [String]
    public let overall: String?
    public let muscles: [MuscleRank]
    public let uncounted: [String]
}

extension MyDayClient {
    public func strength() async throws -> StrengthReport {
        try JSONDecoder().decode(StrengthReport.self, from: await send(path: "api/v1/strength"))
    }

    public func saveStrengthProfile(_ profile: StrengthProfile) async throws -> StrengthReport {
        let data = try await send(path: "api/v1/strength/profile", method: "PUT", body: JSONEncoder().encode(profile))
        return try JSONDecoder().decode(StrengthReport.self, from: data)
    }
}
