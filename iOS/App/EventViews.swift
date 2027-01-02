import EventKit
import MyDayCore
import SwiftUI

/// MyDay and calendar events side by side. Where an event is kept makes no difference to how it looks.
enum EventItem: Identifiable {
    case entry(Entry), calendar(ImportedItem)

    var id: String {
        switch self {
        case .entry(let entry): entry.id
        case .calendar(let item): item.id
        }
    }

    var date: Date? {
        switch self {
        case .entry(let entry): entry.date
        case .calendar(let item): item.startDate
        }
    }

    /// Midnight of every day this event touches.
    var days: [Date] {
        guard let date else { return [] }
        if case .calendar(let item) = self { return Calendar.current.days(from: date, to: item.endDate) }
        return Calendar.current.days(from: date, to: nil)
    }

    var forWidget: WidgetSnapshot.Event? {
        guard let date else { return nil }
        switch self {
        case .entry(let entry): return .init(title: entry.title, start: date)
        case .calendar(let item): return .init(title: item.title, start: date, end: item.endDate, allDay: item.allDay)
        }
    }

    var isToday: Bool { days.contains(Calendar.current.startOfDay(for: .now)) }

    /// Today counts as upcoming all day, so an event does not vanish when it starts.
    var isUpcoming: Bool { isToday || (date ?? .distantPast) > .now }
}

extension MyDayStore {
    /// Every event, soonest first; those without a date last.
    var events: [EventItem] {
        (entries.filter { $0.kind == .event }.map(EventItem.entry) + imports.filter { $0.kind == "event" }.map(EventItem.calendar))
            .sorted { ($0.date ?? .distantFuture, $0.id) < ($1.date ?? .distantFuture, $1.id) }
    }
}

struct EventRow: View {
    @ObservedObject var store: MyDayStore
    let item: EventItem
    @State private var editingEntry = false
    @State private var editingEvent: EKEvent?
    @State private var readOnly = false

    private var content: (title: String, when: String?, notes: String, place: String, done: Bool) {
        switch item {
        case .entry(let entry):
            return (entry.title, entry.date?.formatted(date: .abbreviated, time: .shortened), entry.details, "MyDay", entry.completed)
        case .calendar(let event):
            let when = event.startDate.map { event.allDay ? $0.formatted(date: .abbreviated, time: .omitted) + " · All day" : $0.formatted(date: .abbreviated, time: .shortened) }
            let days = item.days
            if let first = days.first, let last = days.last, first != last, event.allDay {
                return (event.title, (first..<last).formatted(date: .abbreviated, time: .omitted), "", event.detail, false)
            }
            return (event.title, when ?? event.day, "", event.detail, false)
        }
    }

    var body: some View {
        let content = content
        Button(action: edit) {
            VStack(alignment: .leading, spacing: 4) {
                Text(content.title.isEmpty ? "Untitled" : content.title).font(.headline).strikethrough(content.done)
                if let when = content.when { Text(when).font(.caption).foregroundStyle(.secondary) }
                if !content.notes.isEmpty { Text(content.notes).font(.subheadline).foregroundStyle(.secondary) }
                Label(content.place, systemImage: "calendar").font(.caption).foregroundStyle(.secondary)
            }
            .padding(.vertical, 4)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityHint("Edits this event")
        .swipeActions(edge: .trailing) {
            if case .entry(let entry) = item { Button("Delete", role: .destructive) { Task { await store.delete(entry) } } }
        }
        .swipeActions(edge: .leading) {
            if case .entry(let entry) = item { Button(entry.completed ? "Not done" : "Done") { Task { await store.toggle(entry) } }.tint(.green) }
        }
        .sheet(isPresented: $editingEntry) {
            if case .entry(let entry) = item { AddEntrySheet(store: store, initialKind: .event, entry: entry) }
        }
        .sheet(item: $editingEvent) { event in
            CalendarEventEditor(event: event) { editingEvent = nil; Task { await store.refresh() } }.ignoresSafeArea()
        }
        .alert("This event can’t be edited here", isPresented: $readOnly) {} message: { Text("Its calendar is read-only, or it is not on this iPhone.") }
    }

    private func edit() {
        switch item {
        case .entry: editingEntry = true
        case .calendar(let event):
            editingEvent = CalendarSync.shared.editableEvent(for: event)
            readOnly = editingEvent == nil
        }
    }
}

struct EventsView: View {
    @ObservedObject var store: MyDayStore
    @State private var showingAdd = false
    @State private var selected: Date?

