import { ReactNode, useState } from "react";

/** One event from MyDay or a calendar. `series` is shared by the occurrences of a repeating event. */
export type EventRow = { key: string; start: Date | null; end: Date | null; series: string | null; node: ReactNode };

const midnight = (d: Date) => new Date(d.getFullYear(), d.getMonth(), d.getDate());
const addDays = (d: Date, n: number) => new Date(d.getFullYear(), d.getMonth(), d.getDate() + n);
const weekInfo = new Intl.Locale(navigator.language) as Intl.Locale & { weekInfo?: { firstDay: number }; getWeekInfo?: () => { firstDay: number } };
const firstWeekday = (weekInfo.getWeekInfo?.() ?? weekInfo.weekInfo)?.firstDay ?? 7;

/** Every day the event touches. Ending at midnight does not touch the next day. */
function daysOf({ start, end }: EventRow) {
  if (!start) return [];
  const last = midnight(new Date(Math.max(start.getTime(), (end ?? start).getTime() - 1000)));
  const days: Date[] = [];
  for (let day = midnight(start); day <= last && days.length <= 366; day = addDays(day, 1)) days.push(day);
  return days;
}

function EventsPanel({ rows }: { rows: EventRow[] }) {
  const today = midnight(new Date());
  const [month, setMonth] = useState(() => new Date(today.getFullYear(), today.getMonth(), 1));
  const [selected, setSelected] = useState<number | null>(null);
  const [all, setAll] = useState(false);

  const events = [...rows].sort((a, b) => (a.start?.getTime() ?? Infinity) - (b.start?.getTime() ?? Infinity) || a.key.localeCompare(b.key));
  const byDay = new Map<number, EventRow[]>();
  for (const e of events) for (const day of daysOf(e)) byDay.set(day.getTime(), [...byDay.get(day.getTime()) ?? [], e]);
  const isUpcoming = (e: EventRow) => daysOf(e).some(d => d >= today);
  const soon = addDays(today, 31);
  const upcoming = events.filter(isUpcoming);

  // Beyond the next month, a repeating event is listed once; the calendar shows every occurrence.
  const seen = new Set<string>();
  const shortened = upcoming.filter(e => {
    const first = !e.series || !seen.has(e.series);
    if (e.series) seen.add(e.series);
    return first || e.start! < soon;
  });

  const blanks = (month.getDay() - firstWeekday % 7 + 7) % 7;
  const count = new Date(month.getFullYear(), month.getMonth() + 1, 0).getDate();
  const move = (offset: number) => { setMonth(new Date(month.getFullYear(), month.getMonth() + offset, 1)); setSelected(null); };
  const list = (title: string, items: EventRow[], empty?: string) => (items.length > 0 || empty) && <section key={title}><h3>{title}</h3>{items.length ? items.map(e => <div key={e.key}>{e.node}</div>) : <p className="empty">{empty}</p>}</section>;

  return (
    <div className="events-panel">
      <div className="month-head"><strong aria-live="polite">{month.toLocaleDateString(undefined, { month: "long", year: "numeric" })}</strong>
        {(month.getMonth() !== today.getMonth() || month.getFullYear() !== today.getFullYear()) && <button type="button" className="plain-button" onClick={() => { setMonth(new Date(today.getFullYear(), today.getMonth(), 1)); setSelected(null); }}>Today</button>}
        <button type="button" className="plain-button" aria-label="Previous month" onClick={() => move(-1)}>‹</button>
        <button type="button" className="plain-button" aria-label="Next month" onClick={() => move(1)}>›</button></div>
      <div className="month">
        {Array.from({ length: 7 }, (_, n) => <span className="weekday" aria-hidden="true" key={n}>{new Date(2023, 0, 1 + (firstWeekday + n) % 7).toLocaleDateString(undefined, { weekday: "narrow" })}</span>)}
        {Array.from({ length: blanks }, (_, n) => <span key={`blank${n}`} />)}
        {Array.from({ length: count }, (_, n) => {
          const day = addDays(month, n), time = day.getTime(), found = byDay.get(time)?.length ?? 0;
          return <button type="button" key={time} className={time === today.getTime() ? "day today" : "day"} aria-pressed={selected === time} aria-label={`${day.toLocaleDateString(undefined, { dateStyle: "full" })}, ${found} event${found === 1 ? "" : "s"}`}
            onClick={() => { setSelected(selected === time ? null : time); setAll(false); }}><span>{n + 1}</span><i>{"•".repeat(Math.min(found, 3))}</i></button>;
        })}
      </div>
      {selected !== null ? list(new Date(selected).toLocaleDateString(undefined, { weekday: "long", month: "long", day: "numeric" }), byDay.get(selected) ?? [], "No events")
        : all ? <>{list("Upcoming", shortened)}{list("No date (not in your calendar)", events.filter(e => !e.start))}{list("Past", events.filter(e => e.start && !isUpcoming(e)).reverse())}{events.length === 0 && <p className="empty">No events yet.</p>}</>
        : list("Next 30 days", upcoming.filter(e => e.start! < soon), "Nothing coming up")}
      <button type="button" className="plain-button" onClick={() => { setAll(selected !== null ? false : !all); setSelected(null); }}>{selected !== null || all ? "Show next 30 days" : "Show all events"}</button>
    </div>
  );
}

export default EventsPanel;
