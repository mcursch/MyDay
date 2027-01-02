#if DEBUG
import Foundation
import MyDayCore

/// Made-up data for screenshots and UI tests: launch with `-demo YES`. Never part of a release build.
final class DemoServer: HTTPTransport, @unchecked Sendable {
    static var isOn: Bool { UserDefaults.standard.bool(forKey: "demo") }

    private let lock = NSLock()
    private var amounts: [String: Double] = [:]
    private let habits: [(title: String, icon: String, unit: String, target: Double, streak: Int)] = [
        ("Drink water", "water", "glasses", 8, 28), ("Gym / workout", "gym", "min", 45, 3), ("Sleep", "sleep", "hours", 8, 2),
        ("Skincare", "sun", "once", 1, 46), ("Meditation", "leaf", "min", 10, 16), ("Read", "book", "min", 20, 10),
    ]

    private func id(_ n: Int) -> String { "00000000-0000-0000-0000-00000000000\(n)" }
    private func day(_ offset: Int) -> Date { Calendar.current.date(byAdding: .day, value: offset, to: .now)! }

    func data(for request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let path = request.url!.path.replacingOccurrences(of: "/api/v1/", with: "")
        let reply = lock.withLock { answer(path, request) }
        let data = try reply as? Data ?? JSONSerialization.data(withJSONObject: reply ?? [:])
        return (data, HTTPURLResponse(url: request.url!, statusCode: reply == nil ? 404 : 200, httpVersion: nil, headerFields: nil)!)
    }

    private func answer(_ path: String, _ request: URLRequest) -> Any? {
        let parts = path.split(separator: "/").map(String.init)
        if request.httpMethod == "PUT", parts.count == 4, parts[2] == "days", let body = request.httpBody {
            amounts[parts[1]] = (try? JSONDecoder().decode([String: Double].self, from: body))?["amount"]
            return [String: Any]()
        }
        guard request.httpMethod == "GET" else { return nil }
        switch path {
        case "auth/session": return ["username": "maya", "setup_required": false] as [String: Any]
        case "entries": return entries
        case "expenses": return [expense(1, "Groceries", 5420, "Groceries", 0), expense(2, "Lunch with Sam", 1875, "Dining", 0), expense(3, "Train pass", 8800, "Transport", -3)]
        case "strength": return Data(Self.strength.utf8)
        case "habits": return report
        case "imports", "connections": return [Any]()
        case "finance": return ["portfolio": portfolio, "accounts": [Any](), "holdings": [Any](), "transactions": [Any]()] as [String: Any]
        default: return nil
        }
    }

    private var report: [String: Any] {
        let list = habits.enumerated().map { n, habit -> [String: Any] in
            var week: [String: Any] = [:]
            for back in 1...6 where back <= habit.streak { week[Expense.day(from: day(-back))] = ["amount": habit.target, "done": true] as [String: Any] }
            let amount = amounts[id(n)] ?? 0
            if amount > 0 { week[Expense.day(from: .now)] = ["amount": amount, "done": amount >= habit.target] as [String: Any] }
            return ["id": id(n), "title": habit.title, "icon": habit.icon, "unit": habit.unit, "target": habit.target,
                    "streak": habit.streak + (amount >= habit.target ? 1 : 0), "week": week]
        }
        var progress: [String: Any] = [:]
        for back in 1...181 {
            let luck = (back * back * 7 + back * 13) % 11
            let done = back < 7 ? habits.filter { back <= $0.streak }.count : back > 130 ? min(6, luck / 2) : [6, 6, 5, 4, 6, 3, 2, 5, 6, 1, 0][luck]
            if done > 0 { progress[Expense.day(from: day(-back))] = ["done": done, "total": 6] }
        }
        return ["streak": 47, "habits": list, "progress": progress]
    }

    private var entries: [[String: Any]] {
        func entry(_ n: Int, _ kind: String, _ title: String, _ details: String, _ offset: Int, _ hour: Int, _ exercises: [Any] = []) -> [String: Any] {
            let at = ISO8601DateFormatter().string(from: Calendar.current.date(bySettingHour: hour, minute: 0, second: 0, of: day(offset))!)
            return ["id": id(n), "kind": kind, "title": title, "details": details, "starts_at": at, "completed": false, "created_at": at, "updated_at": at, "exercises": exercises]
        }
        let sets = Array(repeating: ["reps": 5, "weight": 185] as [String: Any], count: 3)
        return [
            entry(6, "event", "Flight to Denver", "", 9, 7), entry(5, "event", "Team planning", "Bring the roadmap", 5, 10), entry(4, "event", "Dentist", "", 2, 14),
            entry(1, "event", "Dinner with Sam", "Table for two", 0, 19),
            entry(2, "workout", "Push day", "Felt strong", 0, 7, [["name": "Bench press", "type": "strength", "unit": "lb", "sets": sets] as [String: Any]]),
            entry(3, "journal", "A calm start", "Walked before breakfast and watched the sun come up.", 0, 8),
        ]
    }

    private func expense(_ n: Int, _ title: String, _ cents: Int, _ category: String, _ offset: Int) -> [String: Any] {
        let at = ISO8601DateFormatter().string(from: day(offset))
        return ["id": id(n), "title": title, "amount_cents": cents, "category": category, "spent_on": Expense.day(from: day(offset)), "notes": "", "created_at": at, "updated_at": at]
    }

