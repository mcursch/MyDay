import SwiftUI
import MyDayCore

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
        return [("Sleep", data["sleep"].map { "\(Int($0) / 60)h \(Int($0) % 60)m" }),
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
            Text("MyDay copies workouts, sleep and daily health totals (30 days) and calendar events (past 7 days, next 30) to your MyDay server when the app opens or refreshes. They are not shared with Claude. Turning a source off deletes its copies from the server.")
        }
    }
}
