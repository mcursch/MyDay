import Foundation
import Combine
import MyDayCore

@MainActor
final class MyDayStore: ObservableObject {
    @Published private(set) var entries: [Entry] = []
    @Published var errorMessage: String?

    private let repository: LocalEntryRepository
    private var canSave = true

    init() {
        let folder = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        repository = LocalEntryRepository(fileURL: folder.appendingPathComponent("MyDay/entries.json"))
        do {
            entries = try repository.load()
        } catch {
            canSave = false // Preserve a damaged file instead of silently replacing it.
            errorMessage = "Your local entries could not be opened: \(error.localizedDescription)"
        }
    }

    func refresh() async {
        do {
            entries = try repository.load()
            canSave = true
            errorMessage = nil
        } catch {
            canSave = false
            errorMessage = "Your local entries could not be opened: \(error.localizedDescription)"
        }
    }

    func add(_ draft: EntryDraft) async -> Bool {
        guard !draft.title.isEmpty else { errorMessage = MyDayError.emptyTitle.localizedDescription; return false }
        guard canSave else { errorMessage = "Local data could not be read; no changes were saved."; return false }
        var updated = entries
        updated.insert(Entry.local(draft), at: 0)
        return persist(updated)
    }

    func toggle(_ entry: Entry) async {
        guard canSave else { errorMessage = "Local data could not be read; no changes were saved."; return }
        var updated = entries
        guard let index = updated.firstIndex(where: { $0.id == entry.id }) else { return }
        updated[index] = updated[index].withCompleted(!updated[index].completed)
        _ = persist(updated)
    }

    func delete(_ entry: Entry) async {
        guard canSave else { errorMessage = "Local data could not be read; no changes were saved."; return }
        _ = persist(entries.filter { $0.id != entry.id })
    }

    private func persist(_ updated: [Entry]) -> Bool {
        do {
            try repository.save(updated)
            entries = updated
            errorMessage = nil
            return true
        } catch {
            errorMessage = "Could not save to this iPhone: \(error.localizedDescription)"
            return false
        }
    }
}
