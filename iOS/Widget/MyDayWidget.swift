import MyDayCore
import SwiftUI
import WidgetKit

@main
struct MyDayWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "MyDayQuarters", provider: Provider()) { entry in
            QuartersView(entry: entry)
                .containerBackground(Color(.systemBackground), for: .widget)
        }
        .configurationDisplayName("MyDay")
        .description("Your spending, today, what is next, and the time.")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
    }
}

struct DayEntry: TimelineEntry {
    let date: Date
    /// Nil until the app has synced.
    let snapshot: WidgetSnapshot?
}

private struct Provider: TimelineProvider {
    func placeholder(in context: Context) -> DayEntry { sample }

    func getSnapshot(in context: Context, completion: @escaping (DayEntry) -> Void) {
        completion(context.isPreview ? sample : DayEntry(date: .now, snapshot: WidgetShelf.read()))
    }

    /// The app reloads the widget when something changes. Until then these entries carry it forward.
    func getTimeline(in context: Context, completion: @escaping (Timeline<DayEntry>) -> Void) {
        let now = Date.now, snapshot = WidgetShelf.read()
        let moments = [now] + (snapshot?.changes(after: now, days: 3).prefix(40) ?? [])
        completion(Timeline(entries: moments.map { DayEntry(date: $0, snapshot: snapshot) }, policy: .after(now.addingTimeInterval(6 * 3600))))
    }

    /// Made-up data for the widget gallery.
    private var sample: DayEntry {
        let today = Calendar.current.startOfDay(for: .now)
        let events = [("Dentist", 33.0), ("Dinner with friends", 67.0), ("Flight", 128.0)].map { WidgetSnapshot.Event(title: $0.0, start: today.addingTimeInterval($0.1 * 3600)) }
        return DayEntry(date: .now, snapshot: WidgetSnapshot(theme: "green", expenses: [], events: events, workouts: [.now], notes: []))
    }
}

private struct QuartersView: View {
    let entry: DayEntry
    @Environment(\.widgetFamily) private var family

    private var small: Bool { family == .systemSmall }
    private var large: Bool { family == .systemLarge }
    private var tint: Color { (entry.snapshot.flatMap { Theme(rawValue: $0.theme) } ?? .green).tint }
    private var gap: CGFloat { small ? 6 : 12 }

    var body: some View {
        VStack(spacing: gap) {
            HStack(spacing: gap) {
                quarter("finance") { finance }
                Divider()
                quarter("today") { today }
            }
            Divider()
            HStack(spacing: gap) {
                quarter("events") { events }
                Divider()
                quarter("today") { time }
            }
        }
    }

    /// Each quarter opens its own tab. iOS ignores links in the small size, which opens Today.
    private func quarter(_ tab: String, @ViewBuilder _ content: () -> some View) -> some View {
        Link(destination: URL(string: "myday://\(tab)")!) {
            VStack(alignment: .leading, spacing: large ? 4 : 1, content: content)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .contentShape(Rectangle())
        }
    }

    private func heading(_ title: String) -> some View {
        Text(title).font(large ? .subheadline.weight(.semibold) : .caption2.weight(.semibold)).foregroundStyle(tint).lineLimit(1).widgetAccentable()
    }

    private func note(_ text: String, lines: Int = 1) -> some View {
        Text(text).font(large ? .footnote : .caption2).foregroundStyle(.secondary).lineLimit(lines).minimumScaleFactor(0.8)
    }

    private func big(_ text: Text) -> some View {
        text.font(.system(size: small ? 20 : large ? 34 : 26, weight: .bold, design: .rounded)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.5)
    }

    @ViewBuilder private var finance: some View {
        heading("Finance")
        if let snapshot = entry.snapshot {
            let cents = snapshot.spent(in: entry.date)
            // The small size has no room for cents.
            big(Text(small ? (Decimal(cents) / 100).formatted(.currency(code: "USD").precision(.fractionLength(0))) : Expense.currency(cents))).privacySensitive()
            note("spent in \(entry.date.formatted(.dateTime.month(small ? .abbreviated : .wide)))")
        } else {
            note("Open MyDay to load", lines: 2)
        }
    }

    @ViewBuilder private var today: some View {
        heading(entry.date.formatted(.dateTime.weekday(small ? .abbreviated : .wide)))
        big(Text(entry.date, format: small ? .dateTime.day() : .dateTime.month(.abbreviated).day()))
        if let snapshot = entry.snapshot { note(snapshot.summary(of: entry.date) ?? "Nothing yet", lines: large ? 2 : 1) }
    }

    @ViewBuilder private var events: some View {
        let all = entry.snapshot?.upcoming(at: entry.date) ?? []
        if !small || all.isEmpty { heading("Events") }
        if entry.snapshot == nil { note("Open MyDay to load", lines: 2) } else if all.isEmpty { note("Nothing coming up", lines: 2) }
        ForEach(Array(all.prefix(large ? 3 : 1).enumerated()), id: \.offset) { _, event in
            VStack(alignment: .leading, spacing: 0) {
                Text(event.title).font(large ? .subheadline.weight(.semibold) : .caption.weight(.semibold)).lineLimit(small ? 2 : 1)
                note(when(event))
            }
            .privacySensitive()
        }
        if all.count > 3, large { note("+\(all.count - 3) more") }
    }

    @ViewBuilder private var time: some View {
        heading("Time")
        big(Text(.currentDate, format: .dateTime.hour().minute()))
        if !small { note(TimeZone.current.identifier.split(separator: "/").last.map { $0.replacingOccurrences(of: "_", with: " ") } ?? "") }
    }

    private func when(_ event: WidgetSnapshot.Event) -> String {
        let calendar = Calendar.current, now = entry.date
        if event.start <= now { return event.allDay ? "Today" : "Now" }
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: now), to: calendar.startOfDay(for: event.start)).day ?? 0
        let hour = event.start.formatted(date: .omitted, time: .shortened)
        if days == 0 { return hour }
        let day = days == 1 && !small ? "Tomorrow" : event.start.formatted(days < 7 ? .dateTime.weekday(.abbreviated) : .dateTime.month(.abbreviated).day())
        return event.allDay || small ? day : "\(day), \(hour)"
    }
}
