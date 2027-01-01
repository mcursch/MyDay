import { send } from "../api";

export type ImportedItem = {
  source: string; external_id: string; kind: string; title: string; detail: string;
  day: string; starts_at: string | null; ends_at: string | null; all_day: boolean; data: Record<string, number>;
};

export const dayOffset = (offset: number) => {
  const d = new Date();
  d.setDate(d.getDate() + offset);
  return `${d.getFullYear()}-${String(d.getMonth() + 1).padStart(2, "0")}-${String(d.getDate()).padStart(2, "0")}`;
};

export async function loadImports(): Promise<ImportedItem[]> {
  const response = await send(`/api/v1/imports?first_day=${dayOffset(-30)}&last_day=${dayOffset(365)}`);
  if (!response.ok) throw new Error("Could not load connected apps");
  return await response.json() as ImportedItem[];
}

/** Newest first, except events, which their panel sorts itself. */
export function importsFor(kind: string, items: ImportedItem[]) {
  const matching = items.filter(i => i.kind === kind);
  return kind === "event" ? matching : matching.reverse();
}

export function HealthLine({ items }: { items: ImportedItem[] }) {
  const latest = items.filter(i => i.kind === "health").pop();
  if (!latest) return null;
  const { sleep, steps, kcal, rhr, hrv, readiness, sleep_score } = latest.data;
  const facts = [
    readiness !== undefined && `${readiness} readiness`,
    sleep_score !== undefined && `${sleep_score} sleep score`,
    sleep !== undefined && `${Math.floor(sleep / 60)}h ${Math.floor(sleep % 60)}m sleep`,
    steps !== undefined && `${Math.round(steps).toLocaleString()} steps`,
    kcal !== undefined && `${Math.round(kcal)} kcal active`,
    rhr !== undefined && `${Math.round(rhr)} bpm resting`,
    hrv !== undefined && `${Math.round(hrv)} ms HRV`,
  ].filter(Boolean);
  return <div className="entry"><strong>Health · {new Date(`${latest.day}T00:00:00`).toLocaleDateString(undefined, { dateStyle: "medium" })}</strong><p>{facts.join(" · ")}</p></div>;
}

export function ImportedRow({ item }: { item: ImportedItem }) {
  const facts = [item.data.minutes !== undefined && `${Math.round(item.data.minutes)} min`, item.data.kcal !== undefined && `${Math.round(item.data.kcal)} kcal`, item.detail].filter(Boolean);
  const start = item.starts_at && new Date(item.starts_at);
  const last = start && item.all_day && item.ends_at ? new Date(Math.max(start.getTime(), new Date(item.ends_at).getTime() - 1000)).toLocaleDateString() : null;
  return <div className="entry"><strong>{item.title}</strong>
    {start && <time dateTime={item.starts_at!}>{item.all_day ? last && last !== start.toLocaleDateString() ? `${start.toLocaleDateString()} – ${last}` : `${start.toLocaleDateString()} · All day` : start.toLocaleString()}</time>}
    {facts.length > 0 && <p>{facts.join(" · ")}</p>}</div>;
}
