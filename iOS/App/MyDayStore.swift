import Foundation
import Combine
import EventKit
import WidgetKit
import MyDayCore

/// The VPS is authoritative. A separate on-device JSON file caches server records for offline reading.
@MainActor
final class MyDayStore: ObservableObject {
    @Published private(set) var entries: [Entry] = []
    @Published private(set) var expenses: [Expense] = []
    @Published private(set) var isConnected: Bool
    /// The server has no account yet, so this iPhone either has no session or still uses the original token.
    @Published private(set) var needsAccount = false
    @Published private(set) var isRefreshing = false
    @Published private(set) var showingCachedData = false
    @Published var errorMessage: String?
    @Published private(set) var imports: [ImportedItem] = []
    @Published private(set) var enabledImports: Set<ImportSource> = Set(
        (UserDefaults.standard.stringArray(forKey: "enabledImports") ?? []).compactMap(ImportSource.init))
    @Published private(set) var changingImports = false
    @Published private(set) var importMessage: String?
    @Published private(set) var calendarSyncedAt: Date?
    @Published private(set) var finance: FinanceSummary?
    @Published private(set) var strength: StrengthReport?
    @Published private(set) var habits: HabitReport?
    @Published private(set) var habitMessage: String?
    /// The habit being timed, kept across launches.
    @Published private(set) var timer: (id: String, start: Date)?
    @Published private(set) var username: String? = UserDefaults.standard.string(forKey: "username")
    @Published private(set) var connections: [Connection] = []
    @Published private(set) var connectionMessage: String?

    private let server = URL(string: "https://myday.srv1891388.hstgr.cloud")!
    private let cache: LocalEntryRepository
    private let expenseCache: LocalRepository<Expense>
    private var token: String?
    private let transport: any HTTPTransport
    /// Habit changes run one at a time. A reply older than the latest tap is ignored, so quick taps never jump back.
    private var habitWork: Task<Bool, Never>?
    private var habitVersion = 0
    private var refreshAgain = false
    /// Without calendar events the widget would look emptier than it is, so it waits for them.
    private var importsLoaded = false
    private var widgetSnapshot: WidgetSnapshot?
    private var calendarChange: Task<Void, Never>?
    private var calendarObserver: AnyCancellable?

    init() {
        let folder = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        // Keep the previous local-only prototype's entries.json untouched.
        cache = LocalEntryRepository(fileURL: folder.appendingPathComponent("MyDay/server-cache.json"))
        expenseCache = LocalRepository(fileURL: folder.appendingPathComponent("MyDay/expense-cache.json"))
        #if DEBUG
        transport = DemoServer.isOn ? DemoServer() : LiveHTTPTransport()
        token = DemoServer.isOn ? "demo" : TokenVault.read()
        #else
        transport = LiveHTTPTransport()
        token = TokenVault.read()
        #endif
        if let saved = UserDefaults.standard.dictionary(forKey: "habitTimer"), let id = saved["id"] as? String, let start = saved["start"] as? Date { timer = (id, start) }
        isConnected = token != nil
        do {
            entries = try cache.load()
            expenses = try expenseCache.load()
            showingCachedData = !entries.isEmpty || !expenses.isEmpty
        } catch {
            errorMessage = "Could not open the local cache: \(error.localizedDescription)"
        }
        calendarObserver = NotificationCenter.default.publisher(for: .EKEventStoreChanged).receive(on: DispatchQueue.main)
            .sink { [weak self] _ in MainActor.assumeIsolated { self?.calendarChanged() } }
    }

    private func client() throws -> MyDayClient {
        try MyDayClient(baseURL: server, token: token ?? "", transport: transport)
    }

    func checkForAccount() async {
        if let needed = try? await MyDayClient.needsAccount(baseURL: server, transport: transport) { needsAccount = needed }
    }

    /// Returns a problem to show, or nil once the account exists and this iPhone is signed in.
    /// Without a code, the original token that this iPhone already holds proves ownership.
    func createAccount(username: String, password: String, setupCode: String?) async -> String? {
        do {
            let session = try await MyDayClient.createAccount(baseURL: server, username: username, password: password, setupCode: setupCode ?? token ?? "")
            needsAccount = false
            token = session
            do { try TokenVault.save(session) } catch { return "Your account was created, but this iPhone could not save the session. Sign in with your new username and password." }
            isConnected = true
            errorMessage = nil
            syncSoon()
            return nil
        } catch {
            await checkForAccount()
            return error.localizedDescription
        }
    }

