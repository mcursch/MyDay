import SwiftUI
import MyDayCore

@main
struct MyDayMobileApp: App {
    @StateObject private var store = MyDayStore()
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage(Theme.key) private var theme = Theme.standard
    @AppStorage(Scenery.hourKey) private var hour = Scenery.currentHour
    private let look = Look()

    init() { Serif.install() }

    var body: some Scene {
        WindowGroup {
            RootView(store: store)
                .tint(theme.tint)
                .preferredColorScheme(look.scene.isLight ? .light : .dark)
                .animation(.easeInOut(duration: 0.6), value: look.scene.background)
                .task {
                    while !Task.isCancelled {
                        if hour != Scenery.currentHour { hour = Scenery.currentHour }
                        try? await Task.sleep(for: .seconds(30))
                    }
                }
                .onChange(of: scenePhase) { _, phase in
                    if phase == .active { hour = Scenery.currentHour; Task { await store.refresh() } }
                }
        }
    }
}

private struct RootView: View {
    @ObservedObject var store: MyDayStore
    #if DEBUG
    @State private var tab = UserDefaults.standard.string(forKey: "tab") ?? "today"
    #else
    @State private var tab = "today"
    #endif

    var body: some View {
        Group {
            if store.isConnected {
                TabView(selection: $tab) {
                    NavigationStack { TodayView(store: store) }
                        .tabItem { Label("Today", systemImage: "sun.max") }.tag("today")
                    NavigationStack { EventsView(store: store) }
                        .tabItem { Label("Events", systemImage: "calendar") }.tag("events")
                    NavigationStack { EntryListView(store: store, kind: .workout) }
                        .tabItem { Label("Workouts", systemImage: "figure.run") }.tag("workouts")
                    NavigationStack { EntryListView(store: store, kind: .journal) }
                        .tabItem { Label("Journal", systemImage: "book.closed") }.tag("journal")
                    NavigationStack { FinanceView(store: store) }
                        .tabItem { Label("Finance", systemImage: "dollarsign.circle") }.tag("finance")
                }
                .task { await store.refresh() }
            } else {
                ConnectView(store: store)
            }
        }
        // Sent by the quarters of the Home Screen widget.
        .onOpenURL { if let host = $0.host(), ["today", "events", "finance"].contains(host) { tab = host } }
    }
}

private struct ConnectView: View {
    @ObservedObject var store: MyDayStore
    @State private var username = ""
    @State private var password = ""
    private let look = Look()

    var body: some View {
        NavigationStack {
            CozyForm {
                SceneView(colors: look.scene, bloom: 1).grayscale(look.theme == .mono ? 1 : 0).frame(height: 230).listRowInsets(EdgeInsets())
                Section {
                    Text("Your day, on every screen").font(Serif.font(26))
                    Text(store.needsAccount ? "Create your account to get started." : "Sign in with your MyDay account.")
                        .foregroundStyle(.secondary)
                }
                if store.needsAccount { CreateAccountFields(store: store) } else {
                    Section {
                        TextField("Username", text: $username)
                            .textContentType(.username)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                        SecureField("Password", text: $password)
                            .textContentType(.password)
                        Button("Sign in") {
                            Task { if await store.signIn(username: username, password: password) { password = "" } else { await store.checkForAccount() } }
                        }
                        .disabled(username.isEmpty || password.isEmpty || store.isRefreshing)
                    }
                    if let error = store.errorMessage { Section { Text(error).foregroundStyle(.red) } }
                }
                Section { Text("Your password is sent over HTTPS and not saved. This iPhone keeps only a session in its Keychain.")
                    .font(.footnote).foregroundStyle(.secondary) }
            }
            .navigationTitle("MyDay")
            .task { await store.checkForAccount() }
        }
    }
}

private struct TodayView: View {
    @ObservedObject var store: MyDayStore
    @State private var showingAdd = false
    @State private var showingSettings = false
    @State private var loggingWorkout = false
    @State private var creatingAccount = false
    private let look = Look()

