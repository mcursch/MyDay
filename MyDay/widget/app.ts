import { App } from "@modelcontextprotocol/ext-apps";

type Entry = { id: string; kind: "event" | "workout" | "journal"; title: string; details: string; starts_at: string | null; completed: boolean };
type DayResult = { entries: Entry[] };

const app = new App({ name: "MyDay", version: "1.0.0" });
const status = document.getElementById("status")!;
const container = document.getElementById("entries")!;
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

function render(result: { structuredContent?: unknown; content?: { type: string; text?: string }[] }) {
  try {
    const entries = decode(result).entries;
    container.replaceChildren();
    status.textContent = entries.length ? `${entries.length} entries` : "Nothing scheduled yet";
    for (const kind of ["event", "workout", "journal"] as const) {
      const section = document.createElement("section");
      const title = document.createElement("h2");
      title.textContent = ({ event: "Events", workout: "Workouts", journal: "Journal" })[kind];
      section.append(title);
      const filtered = entries.filter(e => e.kind === kind);
      if (!filtered.length) {
        const empty = document.createElement("p"); empty.className = "empty"; empty.textContent = `No ${kind}s yet`;
        section.append(empty);
      }
      for (const entry of filtered) {
        const row = document.createElement("article");
        const name = document.createElement("strong"); name.textContent = entry.title;
        row.append(name);
        if (entry.starts_at) {
          const when = document.createElement("time");
          when.dateTime = entry.starts_at;
          when.textContent = new Date(entry.starts_at).toLocaleString();
          row.append(when);
        }
        if (entry.details) {
          const details = document.createElement("p"); details.textContent = entry.details;
          row.append(details);
        }
        if (entry.completed) {
          const done = document.createElement("span"); done.className = "done"; done.textContent = "Completed";
          row.append(done);
        }
        section.append(row);
      }
      container.append(section);
    }
  } catch (error) {
    status.textContent = error instanceof Error ? error.message : "Could not load MyDay";
  }
}

app.ontoolresult = render;
refresh.addEventListener("click", async () => {
  refresh.disabled = true;
  status.textContent = "Refreshing…";
  try { render(await app.callServerTool({ name: "show_myday", arguments: {} })); }
  catch { status.textContent = "Could not refresh MyDay"; }
  finally { refresh.disabled = false; }
});

void app.connect().then(async () => {
  // The host normally supplies the first tool result. Explicit refresh also
  // covers hosts that preload the view before calling the tool.
  try { render(await app.callServerTool({ name: "show_myday", arguments: {} })); }
  catch { status.textContent = "Could not load MyDay"; }
}).catch(() => { status.textContent = "Could not connect to Claude"; });
