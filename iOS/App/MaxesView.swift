import MyDayCore
import SwiftUI

struct MaxesView: View {
    @ObservedObject var store: MyDayStore
    @State private var search = ""
    @State private var editing: LiftMax?

    var body: some View {
        let maxes = (store.strength?.maxes ?? []).filter { search.isEmpty || $0.title.localizedCaseInsensitiveContains(search) }
        let groups = maxes.reduce(into: [String]()) { if !$0.contains($1.group) { $0.append($1.group) } }
        List {
            ForEach(groups, id: \.self) { group in
                Section(group) {
                    ForEach(maxes.filter { $0.group == group }) { item in
                        Button { editing = item } label: { row(item) }.buttonStyle(.plain)
                    }
                }
            }
        }
        .searchable(text: $search, placement: .navigationBarDrawer(displayMode: .always), prompt: "Search exercises")
        .navigationTitle("Your maxes")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(item: $editing) { MaxSheet(store: store, item: $0) }
    }

    private func row(_ item: LiftMax) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(item.title)
                if let source = item.source {
                    Text((source == "set" ? "Set by you" : "From a workout") + (item.at.flatMap(Entry.date).map { " · " + $0.formatted(date: .abbreviated, time: .omitted) } ?? ""))
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            Spacer()
            if let summary = item.summary { Text(summary.replacingOccurrences(of: " × ", with: "\u{00a0}×\u{00a0}")).foregroundStyle(.secondary).multilineTextAlignment(.trailing) } else { Text("Set").foregroundStyle(.tint) }
        }
        .contentShape(Rectangle())
    }
}

private struct MaxSheet: View {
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
        if item.bodyweight {
            guard let count = Int(reps), (1...1000).contains(count), weight.isEmpty || value != nil else { return nil }
            return (value.flatMap { $0 > 0 ? $0 : nil }, count)
        }
        guard let value, value > 0, value <= 5000 else { return nil }
        return (value, 1)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    if item.bodyweight { LabeledContent("Most reps in a row") { TextField("Reps", text: $reps).keyboardType(.numberPad).multilineTextAlignment(.trailing) } }
                    LabeledContent(item.bodyweight ? "Added weight" : "One-rep max") {
                        TextField(item.bodyweight ? "Optional" : "Weight", text: $weight).keyboardType(.decimalPad).multilineTextAlignment(.trailing)
                    }
                    Picker("Unit", selection: $unit) { Text("lb").tag("lb"); Text("kg").tag("kg") }.pickerStyle(.segmented)
                } footer: { Text(item.title.lowercased().contains("dumbbell") ? "Enter the weight of one dumbbell." : "") }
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
                weight = (item.bodyweight ? item.weight : item.oneRepMax).map(Exercise.number) ?? ""
                reps = item.bodyweight ? item.reps.map(String.init) ?? "" : ""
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
