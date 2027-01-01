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

    var isToday: Bool {
        switch self {
        case .entry(let entry): entry.date.map { Calendar.current.isDateInToday($0) } ?? false
        case .calendar(let item): item.day == Expense.day(from: .now)
        }
    }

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

    var body: some View {
        let events = store.events
        let upcoming = events.filter(\.isUpcoming), undated = events.filter { $0.date == nil }
        let past = Array(events.filter { $0.date != nil && !$0.isUpcoming }.reversed())
        List {
            CalendarStatus(store: store)
            if store.showingCachedData { Label("Showing last synced entries", systemImage: "wifi.slash").font(.footnote).foregroundStyle(.orange) }
            if let error = store.errorMessage { Text(error).foregroundStyle(.red) }
            if events.isEmpty { ContentUnavailableView("No events", systemImage: "calendar", description: Text("Tap + to add your first one.")) }
            section("Upcoming", upcoming)
            section("No date (not in your calendar)", undated)
            section("Past", past)
        }
        .navigationTitle("Events")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button { showingAdd = true } label: { Image(systemName: "plus") }.accessibilityLabel("Add event")
            }
        }
        .sheet(isPresented: $showingAdd) { AddEntrySheet(store: store, initialKind: .event) }
        .refreshable { await store.refresh() }
    }

    @ViewBuilder private func section(_ title: String, _ items: [EventItem]) -> some View {
        if !items.isEmpty { Section(title) { ForEach(items) { EventRow(store: store, item: $0) } } }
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
