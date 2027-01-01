import SwiftUI
import MyDayCore

/// The compact row at the top of Workouts.
struct StrengthRow: View {
    let report: StrengthReport

    var body: some View {
        HStack(spacing: 14) {
            HStack(spacing: 2) {
                MuscleFigure(muscles: report.muscles, showsBack: false)
                MuscleFigure(muscles: report.muscles, showsBack: true)
            }
            .frame(height: 110)
            VStack(alignment: .leading, spacing: 3) {
                Text("Muscle ranks").font(.headline)
                Text(report.profile == nil ? "Add your bodyweight to get ranked" : report.overall.map { "Overall: \($0)" } ?? "Log a lift to get ranked")
                    .font(.subheadline).foregroundStyle(.secondary)
            }
        }
    }
}

struct StrengthView: View {
    @ObservedObject var store: MyDayStore
    @Environment(\.colorScheme) private var scheme
    @AppStorage(Theme.key) private var theme = Theme.green
    @State private var selected: String?
    @State private var editing = false

    var body: some View {
        List {
            if let report = store.strength {
                if report.profile == nil {
                    Section { Button("Add your bodyweight") { editing = true } } footer: { Text("Needed to rank your lifts.") }
                }
                Section {
                    HStack(spacing: 12) {
                        MuscleFigure(muscles: report.muscles, showsBack: false, selected: selected, onSelect: pick)
                        MuscleFigure(muscles: report.muscles, showsBack: true, selected: selected, onSelect: pick)
                    }
                    .frame(maxWidth: .infinity).frame(height: 330)
                    let keys: [(title: String, level: Int?)] = [("Not ranked", nil)] + report.ranks.enumerated().map { ($1, $0) }
                    VStack(spacing: 6) {
                        ForEach(0..<(keys.count + 2) / 3, id: \.self) { row in
                            HStack {
                                ForEach(0..<3, id: \.self) { column in
                                    let index = row * 3 + column
                                    Group { if index < keys.count { key(keys[index].title, keys[index].level) } else { Color.clear.frame(height: 1) } }
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                }
                            }
                        }
                    }
                }
                Section {
                    NavigationLink { MaxesView(store: store) } label: {
                        LabeledContent("Your maxes", value: "\(report.maxes.filter { $0.source != nil }.count)")
                    }
                } footer: { Text("Set what you can lift now. A later workout that beats it becomes your new max.") }
                if let id = selected, let muscle = report.muscles.first(where: { $0.id == id }) {
                    Section { row(muscle); detail(muscle) }
                }
                Section {
                    ForEach(report.muscles) { muscle in
                        Button { pick(muscle.id) } label: { row(muscle) }.buttonStyle(.plain)
                    }
                } header: { Text(report.overall.map { "Overall: \($0)" } ?? "Muscles") } footer: {
                    Text("Based on your maxes for your bodyweight, using approximate standards. Enter dumbbell weights per dumbbell."
                         + (report.uncounted.isEmpty ? "" : " Not counted: \(report.uncounted.joined(separator: ", "))."))
                }
            } else if store.isRefreshing {
                ProgressView().frame(maxWidth: .infinity)
            } else {
                ContentUnavailableView("Ranks unavailable", systemImage: "wifi.slash", description: Text("Pull down to try again."))
            }
        }
        .navigationTitle("Muscle ranks")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if let profile = store.strength?.profile {
                ToolbarItem(placement: .topBarTrailing) { Button("\(Exercise.number(profile.bodyweight)) \(profile.unit)") { editing = true }.accessibilityLabel("Change bodyweight") }
            }
        }
        .sheet(isPresented: $editing) { StrengthProfileSheet(store: store, profile: store.strength?.profile) }
        .refreshable { await store.refreshStrength() }
    }

    private func pick(_ id: String) { withAnimation { selected = selected == id ? nil : id } }

    private func swatch(_ level: Int?) -> some View {
        RoundedRectangle(cornerRadius: 3).fill(level.map { theme.rank($0, scheme) } ?? .clear)
            .overlay { if level == nil { RoundedRectangle(cornerRadius: 3).stroke(.gray.opacity(0.6)) } }
            .frame(width: 12, height: 12)
    }

    private func key(_ title: String, _ level: Int?) -> some View {
        HStack(spacing: 6) { swatch(level); Text(title).font(.caption).foregroundStyle(.secondary) }
    }

    private func row(_ muscle: MuscleRank) -> some View {
        HStack(spacing: 10) {
            swatch(muscle.level)
            Text(muscle.title)
            Spacer()
            Text(muscle.rank ?? "—").foregroundStyle(.secondary)
            ProgressView(value: muscle.progress).frame(width: 60).accessibilityHidden(muscle.rank == nil)
        }
        .contentShape(Rectangle())
    }

    @ViewBuilder private func detail(_ muscle: MuscleRank) -> some View {
        if let best = muscle.best {
            LabeledContent("Best", value: best)
            LabeledContent("Next", value: muscle.next ?? "Top rank reached")
        } else {
            Text("Set a max or log a lift that works this muscle to rank it.").foregroundStyle(.secondary)
        }
    }
}

private struct StrengthProfileSheet: View {
    @ObservedObject var store: MyDayStore
    @Environment(\.dismiss) private var dismiss
    @State private var weight: String
    @State private var unit: String
    @State private var standard: String
    @State private var failure: String?
    @State private var saving = false

    init(store: MyDayStore, profile: StrengthProfile?) {
        self.store = store
        _weight = State(initialValue: profile.map { Exercise.number($0.bodyweight) } ?? "")
        _unit = State(initialValue: profile?.unit ?? "lb")
        _standard = State(initialValue: profile?.standard ?? "")
    }

    var body: some View {
        NavigationStack {
            Form {
                TextField("Bodyweight", text: $weight).keyboardType(.decimalPad)
                Picker("Unit", selection: $unit) { Text("lb").tag("lb"); Text("kg").tag("kg") }.pickerStyle(.segmented)
                Picker("Compare with", selection: $standard) {
                    if standard.isEmpty { Text("Choose").tag("") }
                    Text("Men’s standards").tag("men")
                    Text("Women’s standards").tag("women")
                }
                if let failure { Text(failure).foregroundStyle(.red) }
            }
            .navigationTitle("Your bodyweight")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { save() }.disabled(Exercise.value(from: weight) == nil || standard.isEmpty || saving)
                }
            }
        }
        .presentationDetents([.medium])
    }

    private func save() {
        guard let value = Exercise.value(from: weight) else { return }
        saving = true
        Task {
            failure = await store.saveStrengthProfile(StrengthProfile(bodyweight: value, unit: unit, standard: standard))
            saving = false
            if failure == nil { dismiss() }
        }
    }
}