    private var today: [Entry] {
        store.entries.filter { entry in
            if entry.kind == .journal {
                return entry.createdDate.map { Calendar.current.isDateInToday($0) } ?? false
            }
            return entry.date.map { Calendar.current.isDateInToday($0) } ?? false
        }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                Hero(store: store)

                if store.needsAccount {
                    Button { creatingAccount = true } label: {
                        HStack(spacing: 12) {
                            Image(systemName: "person.badge.key.fill").font(.title2)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Create your account").font(.headline)
                                Text("Protect MyDay with a username and password.").font(.subheadline).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Image(systemName: "chevron.right").foregroundStyle(.secondary)
                        }
                        .padding(16)
                        .background(.tint.opacity(0.12), in: RoundedRectangle(cornerRadius: 20))
                    }
                    .buttonStyle(.plain)
                    .sheet(isPresented: $creatingAccount) { CreateAccountSheet(store: store) }
                }
                if store.showingCachedData {
                    Label("Showing last synced entries", systemImage: "wifi.slash")
                        .font(.footnote).foregroundStyle(.orange)
                }
                if let error = store.errorMessage { Text(error).foregroundStyle(.red) }
                let imported = store.imports.filter { $0.day == Expense.day(from: .now) && $0.kind == "workout" }
                let events = store.events.filter(\.isToday)
                HabitsPanel(store: store)
                WaterPanel(store: store)
                if !imported.isEmpty {
                    Panel(title: "From your apps") {
                        ForEach(imported) { ImportedRow(item: $0) }
                    }
                }
                if today.isEmpty && imported.isEmpty && events.isEmpty {
                    Panel(title: "A fresh start", note: "Nothing else today. Tap + to add an event, workout or journal entry.") {}
                } else {
                    if !events.isEmpty {
                        Panel(title: "Events") {
                            ForEach(events) { EventRow(store: store, item: $0) }
                        }
                    }
                    ForEach([EntryKind.workout, .journal]) { kind in
                        let items = today.filter { $0.kind == kind }
                        if !items.isEmpty {
                            Panel(title: kind.title + "s") {
                                ForEach(items) { entry in EntryCard(store: store, entry: entry) }
                            }
                        }
                    }
                }
            }
            .padding()
        }
        .background(look.background.ignoresSafeArea())
        .navigationTitle("Today")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                Button { Task { await store.refresh() } } label: { Image(systemName: "arrow.clockwise") }
                    .accessibilityLabel("Refresh")
            }
            // iPhone shows at most five tabs before hiding the rest under More.
            ToolbarItem(placement: .topBarTrailing) {
                Button { showingSettings = true } label: { Image(systemName: "gearshape") }
                    .accessibilityLabel("Settings")
            }
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Button("Log workout", systemImage: "figure.run") { loggingWorkout = true }
                    Button("Event or journal", systemImage: "square.and.pencil") { showingAdd = true }
                } label: { Image(systemName: "plus") }
                    .accessibilityLabel("Add entry")
            }
        }
        .sheet(isPresented: $showingAdd) { AddEntrySheet(store: store, initialKind: .event) }
        .sheet(isPresented: $loggingWorkout) { WorkoutEditor(store: store, entry: nil) }
        .sheet(isPresented: $showingSettings) { NavigationStack { SettingsView(store: store) } }
        .refreshable { await store.refresh() }
    }
}

private struct EntryListView: View {
    @ObservedObject var store: MyDayStore
    let kind: EntryKind
    @State private var showingAdd = false
    @State private var choosingMax = false
    @State private var editingMax: LiftMax?

    /// Newest first.
    private var importedItems: [ImportedItem] { store.imports.filter { $0.kind == kind.rawValue }.reversed() }

    var body: some View {
        CozyList {
            if store.showingCachedData {
                Label("Showing last synced entries", systemImage: "wifi.slash")
                    .font(.footnote).foregroundStyle(.orange)
            }
            if let error = store.errorMessage { Text(error).foregroundStyle(.red) }
            let items = store.entries.filter { $0.kind == kind }
            let imported = importedItems
            if kind == .workout { MaxLiftsSection(store: store, choosing: $choosingMax, editing: $editingMax) }
            if kind == .workout, let report = store.strength {
                Section { NavigationLink { StrengthView(store: store) } label: { StrengthRow(report: report) } }
            }
            if kind == .workout, let health = store.imports.last(where: { $0.kind == "health" }) {
                Section("Health · \(health.day)") { HealthSummary(item: health) }
            }
            if !imported.isEmpty {
                Section("From your apps") { ForEach(imported) { ImportedRow(item: $0) } }
            }
            if items.isEmpty && !imported.isEmpty {
                EmptyView()
            } else if items.isEmpty {
                ContentUnavailableView("No \(kind.title.lowercased()) entries", systemImage: "tray",
                                       description: Text("Tap + to add your first one."))
            } else {
                Section(kind == .workout ? "Workout log" : "") {
                    ForEach(items) { entry in EntryCard(store: store, entry: entry) }
                        .onDelete { offsets in
                            for index in offsets { let entry = items[index]; Task { await store.delete(entry) } }
                        }
                }
            }
        }
        .navigationTitle(kind.title + "s")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                if kind == .workout {
                    Menu {
                        Button { showingAdd = true } label: { Label("Log a workout", systemImage: "figure.run") }
                        Button { choosingMax = true } label: { Label("Set a max lift", systemImage: "trophy") }
                    } label: { Image(systemName: "plus") }.accessibilityLabel("Add")
                } else {
                    Button { showingAdd = true } label: { Image(systemName: "plus") }
                        .accessibilityLabel("Add \(kind.title.lowercased())")
                }
            }
        }
        .sheet(item: $editingMax) { MaxSheet(store: store, item: $0) }
        .navigationDestination(isPresented: $choosingMax) { MaxesView(store: store) }
        .sheet(isPresented: $showingAdd) {
            if kind == .workout { WorkoutEditor(store: store, entry: nil) } else { AddEntrySheet(store: store, initialKind: kind) }
        }
        .refreshable { await store.refresh() }
    }
}

