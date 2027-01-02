import MyDayCore
import SwiftUI

func habitSymbol(_ icon: String) -> String {
    ["water": "drop", "gym": "dumbbell", "sleep": "moon", "sun": "sun.max", "leaf": "leaf", "work": "laptopcomputer", "savings": "gift", "book": "book", "heart": "heart"][icon] ?? "star"
}

/// The picture, the greeting and how the day is going.
struct Hero: View {
    @ObservedObject var store: MyDayStore
    private let look = Look()

    private var greeting: String {
        let hour = Calendar.current.component(.hour, from: .now)
        let hello = hour < 5 || hour >= 18 ? "Good evening" : hour < 12 ? "Good morning" : "Good afternoon"
        guard let name = store.username?.split(separator: "@").first else { return hello }
        return "\(hello), \(name.prefix(1).uppercased())\(name.dropFirst())"
    }

    private var words: String {
        let today = Date.now.formatted(.dateTime.weekday(.wide).month(.wide).day())
        guard let report = store.habits, !report.habits.isEmpty else { return today }
        return today + (report.doneToday == report.habits.count ? ". Everything is in bloom." : ". Finish a habit to make the trees bloom.")
    }

    var body: some View {
        let report = store.habits
        let bloom = report.map { $0.habits.isEmpty ? 1 : Double($0.doneToday) / Double($0.habits.count) } ?? 1
        VStack(alignment: .leading, spacing: 6) {
            Text(greeting).font(Serif.font(38, relativeTo: .largeTitle)).lineLimit(2).minimumScaleFactor(0.7).accessibilityAddTraits(.isHeader)
            Text(words).font(.subheadline).opacity(0.92).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 230)
            HStack(spacing: 8) {
                if let report, !report.habits.isEmpty {
                    pill("flame", "\(report.streak) day\(report.streak == 1 ? "" : "s")").accessibilityLabel("\(report.streak) days in a row")
                    pill("bolt", "\(report.xpToday) XP today")
                }
                Spacer()
                Menu {
                    Picker("Scenery", selection: look.$scenery) { ForEach(Scenery.allCases) { Label($0.title, systemImage: $0.symbol).tag($0) } }
                } label: { pill(look.scenery.symbol, nil) }
                    .accessibilityLabel("Scenery")
            }
        }
        .foregroundStyle(.white)
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background {
            SceneView(colors: look.scene, bloom: bloom, sky: 96).grayscale(look.theme == .mono ? 1 : 0)
                .overlay(alignment: .top) { LinearGradient(colors: [.black.opacity(0.3), .clear], startPoint: .top, endPoint: .bottom).frame(height: 150) }
        }
        .clipShape(RoundedRectangle(cornerRadius: 24))
        .overlay { RoundedRectangle(cornerRadius: 24).stroke(look.line) }
    }

    private func pill(_ symbol: String, _ text: String?) -> some View {
        HStack(spacing: 5) { Image(systemName: symbol); if let text { Text(text) } }
            .font(.footnote.weight(.semibold)).foregroundStyle(.white).lineLimit(1)
            .padding(.horizontal, 11).frame(minHeight: 32)
            .background(Color(hex: 0x0E0D30).opacity(0.6), in: Capsule())
            .overlay { Capsule().stroke(.white.opacity(0.2)) }
    }
}

struct HabitsPanel: View {
    @ObservedObject var store: MyDayStore
    @State private var adding = false
    @State private var editing: Habit?
    @State private var planting = false