    private var portfolio: [String: Any] {
        let points = (0...60).map { n -> [String: Double] in
            let step = Double(n)
            let value: Double = 24_000 + step * 38 + 420 * sin(step / 4)
            return ["t": day(n - 60).timeIntervalSince1970, "v": value]
        }
        return ["currency": "USD", "estimated": false, "mixed": false, "points": points]
    }

    private static let strength = #"""
{"profile":{"bodyweight":170.0,"unit":"lb","standard":"men"},"ranks":["Newbie","Novice","Intermediate","Advanced","Elite","World class"],"overall":"Intermediate","muscles":[{"id":"chest","title":"Chest","level":2,"rank":"Intermediate","progress":0.298,"best":"Bench press: 185 lb × 5 reps","best_at":"2026-12-30T12:00:00Z","next":"Advanced at about 259 lb for one rep"},{"id":"shoulders","title":"Shoulders","level":1,"rank":"Novice","progress":0.929,"best":"Overhead press: 105 lb × 6 reps","best_at":"2026-12-30T12:00:00Z","next":"Intermediate at about 130 lb for one rep"},{"id":"traps","title":"Traps","level":2,"rank":"Intermediate","progress":0.688,"best":"Barbell row: 155 lb × 8 reps","best_at":"2026-12-30T12:00:00Z","next":"Advanced at about 216 lb for one rep"},{"id":"lats","title":"Lats","level":2,"rank":"Intermediate","progress":0.688,"best":"Barbell row: 155 lb × 8 reps","best_at":"2026-12-30T12:00:00Z","next":"Advanced at about 216 lb for one rep"},{"id":"lower_back","title":"Lower back","level":2,"rank":"Intermediate","progress":0.439,"best":"Deadlift: 315 lb × 3 reps","best_at":"2026-12-30T12:00:00Z","next":"Advanced at about 405 lb for one rep"},{"id":"biceps","title":"Biceps","level":2,"rank":"Intermediate","progress":0.036,"best":"Barbell row: 155 lb × 8 reps","best_at":"2026-12-30T12:00:00Z","next":"Advanced at about 269 lb for one rep"},{"id":"triceps","title":"Triceps","level":1,"rank":"Novice","progress":0.633,"best":"Bench press: 185 lb × 5 reps","best_at":"2026-12-30T12:00:00Z","next":"Intermediate at about 248 lb for one rep"},{"id":"forearms","title":"Forearms","level":2,"rank":"Intermediate","progress":0.036,"best":"Barbell row: 155 lb × 8 reps","best_at":"2026-12-30T12:00:00Z","next":"Advanced at about 269 lb for one rep"},{"id":"abs","title":"Abs","level":null,"rank":null,"progress":0,"best":null,"best_at":null,"next":null},{"id":"glutes","title":"Glutes","level":2,"rank":"Intermediate","progress":0.439,"best":"Deadlift: 315 lb × 3 reps","best_at":"2026-12-30T12:00:00Z","next":"Advanced at about 405 lb for one rep"},{"id":"quads","title":"Quads","level":2,"rank":"Intermediate","progress":0.322,"best":"Back squat: 245 lb × 5 reps","best_at":"2026-12-30T12:00:00Z","next":"Advanced at about 345 lb for one rep"},{"id":"hamstrings","title":"Hamstrings","level":2,"rank":"Intermediate","progress":0.439,"best":"Deadlift: 315 lb × 3 reps","best_at":"2026-12-30T12:00:00Z","next":"Advanced at about 405 lb for one rep"},{"id":"calves","title":"Calves","level":null,"rank":null,"progress":0,"best":null,"best_at":null,"next":null}],"uncounted":[],"maxes":[{"id":"bench press","title":"Bench press","group":"Chest","bodyweight":false,"weight":185.0,"reps":5,"unit":"lb","one_rep_max":216,"source":"log","at":"2026-12-30T12:00:00Z"},{"id":"deadlift","title":"Deadlift","group":"Glutes","bodyweight":false,"weight":315.0,"reps":3,"unit":"lb","one_rep_max":347,"source":"log","at":"2026-12-30T12:00:00Z"},{"id":"barbell row","title":"Barbell row","group":"Lats","bodyweight":false,"weight":155.0,"reps":8,"unit":"lb","one_rep_max":196,"source":"log","at":"2026-12-30T12:00:00Z"},{"id":"back squat","title":"Back squat","group":"Quads","bodyweight":false,"weight":245.0,"reps":5,"unit":"lb","one_rep_max":286,"source":"log","at":"2026-12-30T12:00:00Z"},{"id":"overhead press","title":"Overhead press","group":"Shoulders","bodyweight":false,"weight":105.0,"reps":6,"unit":"lb","one_rep_max":126,"source":"log","at":"2026-12-30T12:00:00Z"},{"id":"barbell curl","title":"Barbell curl","group":"Biceps","bodyweight":false,"weight":75.0,"reps":8,"unit":"lb","one_rep_max":95,"source":"log","at":"2026-12-30T12:00:00Z"}]}
"""#
}
#endif