    var body: some View {
        let events = store.events
        let limit = Calendar.current.date(byAdding: .day, value: 31, to: Calendar.current.startOfDay(for: .now))!
        CozyList {
            CalendarStatus(store: store)
            if store.showingCachedData { Label("Showing last synced entries", systemImage: "wifi.slash").font(.footnote).foregroundStyle(.orange) }
            if let error = store.errorMessage { Text(error).foregroundStyle(.red) }
            Section { MonthView(counts: Dictionary(events.flatMap(\.days).map { ($0, 1) }, uniquingKeysWith: +), selected: $selected) }
            if let selected {
                Section {
                    let items = events.filter { $0.days.contains(selected) }
                    if items.isEmpty { Text("No events").foregroundStyle(.secondary) }
                    ForEach(items) { EventRow(store: store, item: $0) }
                } header: {
                    HStack {
                        Text(selected.formatted(.dateTime.weekday(.wide).month(.wide).day()))
                        Spacer()
                        Button("Next 30 days") { self.selected = nil }.font(.footnote)
                    }
                }
            } else {
                Section("Next 30 days") {
                    let items = events.filter { $0.isUpcoming && ($0.date ?? .distantFuture) < limit }
                    if items.isEmpty { Text("Nothing coming up").foregroundStyle(.secondary) }
                    ForEach(items) { EventRow(store: store, item: $0) }
                }
            }
            Section { NavigationLink("Show all events") { AllEventsView(store: store) } } footer: { Text("Includes later, past and undated events.") }
        }
        .navigationTitle("Events")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button { showingAdd = true } label: { Image(systemName: "plus") }.accessibilityLabel("Add event")
            }
        }
        .sheet(isPresented: $showingAdd) { AddEntrySheet(store: store, initialKind: .event, day: selected) }
        .refreshable { await store.refresh() }
    }
}

private struct AllEventsView: View {
    @ObservedObject var store: MyDayStore

    var body: some View {
        let events = store.events
        let upcoming = shortened(events.filter(\.isUpcoming)), undated = events.filter { $0.date == nil }
        let past = Array(events.filter { $0.date != nil && !$0.isUpcoming }.reversed())
        CozyList {
            if events.isEmpty { ContentUnavailableView("No events", systemImage: "calendar", description: Text("Add one from the Events tab.")) }
            section("Upcoming", upcoming)
            section("No date (not in your calendar)", undated)
            section("Past", past)
        }
        .navigationTitle("All events")
        .navigationBarTitleDisplayMode(.inline)
        .refreshable { await store.refresh() }
    }

    /// Beyond the next month, a repeating event is listed once; the calendar shows every occurrence.
    private func shortened(_ items: [EventItem]) -> [EventItem] {
        let soon = Calendar.current.date(byAdding: .day, value: 31, to: .now)!
        var series: Set<String> = []
        return items.filter { item in
            guard case .calendar(let event) = item else { return true }
            return series.insert(event.series).inserted || (event.startDate ?? .distantPast) < soon
        }
    }

    @ViewBuilder private func section(_ title: String, _ items: [EventItem]) -> some View {
        if !items.isEmpty { Section(title) { ForEach(items) { EventRow(store: store, item: $0) } } }
    }
}

/// A month at a glance, with a dot for each event up to three.
private struct MonthView: View {
    let counts: [Date: Int]
    @Binding var selected: Date?
    @State private var month = Date.now
    private let calendar = Calendar.current

    private var weekdays: [String] {
        let names = calendar.veryShortStandaloneWeekdaySymbols, first = calendar.firstWeekday - 1
        return Array(names[first...] + names[..<first])
    }

