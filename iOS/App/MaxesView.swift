import MyDayCore
import SwiftUI

/// At the top of Workouts: what you can lift, whether or not it was ever logged.
struct MaxLiftsSection: View {
    @ObservedObject var store: MyDayStore
    @Binding var choosing: Bool
    @Binding var editing: LiftMax?

    var body: some View {
        Section {
            if let maxes = store.strength?.maxes {
                let known = maxes.filter { $0.source == "set" } + maxes.filter { $0.source == "log" }
                ForEach(known.prefix(6)) { item in
                    Button { editing = item } label: { MaxRow(item: item) }.buttonStyle(.plain)
                }
                Button { choosing = true } label: { Label("Set a max lift", systemImage: "plus.circle.fill") }
                if known.count > 6 { Button("See all \(known.count)") { choosing = true } }
            } else {
                Text(store.isRefreshing ? "Loading…" : "Could not load your max lifts. Pull down to try again.").foregroundStyle(.secondary)
            }
        } header: { Text("Max lifts") } footer: {
            Text("Enter what you know you can lift, such as 225 for 2. You don’t need to log it as a workout.")
        }
    }
}

/// Every exercise that can have a max.
struct MaxesView: View {
    @ObservedObject var store: MyDayStore
    @State private var search = ""
    @State private var editing: LiftMax?

    var body: some View {
        let maxes = (store.strength?.maxes ?? []).filter { search.isEmpty || $0.title.localizedCaseInsensitiveContains(search) }
        let groups = maxes.reduce(into: [String]()) { if !$0.contains($1.group) { $0.append($1.group) } }
        CozyList {
            ForEach(groups, id: \.self) { group in
                Section(group) {
                    ForEach(maxes.filter { $0.group == group }) { item in
                        Button { editing = item } label: { MaxRow(item: item) }.buttonStyle(.plain)
                    }
                }
            }
        }
        .searchable(text: $search, placement: .navigationBarDrawer(displayMode: .always), prompt: "Search exercises")
        .navigationTitle("Max lifts")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(item: $editing) { MaxSheet(store: store, item: $0) }
    }
}

private struct MaxRow: View {
    let item: LiftMax

    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(item.title)
                if let source = item.source {
                    Text((source == "set" ? "Set by you" : "From a workout") + (item.at.flatMap(Entry.date).map { " · " + $0.formatted(date: .abbreviated, time: .omitted) } ?? ""))
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            Spacer()
            if let summary = item.summary {
                VStack(alignment: .trailing, spacing: 2) {
                    Text(summary).fontWeight(.semibold).monospacedDigit()
                    if let estimate = item.estimate { Text(estimate).font(.caption).foregroundStyle(.secondary) }
                }
            } else { Text("Set").foregroundStyle(.tint) }
        }
        .contentShape(Rectangle())
    }
}

struct MaxSheet: View {
    @ObservedObject var store: MyDayStore
    let item: LiftMax
    @Environment(\.dismiss) private var dismiss
    @AppStorage("weightUnit") private var weightUnit = "lb"
    @State private var weight = ""
    @State private var reps = ""
    @State private var unit = "lb"
    @State private var failure: String?
    @State private var saving = false

    private var entered: (weight: Double?, reps: Int)? {
        let value = Exercise.value(from: weight)
        guard let count = Int(reps), (1...1000).contains(count) else { return nil }
        if item.bodyweight {
            guard weight.isEmpty || value != nil else { return nil }
            return (value.flatMap { $0 > 0 ? $0 : nil }, count)
        }
        guard let value, value > 0, value <= 5000 else { return nil }
        return (value, count)
    }

    var body: some View {
        NavigationStack {
            CozyForm {
                Section {
                    LabeledContent(item.bodyweight ? "Added weight" : "Weight") {
                        TextField(item.bodyweight ? "Optional" : "Such as 225", text: $weight).keyboardType(.decimalPad).multilineTextAlignment(.trailing)
                    }
                    LabeledContent("Reps") { TextField("Such as 2", text: $reps).keyboardType(.numberPad).multilineTextAlignment(.trailing) }
                    Picker("Unit", selection: $unit) { Text("lb").tag("lb"); Text("kg").tag("kg") }.pickerStyle(.segmented)
                } footer: {
                    Text("The most you can do in one set."
                         + (item.title.lowercased().contains("dumbbell") ? " Enter the weight of one dumbbell." : "")
                         + " A later workout that beats it becomes your new max.")
                }
                if item.source == "set" { Button("Use my logged lifts instead") { save(nil) } }
                if let failure { Text(failure).foregroundStyle(.red) }
            }
            .navigationTitle(item.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Save") { save(entered) }.disabled(entered == nil || saving) }
            }
            .onAppear {
                unit = item.unit ?? weightUnit
                weight = item.weight.map(Exercise.number) ?? ""
                reps = item.reps.map(String.init) ?? (item.bodyweight ? "" : "1")
            }
        }
        .presentationDetents([.medium])
    }

    private func save(_ value: (weight: Double?, reps: Int)?) {
        saving = true
        Task {
            failure = await store.setMax(item.id, weight: value?.weight, reps: value?.reps, unit: unit)
            saving = false
            if failure == nil { dismiss() }
        }
    }
}
