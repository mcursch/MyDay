import Foundation
import Combine
import MyDayCore

/// The VPS is authoritative. A separate on-device JSON file caches server records for offline reading.
@MainActor
final class MyDayStore: ObservableObject {
    @Published private(set) var entries: [Entry] = []
    @Published private(set) var expenses: [Expense] = []
    @Published private(set) var isConnected: Bool
    @Published private(set) var isRefreshing = false
    @Published private(set) var showingCachedData = false
    @Published var errorMessage: String?

    private let server = URL(string: "https://myday.srv1891388.hstgr.cloud")!
    private let cache: LocalEntryRepository
    private let expenseCache: LocalRepository<Expense>
    private var token: String?

    init() {
        let folder = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        // Keep the previous local-only prototype's entries.json untouched.
        cache = LocalEntryRepository(fileURL: folder.appendingPathComponent("MyDay/server-cache.json"))
        expenseCache = LocalRepository(fileURL: folder.appendingPathComponent("MyDay/expense-cache.json"))
        token = TokenVault.read()
        isConnected = token != nil
        do {
            entries = try cache.load()
            expenses = try expenseCache.load()
            showingCachedData = !entries.isEmpty || !expenses.isEmpty
        } catch {
            errorMessage = "Could not open the local cache: \(error.localizedDescription)"
        }
    }

    private func client() throws -> MyDayClient {
        try MyDayClient(baseURL: server, token: token ?? "")
    }

    func connect(with rawToken: String) async -> Bool {
        let candidate = rawToken.trimmingCharacters(in: .whitespacesAndNewlines)
        isRefreshing = true
        defer { isRefreshing = false }
        do {
            let api = try MyDayClient(baseURL: server, token: candidate)
            try await api.requireWriteAccess()
            let remote = try await api.listEntries()
            try TokenVault.save(candidate)
            token = candidate
            isConnected = true
            receive(remote)
            await refreshExpenses()
            return true
        } catch {
            errorMessage = error.localizedDescription
            return false
        }
    }

    func refresh() async {
        guard isConnected, !isRefreshing else { return }
        isRefreshing = true
        defer { isRefreshing = false }
        do {
            let remote = try await client().listEntries()
            receive(remote)
            await refreshExpenses()
        } catch {
            showingCachedData = true
            errorMessage = "Could not reach MyDay. Showing last synced entries; changes require a connection. \(error.localizedDescription)"
        }
    }

    /// A failed POST leaves the draft open for retry; it is never claimed as saved locally.
    func add(_ draft: EntryDraft) async -> Bool {
        do {
            let created = try await client().create(draft)
            entries.removeAll { $0.id == created.id }
            entries.insert(created, at: 0)
            showingCachedData = false
            errorMessage = nil
            cacheSnapshot()
            return true
        } catch {
            errorMessage = "Not saved to MyDay: \(error.localizedDescription)"
            return false
        }
    }

    func toggle(_ entry: Entry) async {
        do {
            let updated = try await client().setCompleted(id: entry.id, to: !entry.completed)
            if let index = entries.firstIndex(where: { $0.id == entry.id }) { entries[index] = updated }
            showingCachedData = false
            errorMessage = nil
            cacheSnapshot()
        } catch {
            errorMessage = "Not updated on MyDay: \(error.localizedDescription)"
        }
    }

    func delete(_ entry: Entry) async {
        do {
            try await client().delete(id: entry.id)
            entries.removeAll { $0.id == entry.id }
            showingCachedData = false
            errorMessage = nil
            cacheSnapshot()
        } catch {
            errorMessage = "Not deleted from MyDay: \(error.localizedDescription)"
        }
    }

    /// Kept separate so a problem with expenses never hides freshly loaded entries.
    private func refreshExpenses() async {
        do {
            expenses = try await client().listExpenses()
            cacheSnapshot()
        } catch {
            errorMessage = "Could not refresh expenses: \(error.localizedDescription)"
        }
    }

    func save(_ draft: ExpenseDraft, id: String?) async -> Bool {
        do {
            let saved = try await client().saveExpense(draft, id: id)
            expenses.removeAll { $0.id == saved.id }
            expenses.insert(saved, at: expenses.firstIndex { $0.spentOn <= saved.spentOn } ?? expenses.endIndex)
            errorMessage = nil
            cacheSnapshot()
            return true
        } catch {
            errorMessage = "Not saved to MyDay: \(error.localizedDescription)"
            return false
        }
    }

    func delete(_ expense: Expense) async {
        do {
            try await client().deleteExpense(id: expense.id)
            expenses.removeAll { $0.id == expense.id }
            errorMessage = nil
            cacheSnapshot()
        } catch {
            errorMessage = "Not deleted from MyDay: \(error.localizedDescription)"
        }
    }

    func disconnect() {
        TokenVault.clear()
        token = nil
        isConnected = false
        entries = []
        expenses = []
        showingCachedData = false
        errorMessage = nil
        try? expenseCache.save([])
        try? cache.save([]) // Clear private cached server data on sign-out.
    }

    private func receive(_ remote: [Entry]) {
        entries = remote
        showingCachedData = false
        errorMessage = nil
        cacheSnapshot()
    }

    private func cacheSnapshot() {
        do {
            try cache.save(entries)
            try expenseCache.save(expenses)
        } catch {
            errorMessage = "MyDay is updated, but this iPhone could not cache the result: \(error.localizedDescription)"
        }
    }
}
