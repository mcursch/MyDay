import Foundation
import Combine
import MyDayCore

@MainActor
final class MyDayStore: ObservableObject {
    @Published private(set) var entries: [Entry] = []
    @Published private(set) var isConnected: Bool
    @Published private(set) var isBusy = false
    @Published var errorMessage: String?

    private let server = URL(string: "https://myday.srv1891388.hstgr.cloud")!
    private var token: String?

    init() {
        token = TokenVault.read()
        isConnected = token != nil
    }

    private func client() throws -> MyDayClient {
        try MyDayClient(baseURL: server, token: token ?? "")
    }

    func connect(with rawToken: String) async {
        let candidate = rawToken.trimmingCharacters(in: .whitespacesAndNewlines)
        isBusy = true
        defer { isBusy = false }
        do {
            let api = try MyDayClient(baseURL: server, token: candidate)
            try await api.requireWriteAccess()
            let fetched = try await api.listEntries()
            try TokenVault.save(candidate)
            token = candidate
            entries = fetched
            isConnected = true
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func refresh() async {
        guard isConnected else { return }
        isBusy = true
        defer { isBusy = false }
        do {
            entries = try await client().listEntries()
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func add(_ draft: EntryDraft) async -> Bool {
        isBusy = true
        defer { isBusy = false }
        do {
            let entry = try await client().create(draft)
            entries.insert(entry, at: 0)
            errorMessage = nil
            return true
        } catch {
            errorMessage = error.localizedDescription
            return false
        }
    }

    func toggle(_ entry: Entry) async {
        do {
            let updated = try await client().setCompleted(id: entry.id, to: !entry.completed)
            if let index = entries.firstIndex(where: { $0.id == entry.id }) { entries[index] = updated }
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func delete(_ entry: Entry) async {
        do {
            try await client().delete(id: entry.id)
            entries.removeAll { $0.id == entry.id }
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func disconnect() {
        TokenVault.clear()
        token = nil
        entries = []
        errorMessage = nil
        isConnected = false
    }
}