    var body: some View {
        Panel(title: "Habits", note: "Tap one when it’s done") {
            HStack(spacing: 14) {
                if let habits = store.habits?.habits, !habits.isEmpty { WeekDots(habits: habits) }
                Button { adding = true } label: { Image(systemName: "plus").frame(width: 34, height: 34).background(Color.primary.opacity(0.1), in: Circle()) }
                    .buttonStyle(.plain).accessibilityLabel("Add a habit")
            }
        } content: {
            if let problem = store.habitMessage { Text(problem).font(.footnote).foregroundStyle(.red) }
            if let habits = store.habits?.habits {
                if habits.isEmpty {
                    Text("No habits yet. Start with a few common ones, then change them to suit you.").font(.subheadline).foregroundStyle(.secondary)
                    ForEach(HabitFields.starters, id: \.title) { Label($0.title, systemImage: habitSymbol($0.icon)).font(.subheadline) }
                    Button { planting = true; Task { await store.addHabits(HabitFields.starters); planting = false } } label: { Text(planting ? "Planting…" : "Add these six").frame(maxWidth: .infinity) }
                        .buttonStyle(SolidButton()).disabled(planting)
                } else {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 145), spacing: 10)], spacing: 10) {
                        ForEach(habits) { habit in HabitCard(store: store, habit: habit) { editing = habit } }
                    }
                }
            } else if store.habitMessage == nil {
                Text(store.isRefreshing ? "Loading…" : "Habits need a connection. Pull down to try again.").font(.subheadline).foregroundStyle(.secondary)
            }
        }
        .sheet(isPresented: $adding) { HabitSheet(store: store, habit: nil) }
        .sheet(item: $editing) { HabitSheet(store: store, habit: $0) }
    }
}

/// A dot for each of the last seven days, brighter when more was done.
private struct WeekDots: View {
    let habits: [Habit]

    var body: some View {
        let days = (-6...0).compactMap { Calendar.current.date(byAdding: .day, value: $0, to: .now) }
        let counts = days.map { day in habits.filter { $0.isDone(on: day) }.count }
        HStack(spacing: 7) {
            ForEach(Array(counts.enumerated()), id: \.offset) { _, count in
                Circle().fill(count > 0 ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary)).opacity(0.3 + 0.7 * Double(count) / Double(habits.count)).frame(width: 7, height: 7)
            }
        }
        .accessibilityElement().accessibilityLabel("Habits done each day, last 7 days: \(counts.map(String.init).joined(separator: ", ")) of \(habits.count)")
    }
}

private struct HabitCard: View {
    @ObservedObject var store: MyDayStore
    let habit: Habit
    let edit: () -> Void
    private let look = Look()

    private var hue: Color {
        if look.theme == .mono { return Color(hex: 0x555555) }
        return Color(hex: ["water": 0x3D7BE0, "gym": 0xB0567C, "sun": 0xB8607F, "heart": 0xB8607F, "leaf": 0x3F8F8F, "savings": 0x3F8F8F, "work": 0x4A6FC0, "book": 0x9A6A8F][habit.icon] ?? 0x5A56C4)
    }

    var body: some View {
        let done = habit.isDone(), started = store.timer.flatMap { $0.id == habit.id ? $0.start : nil }
        Button { Task { await store.setHabit(habit, to: habit.amountAfterTap()) } } label: {
            VStack(alignment: .leading) {
                HStack(spacing: 7) {
                    Image(systemName: habitSymbol(habit.icon)).font(.footnote).frame(width: 30, height: 30).overlay { Circle().stroke(Color.primary.opacity(0.45)) }
                    if habit.streak > 0 { Label("\(habit.streak)", systemImage: "flame").labelStyle(Tight()).font(.footnote.weight(.semibold)) }
                }
                Spacer(minLength: 22)
                HStack(alignment: .bottom, spacing: 2) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(habit.title).font(.subheadline.weight(.semibold)).lineLimit(2).minimumScaleFactor(0.85).multilineTextAlignment(.leading)
                        Group { if let started { Text(started, style: .timer).monospacedDigit() } else { Text(habit.status()) } }
                            .font(.caption).foregroundStyle(Color.primary.opacity(0.75)).lineLimit(1).minimumScaleFactor(0.8)
                    }
                    Spacer(minLength: 0)
                    TreeView(colors: look.scene, bloom: habit.progress()).frame(width: 52, height: 48)
                        .grayscale(look.theme == .mono ? 1 : 0).brightness(look.theme == .mono && !look.scene.isLight ? 0.2 : 0).animation(.spring(duration: 0.8), value: habit.progress())
                }
            }
            .padding(12)
            .frame(maxWidth: .infinity, minHeight: 142, alignment: .leading)
            .background(LinearGradient(colors: [hue.opacity(0.28), hue.opacity(0.5)], startPoint: .topLeading, endPoint: .bottomTrailing), in: RoundedRectangle(cornerRadius: 18))
            .overlay { RoundedRectangle(cornerRadius: 18).stroke(done ? AnyShapeStyle(.tint) : AnyShapeStyle(hue.opacity(0.6))) }
            .contentShape(RoundedRectangle(cornerRadius: 18))
        }
        .buttonStyle(.plain)
        .foregroundStyle(Color.primary)
        .sensoryFeedback(.success, trigger: done) { !$0 && $1 }
        .accessibilityLabel("\(habit.title), \(habit.status()), \(habit.streak) day streak")
        .accessibilityHint(habit.unit == .glasses ? "Adds a glass" : done ? "Marks it not done" : "Marks it done")
        .overlay(alignment: .topTrailing) {
            HStack(spacing: 0) {
                if habit.unit == .min {
                    Button { store.toggleTimer(habit) } label: {
                        Image(systemName: started == nil ? "play.fill" : "stop.fill").font(.caption2).frame(width: 26, height: 26).background(Color.primary.opacity(0.16), in: Circle()).frame(width: 36, height: 44)
                    }
                    .accessibilityLabel(started == nil ? "Time \(habit.title)" : "Stop timing \(habit.title)")
                }
                Button(action: edit) { Image(systemName: "ellipsis").font(.footnote).frame(width: 34, height: 44).contentShape(Rectangle()) }
                    .accessibilityLabel("Edit \(habit.title)")
            }
            .buttonStyle(.plain).foregroundStyle(Color.primary).padding(.trailing, 4).padding(.top, 5)
        }
    }
}

