import SwiftUI
import MyDayCore

private struct SetDraft: Identifiable {
    let id = UUID()
    var reps = "", weight = "", minutes = "", seconds = "", distance = ""

    init() {}

    init(_ set: ExerciseSet) {
        reps = set.reps.map(String.init) ?? ""
        weight = set.weight.map(Exercise.number) ?? ""
        distance = set.distance.map(Exercise.number) ?? ""
        minutes = set.seconds.map { String($0 / 60) } ?? ""
        seconds = set.seconds.map { String($0 % 60) } ?? ""
    }

    init(copying other: SetDraft) {
        (reps, weight, minutes, seconds, distance) = (other.reps, other.weight, other.minutes, other.seconds, other.distance)
    }

    /// Nil when something required is missing or not a number.
    func value(for type: ExerciseType) -> ExerciseSet? {
        func optional(_ text: String) -> Double?? { text.isEmpty ? .some(nil) : Exercise.value(from: text).map { .some($0) } }
        if type == .strength {
            guard let reps = Int(reps), (1...1000).contains(reps), let weight = optional(weight), (weight ?? 0) <= 5000 else { return nil }
            return ExerciseSet(reps: reps, weight: weight)
        }
        guard let minutes = Int(minutes.isEmpty ? "0" : minutes), let seconds = Int(seconds.isEmpty ? "0" : seconds),
              (0...2879).contains(minutes), (0...59).contains(seconds), minutes + seconds > 0 else { return nil }
        let total = minutes * 60 + seconds
        if type == .timed {
            guard let weight = optional(weight), (weight ?? 0) <= 5000 else { return nil }
            return ExerciseSet(weight: weight, seconds: total)
        }
        guard let distance = optional(distance), (distance ?? 1) > 0, (distance ?? 1) <= 1000 else { return nil }
        return ExerciseSet(seconds: total, distance: distance)
    }
}

private struct ExerciseDraft: Identifiable {
    let id = UUID()
    var name: String
    var type: ExerciseType
    var unit: String
    var sets: [SetDraft]

    init(name: String, type: ExerciseType, unit: String) {
        (self.name, self.type, self.unit, sets) = (name, type, unit, [SetDraft()])
    }

    init(_ exercise: Exercise) {
        (name, type, unit, sets) = (exercise.name, exercise.type, exercise.unit, exercise.sets.map(SetDraft.init))
    }

    var value: Exercise? {
        let values = sets.compactMap { $0.value(for: type) }
        return values.count == sets.count && !sets.isEmpty ? Exercise(name: name, type: type, unit: unit, sets: values) : nil
    }
}

struct WorkoutEditor: View {
    @ObservedObject var store: MyDayStore
    let entry: Entry?
    @Environment(\.dismiss) private var dismiss
    @AppStorage("weightUnit") private var weightUnit = "lb"
    @AppStorage("distanceUnit") private var distanceUnit = "mi"
    @State private var title: String
    @State private var date: Date
    @State private var notes: String
    @State private var exercises: [ExerciseDraft]
    @State private var choosing = false
    @State private var saving = false
    @State private var failure: String?

    init(store: MyDayStore, entry: Entry?) {
        self.store = store
        self.entry = entry
        _title = State(initialValue: entry?.title ?? "")
        _date = State(initialValue: entry?.date ?? .now)
        _notes = State(initialValue: entry?.details ?? "")
        _exercises = State(initialValue: (entry?.exercises ?? []).map(ExerciseDraft.init))
    }

    private var finished: [Exercise]? {
        let values = exercises.compactMap(\.value)
        return values.count == exercises.count ? values : nil
    }

    var body: some View {
        NavigationStack {
            CozyForm {
                Section {
                    TextField("Name, such as Push day", text: $title)
                    DatePicker("When", selection: $date)
                }
                ForEach($exercises) { $exercise in
                    ExerciseSection(exercise: $exercise, previous: Exercise.lastTime(exercise.name, in: store.entries, except: entry?.id),
                                    remember: remember) { exercises.removeAll { $0.id == exercise.id } }
                }
                Section {
                    Button { choosing = true } label: { Label("Add exercise", systemImage: "plus.circle.fill") }
                        .disabled(exercises.count >= 50)
                }
                Section("Notes") { TextField("How did it feel?", text: $notes, axis: .vertical) }
                if let failure { Text(failure).foregroundStyle(.red) }
                if finished == nil {
                    Text("Fill in every set to save: reps for lifting, time for holds and cardio.").font(.footnote).foregroundStyle(.secondary)
                }
            }
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle(entry == nil ? "Log workout" : "Edit workout")
            .navigationBarTitleDisplayMode(.inline)
            .interactiveDismissDisabled(!exercises.isEmpty)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Save") { save() }.disabled(finished == nil || saving) }
            }
            .sheet(isPresented: $choosing) {
                ExercisePicker(history: store.entries) { name, type in
                    exercises.append(ExerciseDraft(name: name, type: type, unit: type == .cardio ? distanceUnit : weightUnit))
                }
            }
        }
    }

    private func remember(_ unit: String, for type: ExerciseType) {
        if type == .cardio { distanceUnit = unit } else { weightUnit = unit }
    }

    private func save() {
        guard let finished else { return }
        saving = true
        failure = nil
        let name = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let draft = EntryDraft(kind: .workout, title: name.isEmpty ? "Workout" : name, details: notes, date: date, exercises: finished)
        Task {
            if await store.add(draft, replacing: entry?.id) { dismiss() } else { failure = store.errorMessage }
            saving = false
        }
    }
}

