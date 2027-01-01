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

public struct LiftMax: Decodable, Sendable, Equatable, Identifiable {
    public let id: String
    public let title: String
    public let group: String
    /// Measured in reps, with any added weight, instead of a one-rep weight.
    public let bodyweight: Bool
    public let weight: Double?
    public let reps: Int?
    public let unit: String?
    public let oneRepMax: Double?
    public let source: String?
    public let at: String?

    private enum CodingKeys: String, CodingKey { case id, title, group, bodyweight, weight, reps, unit, oneRepMax = "one_rep_max", source, at }

    /// "225 lb × 2" or "10 reps with 25 lb added"; nil when there is no max yet.
    public var summary: String? {
        guard let reps, let unit else { return nil }
        if bodyweight { return "\(reps) rep\(reps == 1 ? "" : "s")" + (weight.map { " with \(Exercise.number($0)) \(unit) added" } ?? "") }
        return weight.map { "\(Exercise.number($0)) \(unit) × \(reps)" }
    }

    /// The estimated one-rep max, when the max itself took several reps.
    public var estimate: String? {
        guard !bodyweight, let reps, reps > 1, let oneRepMax, let unit else { return nil }
        return "about \(Exercise.number(oneRepMax)) \(unit) for 1"
    }
}

public struct StrengthReport: Decodable, Sendable, Equatable {
    public let profile: StrengthProfile?
    public let ranks: [String]
    public let overall: String?
    public let muscles: [MuscleRank]
    public let uncounted: [String]
    public let maxes: [LiftMax]
}

extension MyDayClient {
    public func strength() async throws -> StrengthReport {
        try JSONDecoder().decode(StrengthReport.self, from: await send(path: "api/v1/strength"))
    }

    /// A nil `reps` removes the entered max, going back to the best logged lift.
    public func setMax(_ lift: String, weight: Double?, reps: Int?, unit: String) async throws -> StrengthReport {
        struct Body: Encodable { let weight: Double?; let reps: Int; let unit: String }
        let body = try reps.map { try JSONEncoder().encode(Body(weight: weight, reps: $0, unit: unit)) }
        let data = try await send(path: "api/v1/strength/maxes/\(lift)", method: body == nil ? "DELETE" : "PUT", body: body)
        return try JSONDecoder().decode(StrengthReport.self, from: data)
    }

    public func saveStrengthProfile(_ profile: StrengthProfile) async throws -> StrengthReport {
        let data = try await send(path: "api/v1/strength/profile", method: "PUT", body: JSONEncoder().encode(profile))
        return try JSONDecoder().decode(StrengthReport.self, from: data)
    }
}
