import { App } from "@modelcontextprotocol/ext-apps";

type Entry = { id: string; kind: "event" | "workout" | "journal"; title: string; details: string; starts_at: string | null; created_at: string; completed: boolean };
type DayResult = { entries: Entry[] };

const app = new App({ name: "MyDay", version: "1.0.0" });
const status = document.getElementById("status")!;
const dateLabel = document.getElementById("date")!;
const clock = document.getElementById("clock")!;
const zone = document.getElementById("zone")!;
let entries: Entry[] | null = null;
const refresh = document.getElementById("refresh") as HTMLButtonElement;

function decode(result: { structuredContent?: unknown; content?: { type: string; text?: string }[] }): DayResult {
  const structured = result.structuredContent as DayResult | undefined;
  if (structured && Array.isArray(structured.entries)) return structured;
  const text = result.content?.find(item => item.type === "text")?.text;
  if (!text) throw new Error("No MyDay data returned");
  const parsed: unknown = JSON.parse(text);
  if (!parsed || typeof parsed !== "object" || !Array.isArray((parsed as DayResult).entries)) throw new Error("Unexpected MyDay response");
  return parsed as DayResult;
}

const time = (d: Date) => d.toLocaleTimeString([], { hour: "numeric", minute: "2-digit" });

function fill(id: string, rows: { title: string; note: string }[], empty: string, limit: number) {
  const box = document.getElementById(id)!;
  const message = (text: string) => { const p = document.createElement("p"); p.className = "muted"; p.textContent = text; return p; };
  if (!rows.length) { box.replaceChildren(message(empty)); return; }
  const list = document.createElement("ul");
  for (const { title, note } of rows.slice(0, limit)) {
    const row = document.createElement("li");
    const name = document.createElement("strong"); name.textContent = title;
    const detail = document.createElement("span"); detail.textContent = note;
    row.append(name, detail);
    list.append(row);
  }
  box.replaceChildren(list, ...(rows.length > limit ? [message(`+${rows.length - limit} more`)] : []));
}

/** Today: what is on or logged today. Events: what comes after today. */
function draw() {
  if (!entries) return;
  const now = new Date();
  const tomorrow = new Date(now.getFullYear(), now.getMonth(), now.getDate() + 1);
  const dated = entries
    // An event without a date is not on any day; a workout or note without one happened when it was added.
    .flatMap(e => e.starts_at || e.kind !== "event" ? [{ ...e, at: new Date(e.starts_at ?? e.created_at) }] : [])
    .sort((a, b) => a.at.getTime() - b.at.getTime());
  const kinds = { event: "", workout: "Workout · ", journal: "Journal · " };
  fill("today-items", dated.filter(e => e.at.toDateString() === now.toDateString()).map(e => ({ title: e.title, note: kinds[e.kind] + time(e.at) + (e.completed ? " · Done" : "") })), "Nothing today yet", 2);
  fill("event-items", dated.filter(e => e.kind === "event" && e.at >= tomorrow).map(e => ({ title: e.title, note: `${e.at.toLocaleDateString([], { weekday: "short", month: "short", day: "numeric", ...(e.at.getTime() - now.getTime() > 300 * 86400000 && { year: "numeric" }) })}, ${time(e.at)}` })), "Nothing coming up", 3);
}

let shownDay = "";
function tick() {
  const now = new Date();
  clock.textContent = time(now);
  if (shownDay === now.toDateString()) return;
  shownDay = now.toDateString();
  dateLabel.textContent = now.toLocaleDateString([], { weekday: "short", month: "short", day: "numeric" });
  zone.textContent = Intl.DateTimeFormat().resolvedOptions().timeZone.replace(/_/g, " ");
  draw();
}
tick();
setInterval(tick, 1000);

function fail(message: string) {
  status.textContent = message;
  if (!entries) for (const id of ["today-items", "event-items"]) fill(id, [], "Not available", 0);
}

function render(result: { structuredContent?: unknown; content?: { type: string; text?: string }[] }) {
  try {
    entries = decode(result).entries;
    draw();
    status.textContent = `Updated ${time(new Date())}`;
  } catch {
    fail("Could not read MyDay data");
  }
}

app.ontoolresult = render;
refresh.addEventListener("click", async () => {
  refresh.disabled = true;
  status.textContent = "Refreshing…";
  try { render(await app.callServerTool({ name: "show_myday", arguments: {} })); }
  catch { fail("Could not refresh MyDay"); }
  finally { refresh.disabled = false; }
});

void app.connect().then(async () => {
  // The host normally supplies the first tool result. Explicit refresh also
  // covers hosts that preload the view before calling the tool.
  try { render(await app.callServerTool({ name: "show_myday", arguments: {} })); }
  catch { fail("Could not load MyDay"); }
}).catch(() => { fail("Could not connect to Claude"); });