private struct Tight: LabelStyle {
    func makeBody(configuration: Configuration) -> some View { HStack(spacing: 2) { configuration.icon; configuration.title } }
}

struct SolidButton: ButtonStyle {
    @Environment(\.isEnabled) private var enabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(.subheadline.bold()).foregroundStyle(Color.onTint).padding(.vertical, 13).padding(.horizontal, 16)
            .background(.tint, in: RoundedRectangle(cornerRadius: 13)).opacity(!enabled ? 0.5 : configuration.isPressed ? 0.75 : 1)
    }
}

/// Six months of each habit, a square a day, like GitHub's contribution grid.
struct GoalsPanel: View {
    @ObservedObject var store: MyDayStore

    var body: some View {
        if let habits = store.habits?.habits, !habits.isEmpty {
            let grid = HabitGrid()
            Panel(title: "Goals met", note: "The last six months, a square for each day") {
                ForEach(habits) { habit in
                    let met = grid.met(habit)
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Label(habit.title, systemImage: habitSymbol(habit.icon)).font(.subheadline.weight(.semibold)).lineLimit(1)
                            Spacer()
                            Text("\(met) day\(met == 1 ? "" : "s")").font(.footnote).foregroundStyle(.secondary)
                        }
                        GridPicture(habit: habit, grid: grid)
                    }
                    .frame(maxWidth: 460)
                    .padding(.bottom, 6)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("\(habit.title), goal met on \(met) days in the last six months")
                }
                HStack(spacing: 12) {
                    ForEach([("Not yet", 0.0), ("Partly", 0.5), ("Goal met", 1.0)], id: \.0) { name, level in
                        HStack(spacing: 5) {
                            RoundedRectangle(cornerRadius: 2.5).fill(GridPicture.style(level)).frame(width: 11, height: 11)
                            Text(name)
                        }
                    }
                }
                .font(.caption).foregroundStyle(.secondary).accessibilityHidden(true)
            }
        }
    }
}

private struct GridPicture: View {
    let habit: Habit
    let grid: HabitGrid

    static func style(_ level: Double) -> AnyShapeStyle {
        level == 0 ? AnyShapeStyle(Color.primary.opacity(0.09)) : level < 1 ? AnyShapeStyle(.tint.opacity(0.4)) : AnyShapeStyle(.tint)
    }