    func signIn(username: String, password: String) async -> Bool {
        isRefreshing = true
        defer { isRefreshing = false }
        do {
            let candidate = try await MyDayClient.signIn(baseURL: server, username: username, password: password)
            let api = try MyDayClient(baseURL: server, token: candidate)
            try await api.requireWriteAccess()
            let remote = try await api.listEntries()
            try TokenVault.save(candidate)
            token = candidate
            isConnected = true
            receive(remote)
            await refreshHabits()
            await refreshExpenses()
            await refreshStrength()
            await syncImports(remote)
            return true
        } catch {
            errorMessage = error.localizedDescription
            return false
        }
    }

    /// Calendar changes often arrive in bursts, including the ones MyDay just made.
    private func calendarChanged() {
        guard enabledImports.contains(.appleCalendar), isConnected else { return }
        calendarChange?.cancel()
        calendarChange = Task {
            try? await Task.sleep(for: .seconds(2))
            if !Task.isCancelled { syncSoon() }
        }
    }

    /// Runs a refresh now, or right after the one in progress.
    private func syncSoon() {
        refreshAgain = isRefreshing
        if !isRefreshing { Task { await refresh() } }
    }

    private func eventsChanged(_ kind: EntryKind) {
        if kind == .event, enabledImports.contains(.appleCalendar) { syncSoon() }
    }

    func refresh() async {
        guard isConnected, !isRefreshing else { return }
        isRefreshing = true
        defer { isRefreshing = false }
        repeat {
            refreshAgain = false
            await refreshOnce()
        } while refreshAgain && isConnected
    }

    private func refreshOnce() async {
        let used = token
        do {
            let remote = try await client().listEntries()
            receive(remote)
            await refreshHabits()
            await checkForAccount()
            await refreshExpenses()
            await refreshStrength()
            await syncImports(remote)
        } catch MyDayError.unauthorized {
            // A reply to the original token, from just before the account was created.
            guard token == used else { return refreshAgain = true }
            // The server ended this session (new password, sign-out, or the move to accounts).
            clearSession()
            errorMessage = MyDayError.unauthorized.localizedDescription
        } catch {
            showingCachedData = true
            errorMessage = "Could not reach MyDay. Showing last synced entries; changes require a connection. \(error.localizedDescription)"
        }
    }

    /// A failed POST leaves the draft open for retry; it is never claimed as saved locally.
    func add(_ draft: EntryDraft, replacing id: String? = nil) async -> Bool {
        do {
            let created = try await client().create(draft, replacing: id)
            entries.removeAll { $0.id == created.id }
            // Same newest-first order as the server, so "last time" finds the right workout.
            let when = created.date ?? created.createdDate ?? .now
            let position = entries.firstIndex { ($0.date ?? $0.createdDate ?? .distantPast) <= when }
            entries.insert(created, at: position ?? entries.endIndex)
            showingCachedData = false
            errorMessage = nil
            cacheSnapshot()
            if created.kind == .workout { Task { await refreshStrength() } }
            eventsChanged(created.kind)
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
            if entry.kind == .workout { await refreshStrength() }
            eventsChanged(entry.kind)
        } catch {
            errorMessage = "Not deleted from MyDay: \(error.localizedDescription)"
        }
    }

    private func refreshHabits() async {
        _ = await habitWork?.value
        await loadHabits()
        if let name = try? await client().username() {
            username = name
            UserDefaults.standard.set(name, forKey: "username")
        }
    }

    private func loadHabits() async {
        habitVersion += 1
        let asked = habitVersion
        do {
            let latest = try await client().habits()
            if asked == habitVersion { habits = latest; habitMessage = nil }
        } catch {
            if asked == habitVersion { habitMessage = "Could not load habits. Pull down to try again." }
        }
    }

