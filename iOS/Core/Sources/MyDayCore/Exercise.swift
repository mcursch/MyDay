import Foundation

public enum ExerciseType: String, Codable, CaseIterable, Identifiable, Sendable {
    case strength, timed, cardio
    public var id: String { rawValue }
    public var title: String { self == .strength ? "Reps" : rawValue.capitalized }
    public var units: [String] { self == .cardio ? ["mi", "km"] : ["lb", "kg"] }
}

public struct ExerciseSet: Codable, Sendable, Equatable {
    public var reps: Int?
    public var weight: Double?
    public var seconds: Int?
    public var distance: Double?

    public init(reps: Int? = nil, weight: Double? = nil, seconds: Int? = nil, distance: Double? = nil) {
        self.reps = reps
        self.weight = weight
        self.seconds = seconds
        self.distance = distance
    }
}

public struct Exercise: Codable, Sendable, Equatable {
    public var name: String
    public var type: ExerciseType
    public var unit: String
    public var sets: [ExerciseSet]

    public init(name: String, type: ExerciseType, unit: String, sets: [ExerciseSet]) {
        self.name = name
        self.type = type
        self.unit = unit
        self.sets = sets
    }

    /// "3 × 10 @ 135 lb, 1 × 8 @ 145 lb": identical sets in a row are grouped.
    public var summary: String {
        var runs: [(text: String, count: Int)] = []
        for text in sets.map(describe) {
            if runs.last?.text == text { runs[runs.count - 1].count += 1 } else { runs.append((text, 1)) }
        }
        return runs.map { $0.count > 1 || type == .strength ? "\($0.count) × \($0.text)" : $0.text }.joined(separator: ", ")
    }

    private func describe(_ set: ExerciseSet) -> String {
        let measure = (type == .cardio ? set.distance : set.weight).flatMap { $0 > 0 ? "\(Self.number($0)) \(unit)" : nil }
        if type == .strength { return "\(set.reps ?? 0)" + (measure.map { " @ " + $0 } ?? "") }
        let total = set.seconds ?? 0
        let clock = total >= 3600 ? String(format: "%d:%02d:%02d", total / 3600, total / 60 % 60, total % 60)
                                  : String(format: "%d:%02d", total / 60, total % 60)
        return clock + (measure.map { " · " + $0 } ?? "")
    }

    public static func number(_ value: Double) -> String {
        value.formatted(.number.precision(.fractionLength(0...2)).grouping(.never))
    }

    /// Accepts either decimal separator; nil for anything that is not a plain non-negative number.
    public static func value(from text: String) -> Double? {
        let plain = text.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: ",", with: ".")
        guard !plain.isEmpty, plain.allSatisfy({ $0 == "." || ($0.isASCII && $0.isNumber) }) else { return nil }
        return Double(plain)
    }

    /// The most recent time this exercise was logged. Entries are newest first.
    public static func lastTime(_ name: String, in entries: [Entry], except id: String? = nil) -> Exercise? {
        for entry in entries where entry.id != id {
            if let match = entry.exercises?.first(where: { $0.name.caseInsensitiveCompare(name) == .orderedSame }) { return match }
        }
        return nil
    }
}

public struct ExerciseGroup: Identifiable, Sendable {
    public let name: String
    public let type: ExerciseType
    public let exercises: [String]
    public var id: String { name }

    public static let library: [ExerciseGroup] = [
        ExerciseGroup(name: "Chest", type: .strength, exercises: ["Bench press", "Incline bench press", "Dumbbell bench press", "Incline dumbbell press", "Chest fly", "Cable crossover", "Push-up", "Dip"]),
        ExerciseGroup(name: "Back", type: .strength, exercises: ["Deadlift", "Pull-up", "Chin-up", "Lat pulldown", "Barbell row", "Dumbbell row", "Seated cable row", "T-bar row", "Back extension"]),
        ExerciseGroup(name: "Legs", type: .strength, exercises: ["Back squat", "Front squat", "Goblet squat", "Leg press", "Romanian deadlift", "Lunge", "Bulgarian split squat", "Leg extension", "Leg curl", "Hip thrust", "Calf raise"]),
        ExerciseGroup(name: "Shoulders", type: .strength, exercises: ["Overhead press", "Dumbbell shoulder press", "Lateral raise", "Front raise", "Rear delt fly", "Face pull", "Shrug"]),
        ExerciseGroup(name: "Arms", type: .strength, exercises: ["Barbell curl", "Dumbbell curl", "Hammer curl", "Preacher curl", "Triceps pushdown", "Skull crusher", "Overhead triceps extension"]),
        ExerciseGroup(name: "Core", type: .strength, exercises: ["Crunch", "Hanging leg raise", "Cable crunch", "Russian twist", "Ab wheel rollout"]),
        ExerciseGroup(name: "Full body", type: .strength, exercises: ["Kettlebell swing", "Clean and jerk", "Snatch", "Power clean", "Thruster", "Burpee"]),
        ExerciseGroup(name: "Holds", type: .timed, exercises: ["Plank", "Side plank", "Wall sit", "Dead hang", "Farmer's carry"]),
        ExerciseGroup(name: "Cardio", type: .cardio, exercises: ["Run", "Walk", "Ride", "Row", "Swim", "Elliptical", "Stair climber", "Hike", "Jump rope"])
    ]
}