    var body: some View {
        Canvas { context, size in
            let step = size.width / CGFloat(HabitGrid.weeks), top = size.height - 7 * step
            for (column, name) in grid.months where column < HabitGrid.weeks - 1 {
                context.draw(Text(name).font(.system(size: 10)).foregroundStyle(.secondary), at: CGPoint(x: CGFloat(column) * step, y: 0), anchor: .topLeading)
            }
            for (column, days) in grid.columns.enumerated() {
                for (row, day) in days.enumerated() {
                    let square = CGRect(x: CGFloat(column) * step, y: top + CGFloat(row) * step, width: step, height: step).insetBy(dx: step * 0.1, dy: step * 0.1)
                    context.fill(Path(roundedRect: square, cornerRadius: step * 0.2), with: .style(Self.style(habit.level(on: day))))
                }
            }
        }
        .aspectRatio(CGFloat(HabitGrid.weeks) / 8.2, contentMode: .fit)
    }
}

/// A big glass for the first habit measured in glasses.
struct WaterPanel: View {
    @ObservedObject var store: MyDayStore

    var body: some View {
        if let habit = store.habits?.habits.first(where: { $0.unit == .glasses }) {
            let amount = habit.amount()
            Panel(title: habit.title, note: "\(Exercise.number(amount)) of \(Exercise.number(habit.target)) glasses") {
                Glass(level: habit.progress()).frame(width: 190, height: 220).frame(maxWidth: .infinity)
                    .accessibilityHidden(true)
                HStack(spacing: 10) {
                    Button { Task { await store.setHabit(habit, to: amount + 1) } } label: { Label("Pour a glass", systemImage: "plus").frame(maxWidth: .infinity) }
                        .buttonStyle(SolidButton())
                    Button { Task { await store.setHabit(habit, to: max(0, amount - 1)) } } label: { Image(systemName: "minus").frame(width: 46, height: 46).background(Color.primary.opacity(0.1), in: Circle()) }
                        .buttonStyle(.plain).disabled(amount == 0).accessibilityLabel("Take one glass back")
                }
            }
        }
    }
}

private struct Glass: View {
    let level: Double
    @AppStorage(Theme.key) private var theme = Theme.standard
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var flowing = false

    var body: some View {
        GeometryReader { space in
            let height = space.size.height
            ZStack(alignment: .bottom) {
                Tumbler().fill(theme == .mono ? Color.primary.opacity(0.08) : Color(hex: 0xA5D4FF).opacity(0.2))
                ZStack(alignment: .top) {
                    Wave(phase: flowing ? 1 : 0).fill(Color(hex: theme == .mono ? 0xDDDDDD : 0xA5D4FF).opacity(0.6)).offset(y: -3)
                    Wave(phase: flowing ? 1.5 : 0.5).fill(Color(hex: theme == .mono ? 0xBBBBBB : 0x5AA9F2).opacity(0.88))
                }
                .frame(height: height)
                .offset(y: height * (1 - 0.86 * level) + (level == 0 ? 12 : 0))
                .animation(.spring(duration: 1), value: level)
                .mask { Tumbler().padding(4) }
                Tumbler().stroke(Color.primary.opacity(0.45), lineWidth: 2)
                Ellipse().fill(Color.primary.opacity(0.12)).stroke(Color.primary.opacity(0.5), lineWidth: 2).frame(height: 11).frame(maxHeight: .infinity, alignment: .top).offset(y: -5)
            }
        }
        .onAppear { if !reduceMotion { withAnimation(.linear(duration: 5).repeatForever(autoreverses: false)) { flowing = true } } }
    }

    private struct Tumbler: Shape {
        func path(in r: CGRect) -> Path {
            let inset = r.width * 0.12, corner = r.width * 0.07
            return Path { p in
                p.move(to: CGPoint(x: r.minX, y: r.minY))
                p.addLine(to: CGPoint(x: r.minX + inset - 2, y: r.maxY - corner))
                p.addQuadCurve(to: CGPoint(x: r.minX + inset + corner, y: r.maxY), control: CGPoint(x: r.minX + inset, y: r.maxY))
                p.addLine(to: CGPoint(x: r.maxX - inset - corner, y: r.maxY))
                p.addQuadCurve(to: CGPoint(x: r.maxX - inset + 2, y: r.maxY - corner), control: CGPoint(x: r.maxX - inset, y: r.maxY))
                p.addLine(to: CGPoint(x: r.maxX, y: r.minY))
                p.closeSubpath()
            }
        }
    }