    /// Returns whether it worked. Afterwards the habits are read back from the server either way.
    private func changeHabits(_ change: @escaping @Sendable (MyDayClient) async throws -> Void) async -> Bool {
        habitVersion += 1
        guard let api = try? client() else { return false }
        let previous = habitWork
        let work = Task {
            _ = await previous?.value
            do { try await change(api); return true } catch { return false }
        }
        habitWork = work
        let worked = await work.value
        if habitWork == work { await loadHabits() }
        if !worked { habitMessage = "Not saved to MyDay. Check your connection and try again." }
        return worked
    }

    @discardableResult func setHabit(_ habit: Habit, to amount: Double, on day: Date = .now) async -> Bool {
        let amount = min(10_000, max(0, (amount * 100).rounded() / 100))
        if let index = habits?.habits.firstIndex(where: { $0.id == habit.id }) { habits?.habits[index] = habit.setting(amount, on: day) }
        return await changeHabits { try await $0.logHabit(habit.id, amount: amount, on: day) }
    }

    @discardableResult func addHabits(_ list: [HabitFields]) async -> Bool {
        await changeHabits { for fields in list { try await $0.saveHabit(fields) } }
    }

    func saveHabit(_ habit: Habit, _ fields: HabitFields, amount: Double) async -> Bool {
        let today = Date.now, untouched = amount == 0 && habit.amount(on: today) == 0
        return await changeHabits {
            try await $0.saveHabit(fields, id: habit.id)
            // Logging again also judges today by the new goal.
            if !untouched { try await $0.logHabit(habit.id, amount: amount, on: today) }
        }
    }

    func deleteHabit(_ habit: Habit) async -> Bool {
        if timer?.id == habit.id { setTimer(nil) }
        return await changeHabits { try await $0.deleteHabit(habit.id) }
    }

    /// Starts timing a habit. Stopping, or starting another, adds the whole minutes to the day the timer started.
    func toggleTimer(_ habit: Habit) {
        let running = timer
        setTimer(running?.id == habit.id ? nil : (habit.id, .now))
        guard let running, let timed = habits?.habits.first(where: { $0.id == running.id }) else { return }
        let minutes = (Date.now.timeIntervalSince(running.start) / 60).rounded()
        if minutes > 0 { Task { await setHabit(timed, to: timed.amount(on: running.start) + minutes, on: running.start) } }
    }

    private func setTimer(_ next: (id: String, start: Date)?) {
        timer = next
        UserDefaults.standard.set(next.map { ["id": $0.id, "start": $0.start] as [String: Any] }, forKey: "habitTimer")
    }

    /// Ranks are extra: when they cannot load, the last ones stay and nothing else is affected.
    func refreshStrength() async {
        if let latest = try? await client().strength() { strength = latest }
    }

    /// Returns an error message, or nil when saved. A nil `reps` goes back to the best logged lift.
    func setMax(_ lift: String, weight: Double?, reps: Int?, unit: String) async -> String? {
        do {
            strength = try await client().setMax(lift, weight: weight, reps: reps, unit: unit)
            return nil
        } catch {
            return "Not saved. Check the numbers and your connection. \(error.localizedDescription)"
        }
    }

