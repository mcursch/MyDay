import EventKit
import SwiftUI
import MyDayCore

/// An imported calendar event that opens in Apple's editor when this iPhone can change it.
struct CalendarRow: View {
    @ObservedObject var store: MyDayStore
    let item: ImportedItem
    @State private var editing: EKEvent?

    var body: some View {
        Button { editing = CalendarSync.shared.editableEvent(for: item) } label: { ImportedRow(item: item).contentShape(Rectangle()) }
            .buttonStyle(.plain)
            .sheet(item: $editing) { event in
                CalendarEventEditor(event: event) { editing = nil; Task { await store.refresh() } }.ignoresSafeArea()
            }
    }
}

extension EKEvent: @retroactive Identifiable {
    public var id: String { calendarItemIdentifier }
}

/// Shown on Events, so a calendar that is off or failing is never a mystery.
struct CalendarStatus: View {
    @ObservedObject var store: MyDayStore

    var body: some View {
        if !store.enabledImports.contains(.appleCalendar) {
            Section {
                Button { Task { await store.setImport(.appleCalendar, enabled: true) } } label: { Label("Connect your calendar", systemImage: "calendar.badge.plus") }
                    .disabled(store.changingImports)
                if let message = store.importMessage { Text(message).font(.footnote).foregroundStyle(.red) }
            } footer: { Text("Shows your calendar events here, and adds your MyDay events to your calendar.") }
        } else if let message = store.importMessage {
            Section { Text(message).font(.footnote).foregroundStyle(.red) }
        }
    }
}

struct ImportedRow: View {
    let item: ImportedItem

    private var when: String {
        guard let start = item.startDate else { return item.day }
        return item.allDay ? start.formatted(date: .abbreviated, time: .omitted) + " · All day"
                           : start.formatted(date: .abbreviated, time: .shortened)
    }

    private var facts: String {
        [item.data["minutes"].map { "\(Int($0.rounded())) min" }, item.data["kcal"].map { "\(Int($0.rounded())) kcal" }, item.detail]
            .compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(item.title).font(.headline)
            Text(when).font(.caption).foregroundStyle(.secondary)
            if !facts.isEmpty { Text(facts).font(.subheadline).foregroundStyle(.secondary) }
        }
        .padding(.vertical, 4)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct HealthSummary: View {
    let item: ImportedItem

    private var metrics: [(String, String)] {
        let data = item.data
        return [("Readiness", data["readiness"].map { "\(Int($0))" }),
                ("Sleep score", data["sleep_score"].map { "\(Int($0))" }),
                ("Sleep", data["sleep"].map { "\(Int($0) / 60)h \(Int($0) % 60)m" }),
                ("Steps", data["steps"].map { Int($0).formatted() }),
                ("Active energy", data["kcal"].map { "\(Int($0)) kcal" }),
                ("Resting heart rate", data["rhr"].map { "\(Int($0.rounded())) bpm" }),
                ("HRV", data["hrv"].map { "\(Int($0.rounded())) ms" })]
            .compactMap { name, value in value.map { (name, $0) } }
    }

    var body: some View {
        ForEach(metrics, id: \.0) { LabeledContent($0.0, value: $0.1) }
    }
}

struct ImportSettings: View {
    @ObservedObject var store: MyDayStore

    var body: some View {
        Section {
            ForEach(ImportSource.allCases) { source in
                Toggle(source.title, isOn: Binding(
                    get: { store.enabledImports.contains(source) },
                    set: { on in Task { await store.setImport(source, enabled: on) } }))
                .disabled(store.changingImports)
            }
            if let message = store.importMessage { Text(message).font(.footnote).foregroundStyle(.red) }
        } header: { Text("Connected apps") } footer: {
            Text("MyDay copies workouts, sleep and daily health totals (30 days) and calendar events (past 7 days, next 30) to your MyDay server when the app opens or refreshes. They are not shared with Claude. MyDay events with a date are added to a MyDay calendar, and changing or deleting one in either place changes both. Turning a source off deletes its copies from the server; events already in your calendar stay.")
        }
    }
}

struct ServerConnections: View {
    @ObservedObject var store: MyDayStore
    @Environment(\.openURL) private var openURL

    private func status(_ item: Connection) -> String {
        if !item.configured { return "Needs developer keys on the server" }
        if !item.connected { return "Not connected" }
        if let error = item.error { return error }
        guard let text = item.lastSync, let date = Entry.date(from: text) else { return "Finish signing in, then sync" }
        return "Synced " + date.formatted(date: .abbreviated, time: .shortened)
    }

    var body: some View {
        Section {
            ForEach(store.connections) { item in
                HStack {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(item.title)
                        Text(status(item)).font(.footnote).foregroundStyle(.secondary)
                    }
                    Spacer()
                    if item.configured {
                        Button(item.connected ? "Sync" : "Connect") {
                            Task {
                                if item.connected { await store.syncConnection(item) }
                                else if let url = await store.startConnection(item) { openURL(url) }
                            }
                        }
                        .buttonStyle(.bordered).disabled(store.changingImports)
                    }
                }
            }
            if let message = store.connectionMessage { Text(message).font(.footnote).foregroundStyle(.red) }
        } header: { Text("Online accounts") } footer: {
            Text("You sign in on each provider's own page. Your server then syncs hourly. Add or remove accounts on the MyDay website.")
        }
        .task { await store.loadConnections() }
    }
}

struct AccountSections: View {
    let finance: FinanceSummary

    private func money(_ amount: Double?, _ code: String) -> String {
        amount.map { $0.formatted(.currency(code: code.isEmpty ? "USD" : code)) } ?? "—"
    }

    private func row(_ title: String, _ detail: String, _ value: String) -> some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                if !detail.isEmpty { Text(detail).font(.caption).foregroundStyle(.secondary) }
            }
            Spacer()
            Text(value).monospacedDigit()
        }
    }

    var body: some View {
        if !finance.accounts.isEmpty {
            Section("Accounts") { ForEach(finance.accounts) { row($0.title, "", money($0.data["value"], $0.detail)) } }
        }
        if !finance.holdings.isEmpty {
            Section("Holdings") {
                ForEach(finance.holdings) { item in
                    row(item.title, item.detail, (item.data["units"] ?? 0).formatted(.number.precision(.fractionLength(0...6)))
                        + (item.data["price"].map { " @ " + $0.formatted(.number.precision(.fractionLength(2...4))) } ?? ""))
                }
            }
        }
        if !finance.transactions.isEmpty {
            Section("Bank activity · 30 days") {
                ForEach(finance.transactions) { row($0.title, $0.day + " · " + $0.detail, money($0.data["amount"].map { -$0 }, "USD")) }
            }
        }
    }
}