    private struct Wave: Shape {
        /// Whole numbers look the same, so the loop has no seam.
        var phase: Double
        var animatableData: Double { get { phase } set { phase = newValue } }

        func path(in r: CGRect) -> Path {
            Path { p in
                p.move(to: CGPoint(x: r.minX, y: r.maxY))
                for step in 0...40 {
                    let x = Double(step) / 40
                    p.addLine(to: CGPoint(x: r.minX + r.width * x, y: r.minY + 4 * sin((x * 1.5 + phase) * 2 * .pi)))
                }
                p.addLine(to: CGPoint(x: r.maxX, y: r.maxY))
                p.closeSubpath()
            }
        }
    }
}

private struct HabitSheet: View {
    @ObservedObject var store: MyDayStore
    let habit: Habit?
    @Environment(\.dismiss) private var dismiss
    @State private var fields: HabitFields
    @State private var amount: Double
    @State private var saving = false
    @State private var failed = false
    @State private var deleting = false
    private let look = Look()

    init(store: MyDayStore, habit: Habit?) {
        self.store = store
        self.habit = habit
        _fields = State(initialValue: habit?.fields ?? HabitFields(title: "", icon: "star", unit: .once, target: 1))
        _amount = State(initialValue: habit?.amount() ?? 0)
    }

    private var ready: HabitFields {
        var ready = fields
        ready.title = fields.title.trimmingCharacters(in: .whitespacesAndNewlines)
        if fields.unit == .once { ready.target = 1 }
        return ready
    }

    var body: some View {
        NavigationStack {
            CozyForm {
                Section { TextField("Stretch, call home, floss…", text: $fields.title) }
                Section("Icon") {
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 5), spacing: 10) {
                        ForEach(HabitFields.icons, id: \.self) { icon in
                            Button { fields.icon = icon } label: {
                                Image(systemName: habitSymbol(icon)).frame(width: 42, height: 42)
                                    .foregroundStyle(fields.icon == icon ? AnyShapeStyle(Color.onTint) : AnyShapeStyle(.primary))
                                    .background(fields.icon == icon ? AnyShapeStyle(.tint) : AnyShapeStyle(Color.primary.opacity(0.08)), in: Circle())
                            }
                            .buttonStyle(.plain).accessibilityLabel(icon).accessibilityAddTraits(fields.icon == icon ? .isSelected : [])
                        }
                    }
                    .padding(.vertical, 6)
                }
                Section {
                    Picker("Measured in", selection: $fields.unit) { ForEach(HabitFields.Unit.allCases) { Text($0.title).tag($0) } }
                    if fields.unit != .once {
                        LabeledContent("Daily goal") { TextField("Goal", value: $fields.target, format: .number).keyboardType(.decimalPad).multilineTextAlignment(.trailing) }
                        if habit != nil { LabeledContent("So far today") { TextField("Amount", value: $amount, format: .number).keyboardType(.decimalPad).multilineTextAlignment(.trailing) } }
                    }
                }
                if failed { Text("Could not save. Check your connection and try again.").foregroundStyle(.red) }
                if habit != nil { Section { Button("Delete habit", role: .destructive) { deleting = true } } }
            }
            .navigationTitle(habit == nil ? "New habit" : "Edit habit")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { finish { await habit == nil ? store.addHabits([ready]) : store.saveHabit(habit!, ready, amount: fields.unit == .once ? min(1, amount) : amount) } }
                        .disabled(saving || ready.title.isEmpty || ready.title.count > 60 || !(ready.target > 0 && ready.target <= 10_000) || !(0...10_000).contains(amount))
                }
            }
            .confirmationDialog("Delete this habit and its history?", isPresented: $deleting, titleVisibility: .visible) {
                if let habit { Button("Delete", role: .destructive) { finish { await store.deleteHabit(habit) } } }
            }
        }
    }

    private func finish(_ work: @escaping () async -> Bool) {
        saving = true
        Task {
            if await work() { dismiss() } else { failed = true }
            saving = false
        }
    }
}