private struct EntryCard: View {
    @ObservedObject var store: MyDayStore
    let entry: Entry
    @State private var editing = false

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Button { Task { await store.toggle(entry) } } label: {
                Image(systemName: entry.completed ? "checkmark.circle.fill" : "circle")
                    .font(.title2)
                    .foregroundStyle(entry.completed ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))
            }
            .buttonStyle(.borderless)
            .accessibilityLabel(entry.completed ? "Mark incomplete" : "Mark complete")
            VStack(alignment: .leading, spacing: 4) {
                Text(entry.title).font(.headline)
                    .strikethrough(entry.completed)
                if let date = entry.date {
                    Text(date.formatted(date: .abbreviated, time: .shortened))
                        .font(.caption).foregroundStyle(.secondary)
                }
                if !entry.details.isEmpty {
                    Text(entry.details).font(.subheadline).foregroundStyle(.secondary)
                }
                ForEach(Array((entry.exercises ?? []).enumerated()), id: \.offset) { _, exercise in
                    (Text(exercise.name).foregroundStyle(.primary) + Text("  " + exercise.summary).foregroundStyle(.secondary))
                        .font(.subheadline)
                }
            }
            Spacer(minLength: 0)
            Button { editing = true } label: { Image(systemName: "pencil") }
                .buttonStyle(.borderless)
                .accessibilityLabel("Edit \(entry.title)")
        }
        .sheet(isPresented: $editing) {
            if entry.kind == .workout { WorkoutEditor(store: store, entry: entry) } else { AddEntrySheet(store: store, initialKind: entry.kind, entry: entry) }
        }
        .padding(.vertical, 5)
    }
}

struct AddEntrySheet: View {
    @ObservedObject var store: MyDayStore
    let initialKind: EntryKind
    var entry: Entry?
    /// The day chosen in the calendar, for a new event.
    var day: Date?
    @Environment(\.dismiss) private var dismiss
    @State private var kind: EntryKind = .event
    @State private var title = ""
    @State private var details = ""
    @State private var hasDate = false
    @State private var date = Date()
    @State private var saving = false

    var body: some View {
        NavigationStack {
            CozyForm {
                if entry == nil {
                    Picker("Type", selection: $kind) {
                        ForEach([EntryKind.event, .journal]) { kind in Text(kind.title).tag(kind) }
                    }
                }
                TextField("Title", text: $title)
                Section("Details") { TextEditor(text: $details).frame(minHeight: 100) }
                if kind != .journal {
                    Toggle("Set date and time", isOn: $hasDate)
                    if hasDate { DatePicker("When", selection: $date) }
                }
                if let error = store.errorMessage { Text(error).foregroundStyle(.red) }
            }
            .navigationTitle(entry == nil ? "New entry" : "Edit \(kind.title.lowercased())")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        saving = true
                        Task {
                            let draft = EntryDraft(kind: kind, title: title, details: details,
                                                   date: kind == .journal ? entry?.date : hasDate ? date : nil)
                            if await store.add(draft, replacing: entry?.id) { dismiss() }
                            saving = false
                        }
                    }
                    .disabled(title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || saving)
                }
            }
            .onAppear {
                kind = initialKind
                title = entry?.title ?? ""
                details = entry?.details ?? ""
                let time = Calendar.current.dateComponents([.hour, .minute], from: .now)
                date = entry?.date ?? day.flatMap { Calendar.current.date(bySettingHour: time.hour ?? 9, minute: time.minute ?? 0, second: 0, of: $0) } ?? .now
                hasDate = entry == nil || entry?.date != nil // Only dated events can be in the calendar.
            }
        }
    }
}

private struct SettingsView: View {
    @ObservedObject var store: MyDayStore
    @Environment(\.dismiss) private var dismiss
    @AppStorage(Theme.key) private var theme = Theme.standard
    private let look = Look()

    var body: some View {
        CozyForm {
            Section("Color scheme") {
                ForEach(Theme.allCases) { option in
                    Button { theme = option } label: {
                        HStack {
                            Circle().fill(option.tint).frame(width: 18, height: 18)
                            Text(option.title).foregroundStyle(.primary)
                            Spacer()
                            if theme == option { Image(systemName: "checkmark") }
                        }
                    }
                    .accessibilityAddTraits(theme == option ? .isSelected : [])
                }
            }
            .onChange(of: theme) { store.publishWidget() }
            Section("Scenery") {
                Picker("Time of day", selection: look.$scenery) { ForEach(Scenery.allCases) { Label($0.title, systemImage: $0.symbol).tag($0) } }
            }
            Section("Sync") {
                Label("Connected to MyDay", systemImage: "checkmark.icloud")
                Text("New entries and changes save to the VPS first. The phone keeps a read-only cache for offline viewing; unsent changes are not queued.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
            ImportSettings(store: store)
            ServerConnections(store: store)
            Section("Account") {
                Button("Sign out", role: .destructive) { Task { await store.signOut() } }
            }
        }
        .navigationTitle("Settings")
        .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
    }
}