    var body: some View {
        VStack(spacing: 10) {
            HStack(spacing: 18) {
                Text(month.formatted(.dateTime.month(.wide).year())).font(.title3.bold())
                Spacer()
                if !calendar.isDate(month, equalTo: .now, toGranularity: .month) { Button("Today") { month = .now; selected = nil } }
                Button { move(-1) } label: { Image(systemName: "chevron.left") }.accessibilityLabel("Previous month")
                Button { move(1) } label: { Image(systemName: "chevron.right") }.accessibilityLabel("Next month")
            }
            // Plain rows with fixed heights: a lazy grid inside a List cell can loop while sizing itself and crash.
            VStack(spacing: 4) {
                HStack(spacing: 0) {
                    ForEach(Array(weekdays.enumerated()), id: \.offset) { Text($1).font(.caption2.bold()).foregroundStyle(.secondary).frame(maxWidth: .infinity) }
                }
                .accessibilityHidden(true)
                let days = calendar.monthGrid(for: month)
                ForEach(0..<(days.count + 6) / 7, id: \.self) { week in
                    HStack(spacing: 0) {
                        ForEach(0..<7, id: \.self) { column in
                            let index = week * 7 + column
                            if index < days.count, let day = days[index] { cell(day) } else { Color.clear.frame(maxWidth: .infinity).frame(height: 44) }
                        }
                    }
                }
            }
        }
        .buttonStyle(.borderless)
        .padding(.vertical, 4)
    }

    private func move(_ offset: Int) {
        month = calendar.date(byAdding: .month, value: offset, to: month) ?? month
        selected = nil
    }

    private func cell(_ day: Date) -> some View {
        let count = counts[day] ?? 0, isToday = calendar.isDateInToday(day), isSelected = selected == day
        return Button { selected = isSelected ? nil : day } label: {
            VStack(spacing: 3) {
                Text("\(calendar.component(.day, from: day))")
                    .fontWeight(isToday || isSelected ? .bold : .regular)
                    .foregroundStyle(isSelected ? AnyShapeStyle(Color(hex: 0x1C1020)) : isToday ? AnyShapeStyle(.tint) : AnyShapeStyle(Color.primary))
                    .frame(width: 32, height: 32)
                    .background { if isSelected { Circle().fill(.tint) } else if isToday { Circle().stroke(.tint, lineWidth: 1.5) } }
                HStack(spacing: 3) { ForEach(0..<min(count, 3), id: \.self) { _ in Circle().fill(.tint).frame(width: 5, height: 5) } }.frame(height: 5)
            }
            .frame(maxWidth: .infinity).frame(height: 44)
            .contentShape(Rectangle())
        }
        .accessibilityLabel("\(day.formatted(date: .complete, time: .omitted)), \(count) event\(count == 1 ? "" : "s")")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

/// Says plainly whether the calendar is connected, working, or failing.
private struct CalendarStatus: View {
    @ObservedObject var store: MyDayStore
    @Environment(\.openURL) private var openURL

    var body: some View {
        Section {
            if !store.enabledImports.contains(.appleCalendar) {
                Button { Task { await store.setImport(.appleCalendar, enabled: true) } } label: { Label("Connect your calendar", systemImage: "calendar.badge.plus") }
                    .disabled(store.changingImports)
            } else if store.importMessage == nil {
                Label(store.calendarSyncedAt.map { "Calendar synced at \($0.formatted(date: .omitted, time: .shortened))" } ?? "Syncing your calendar…",
                      systemImage: store.calendarSyncedAt == nil ? "arrow.triangle.2.circlepath" : "checkmark.circle")
                    .font(.footnote).foregroundStyle(.secondary)
            }
            if let message = store.importMessage {
                Text(message).font(.footnote).foregroundStyle(.red)
                if [.denied, .writeOnly, .restricted].contains(EKEventStore.authorizationStatus(for: .event)) {
                    Button("Open iPhone Settings") { openURL(URL(string: UIApplication.openSettingsURLString)!) }
                }
            }
        } footer: {
            if !store.enabledImports.contains(.appleCalendar) { Text("Shows your calendar events here, and adds your MyDay events to your calendar.") }
        }
    }
}
