import Foundation

/// Amounts are whole cents; `spentOn` is a calendar date (yyyy-MM-dd), not an instant.
public struct Expense: Codable, Identifiable, Sendable, Equatable {
    public let id: String
    public let title: String
    public let amountCents: Int
    public let category: String
    public let spentOn: String
    public let notes: String

    public var date: Date? { Self.dayFormatter().date(from: spentOn) }
    public var amountText: String { Self.currency(amountCents) }

    public static let categories = ["Groceries", "Dining", "Housing", "Bills", "Transport",
                                    "Health", "Shopping", "Entertainment", "Other"]

    public static func currency(_ cents: Int) -> String {
        (Decimal(cents) / 100).formatted(.currency(code: "USD"))
    }

    public static func day(from date: Date) -> String { dayFormatter().string(from: date) }

    /// Accepts "12", "12.5", or "12,50". Grouped or ambiguous input such as "1,234" is rejected.
    public static func cents(from text: String) -> Int? {
        let parts = text.trimmingCharacters(in: .whitespaces)
            .split(omittingEmptySubsequences: false) { $0 == "." || $0 == "," }.map(String.init)
        let digits = parts.joined()
        guard (1...2).contains(parts.count), (1...8).contains(parts[0].count),
              digits.allSatisfy({ $0.isASCII && $0.isNumber }), let whole = Int(parts[0]) else { return nil }
        var fraction = 0
        if parts.count == 2 {
            guard (1...2).contains(parts[1].count), let value = Int(parts[1]) else { return nil }
            fraction = parts[1].count == 1 ? value * 10 : value
        }
        let total = whole * 100 + fraction
        return total > 0 ? total : nil
    }

    private static func dayFormatter() -> DateFormatter {
        let formatter = DateFormatter()
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter
    }
}

public struct ExpenseDraft: Encodable, Sendable {
    public var title: String
    public var amountCents: Int
    public var category: String
    public var spentOn: String
    public var notes: String

    public init(title: String, amountCents: Int, category: String, date: Date, notes: String = "") {
        self.title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        self.amountCents = amountCents
        self.category = category
        self.spentOn = Expense.day(from: date)
        self.notes = notes
    }
}

extension MyDayClient {
    public func listExpenses() async throws -> [Expense] {
        var expenses: [Expense] = []
        let pageSize = 200
        while true {
            let data = try await send(path: "api/v1/expenses", query: [
                URLQueryItem(name: "limit", value: String(pageSize)),
                URLQueryItem(name: "offset", value: String(expenses.count))])
            let page = try Self.decoder().decode([Expense].self, from: data)
            expenses += page
            if page.count < pageSize { return expenses }
        }
    }

    /// Creates an expense, or updates the one with `id` when given.
    public func saveExpense(_ draft: ExpenseDraft, id: String? = nil) async throws -> Expense {
        guard !draft.title.isEmpty else { throw MyDayError.emptyTitle }
        let encoder = JSONEncoder()
        encoder.keyEncodingStrategy = .convertToSnakeCase
        let path = try id.map(expensePath) ?? "api/v1/expenses"
        let data = try await send(path: path, method: id == nil ? "POST" : "PATCH", body: encoder.encode(draft))
        return try Self.decoder().decode(Expense.self, from: data)
    }

    public func deleteExpense(id: String) async throws {
        _ = try await send(path: expensePath(id), method: "DELETE")
    }

    private func expensePath(_ id: String) throws -> String {
        guard UUID(uuidString: id) != nil else { throw MyDayError.invalidResponse }
        return "api/v1/expenses/\(id)"
    }

    private static func decoder() -> JSONDecoder {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        return decoder
    }
}