    /// Returns an error message, or nil when saved.
    func saveStrengthProfile(_ profile: StrengthProfile) async -> String? {
        do {
            strength = try await client().saveStrengthProfile(profile)
            return nil
        } catch {
            return "Not saved. Check your bodyweight and connection. \(error.localizedDescription)"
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

    /// Uploads enabled sources, then reads everything back. A failed read never uploads,
    /// so a locked phone or revoked permission cannot erase the server's copy by accident.
    /// The calendar is only synced with entries that were just loaded; an old list would look like deletions.
    private func syncImports(_ remote: [Entry]? = nil) async {
        importMessage = nil
        if let remote, enabledImports.contains(.appleCalendar) {
            do {
                if try await CalendarSync.shared.sync(remote, server: server, client: client()) { receive(try await client().listEntries()) }
            } catch { importMessage = "Apple Calendar: \(error.localizedDescription)" }
        }
        for source in ImportSource.allCases where enabledImports.contains(source) {
            do {
                try await upload(source)
                if source == .appleCalendar, importMessage == nil { calendarSyncedAt = .now }
            } catch { importMessage = "\(source.title): \(error.localizedDescription)" }
        }
        do {
            let window = ImportWindow(daysBack: 30, daysAhead: 365)
            imports = try await client().listImports(from: window.first, to: window.last)
            importsLoaded = true
            publishWidget()
            finance = try await client().finance(from: window.first, to: window.last)
        } catch {
            importMessage = "Could not load connected apps: \(error.localizedDescription)"
        }
    }

    private func upload(_ source: ImportSource) async throws {
        let window: ImportWindow
        let items: [ImportedItem]
        switch source {
        case .appleHealth:
            window = ImportWindow(daysBack: 30, daysAhead: 0)
            items = try await HealthImporter.items(in: window)
        case .appleCalendar:
            window = ImportWindow(daysBack: 7, daysAhead: 365)
            items = try CalendarImporter.items(in: window, server: server)
        }
        try await client().replaceImports(source, from: window.first, to: window.last, items: items)
    }

    func loadConnections() async {
        do { connections = try await client().connections() } catch { connectionMessage = error.localizedDescription }
    }

    func startConnection(_ item: Connection) async -> URL? {
        connectionMessage = nil
        do { return try await client().startConnection(item.provider) } catch {
            connectionMessage = error.localizedDescription
            return nil
        }
    }

    func syncConnection(_ item: Connection) async {
        changingImports = true
        defer { changingImports = false }
        connectionMessage = nil
        do { try await client().syncConnection(item.provider) } catch { connectionMessage = error.localizedDescription }
        await loadConnections()
        await syncImports()
    }

    func setImport(_ source: ImportSource, enabled: Bool) async {
        changingImports = true
        defer { changingImports = false }
        do {
            if enabled {
                switch source {
                case .appleHealth: try await HealthImporter.requestAccess()
                case .appleCalendar: try await CalendarImporter.requestAccess()
                }
                enabledImports.insert(source)
            } else {
                try await client().deleteImports(source)
                enabledImports.remove(source)
                if source == .appleCalendar {
                    CalendarSync.shared.forgetAll()
                    calendarSyncedAt = nil
                }
            }
            UserDefaults.standard.set(enabledImports.map(\.rawValue), forKey: "enabledImports")
            let remote = enabled && source == .appleCalendar ? try await client().listEntries() : nil
            await syncImports(remote)
        } catch {
            importMessage = error.localizedDescription
        }
    }

    func signOut() async {
        try? await client().signOut() // Best effort: signing out must also work offline.
        clearSession()
    }

    private func clearSession() {
        TokenVault.clear()
        WidgetShelf.clear()
        WidgetCenter.shared.reloadAllTimelines()
        widgetSnapshot = nil
        importsLoaded = false
        token = nil
        isConnected = false
        CalendarSync.shared.forgetAll()
        entries = []
        expenses = []
        imports = []
        calendarSyncedAt = nil
        finance = nil
        strength = nil
        habits = nil
        habitMessage = nil
        setTimer(nil)
        username = nil
        UserDefaults.standard.removeObject(forKey: "username")
        connections = []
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

    /// Hands the Home Screen widget its data. It is reloaded only when something it shows has changed.
    func publishWidget() {
        guard isConnected, importsLoaded, let bundleId = Bundle.main.bundleIdentifier else { return }
        let days = { (kind: EntryKind) in self.entries.filter { $0.kind == kind }.compactMap { $0.date ?? $0.createdDate } }
        let latest = WidgetSnapshot(theme: UserDefaults.standard.string(forKey: Theme.key) ?? Theme.standard.rawValue, expenses: expenses,
                                    events: events.compactMap(\.forWidget), workouts: days(.workout), notes: days(.journal))
        guard latest != widgetSnapshot, WidgetShelf.save(latest, bundleId: bundleId) else { return }
        widgetSnapshot = latest
        WidgetCenter.shared.reloadAllTimelines()
    }

    private func cacheSnapshot() {
        publishWidget()
        do {
            try cache.save(entries)
            try expenseCache.save(expenses)
        } catch {
            errorMessage = "MyDay is updated, but this iPhone could not cache the result: \(error.localizedDescription)"
        }
    }
}