private struct ExerciseSection: View {
    @Binding var exercise: ExerciseDraft
    let previous: Exercise?
    let remember: (String, ExerciseType) -> Void
    let remove: () -> Void

    var body: some View {
        Section {
            if let previous {
                Button {
                    let copy = ExerciseDraft(previous)
                    (exercise.type, exercise.unit, exercise.sets) = (copy.type, copy.unit, copy.sets)
                } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Last time: \(previous.summary)").font(.footnote).foregroundStyle(.secondary)
                        Text("Use these").font(.footnote.bold())
                    }
                }
            }
            ForEach(Array($exercise.sets.enumerated()), id: \.element.id) { index, $set in
                HStack {
                    Text("\(index + 1)").foregroundStyle(.secondary).frame(width: 22, alignment: .leading)
                    if exercise.type == .strength {
                        field("Reps", $set.reps, .numberPad)
                        Text("×").foregroundStyle(.secondary)
                    } else {
                        field("Min", $set.minutes, .numberPad)
                        Text(":").foregroundStyle(.secondary)
                        field("Sec", $set.seconds, .numberPad)
                    }
                    if exercise.type == .cardio { field("Distance", $set.distance, .decimalPad) } else { field("Weight", $set.weight, .decimalPad) }
                    Text(exercise.unit).foregroundStyle(.secondary)
                }
            }
            .onDelete { offsets in if exercise.sets.count > offsets.count { exercise.sets.remove(atOffsets: offsets) } }
            Button("Add set") { exercise.sets.append(exercise.sets.last.map(SetDraft.init(copying:)) ?? SetDraft()) }
                .disabled(exercise.sets.count >= 50)
        } header: {
            HStack {
                Text(exercise.name).font(.headline).foregroundStyle(.primary).textCase(nil)
                Spacer()
                Menu {
                    Picker("Unit", selection: Binding(get: { exercise.unit }, set: { exercise.unit = $0; remember($0, exercise.type) })) {
                        ForEach(exercise.type.units, id: \.self) { Text($0) }
                    }
                    Button("Remove exercise", role: .destructive, action: remove)
                } label: { Image(systemName: "ellipsis.circle") }
                    .accessibilityLabel("Options for \(exercise.name)")
            }
        }
    }

    private func field(_ label: String, _ text: Binding<String>, _ keyboard: UIKeyboardType) -> some View {
        TextField(label, text: text).keyboardType(keyboard).multilineTextAlignment(.center)
            .padding(.vertical, 6).background(Color.secondary.opacity(0.12), in: RoundedRectangle(cornerRadius: 8))
            .accessibilityLabel(label)
    }
}

private struct ExercisePicker: View {
    let history: [Entry]
    let choose: (String, ExerciseType) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var search = ""
    @State private var customType: ExerciseType = .strength

    private var query: String { search.trimmingCharacters(in: .whitespacesAndNewlines) }

    private var recent: [Exercise] {
        var seen = Set<String>()
        return Array(history.flatMap { $0.exercises ?? [] }.filter { seen.insert($0.name.lowercased()).inserted }.prefix(query.isEmpty ? 8 : 200))
    }

    private func matches(_ name: String) -> Bool { query.isEmpty || name.localizedCaseInsensitiveContains(query) }

    private var isNew: Bool {
        let known = ExerciseGroup.library.flatMap(\.exercises) + recent.map(\.name)
        return !query.isEmpty && !known.contains { $0.caseInsensitiveCompare(query) == .orderedSame }
    }

    var body: some View {
        NavigationStack {
            CozyList {
                if isNew {
                    Section("Your own") {
                        Picker("Track by", selection: $customType) { ForEach(ExerciseType.allCases) { Text($0.title).tag($0) } }
                            .pickerStyle(.segmented)
                        row(String(query.prefix(100)), customType, label: "Add “\(query.prefix(100))”")
                    }
                }
                let used = recent.filter { matches($0.name) }
                if !used.isEmpty { Section("Recent") { ForEach(used, id: \.name) { row($0.name, $0.type) } } }
                ForEach(ExerciseGroup.library) { group in
                    let names = group.exercises.filter(matches)
                    if !names.isEmpty { Section(group.name) { ForEach(names, id: \.self) { row($0, group.type) } } }
                }
            }
            .searchable(text: $search, placement: .navigationBarDrawer(displayMode: .always), prompt: "Search or type your own")
            .navigationTitle("Exercises")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
        }
    }

    private func row(_ name: String, _ type: ExerciseType, label: String? = nil) -> some View {
        Button(label ?? name) { choose(name, type); dismiss() }.foregroundStyle(label == nil ? AnyShapeStyle(.primary) : AnyShapeStyle(.tint))
    }
}
