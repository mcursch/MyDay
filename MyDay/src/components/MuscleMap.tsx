import { FormEvent, useEffect, useState } from "react";
import { send } from "../api";
import { body, views } from "../figure";
import Maxes from "./Maxes";

type Muscle = { id: string; title: string; level: number | null; rank: string | null; progress: number; best: string | null; best_at: string | null; next: string | null };
type Profile = { bodyweight: number; unit: "lb" | "kg"; standard: "men" | "women" };
export type LiftMax = { id: string; title: string; group: string; bodyweight: boolean; weight: number | null; reps: number | null; unit: "lb" | "kg" | null; one_rep_max: number | null; source: "set" | "log" | null; at: string | null };
export type Report = { maxes: LiftMax[]; profile: Profile | null; ranks: string[]; overall: string | null; muscles: Muscle[]; uncounted: string[] };

// One hue from the color scheme, brighter as you get stronger. Unranked muscles are outlined, not filled.
const isRanked = (level: number | null | undefined): level is number => typeof level === "number";
const shade = (level: number | null | undefined) => isRanked(level) ? `var(--r${level})` : undefined;
const Swatch = ({ level }: { level: number | null }) => <i className={isRanked(level) ? "" : "unranked"} style={{ background: shade(level) }} />;

/** `changed` is anything that changes when workouts do, so ranks follow the log. */
function MuscleMap({ changed, refreshKey }: { changed: unknown; refreshKey: number }) {
  const [report, setReport] = useState<Report | null>(null);
  const [selected, setSelected] = useState<string | null>(null);
  const [editing, setEditing] = useState(false);
  const [error, setError] = useState("");

  useEffect(() => {
    let current = true;
    send("/api/v1/strength").then(async response => {
      if (!response.ok) throw new Error();
      const next = await response.json() as Report;
      if (current) { setReport(next); setError(""); }
    }).catch(() => { if (current) setError("Could not load muscle ranks"); });
    return () => { current = false; };
  }, [changed, refreshKey]);

  if (!report) return error ? <div className="error" role="alert">{error}</div> : null;
  const find = (id: string) => report.muscles.find(m => m.id === id);
  const pick = (id: string) => setSelected(s => s === id ? null : id);

  return (<>
    <section className="card finance muscles" id="max-lifts" aria-label="Max lifts">
      <div className="card-head"><h2>Max lifts</h2></div>
      <Maxes maxes={report.maxes} unit={report.profile?.unit ?? "lb"} onSaved={setReport} />
    </section>
    <section className="card finance muscles" aria-label="Muscle ranks">
      <div className="card-head"><h2>Muscle ranks</h2>{report.overall && <span className="count">Overall: {report.overall}</span>}
        {report.profile && !editing && <button className="plain-button push" onClick={() => setEditing(true)}>{report.profile.bodyweight} {report.profile.unit}</button>}</div>
      {error && <div className="error" role="alert">{error}</div>}
      {(!report.profile || editing) && <ProfileForm profile={report.profile} onCancel={() => setEditing(false)} onSaved={r => { setReport(r); setEditing(false); }} />}
      <div className="muscle-body">
        <div>
          <div className="figures">
            {(["front", "back"] as const).map(view => (
              <figure key={view}>
                <svg viewBox="20 0 160 400" role="img" aria-label={`Muscle ranks, ${view} of body. The list has the same information.`}>
                  {body.map(d => <path key={d} d={d} style={{ fill: "var(--body)" }} />)}
                  {Object.entries(views[view]).map(([id, paths]) => {
                    const muscle = find(id);
                    return <g key={id} className={`muscle${isRanked(muscle?.level) ? "" : " unranked"}${selected === id ? " selected" : ""}`} style={{ fill: shade(muscle?.level) }} onClick={() => pick(id)}>
                      <title>{`${muscle?.title}: ${muscle?.rank ?? "not ranked yet"}`}</title>{paths.map(d => <path key={d} d={d} />)}
                    </g>;
                  })}
                </svg>
                <figcaption>{view === "front" ? "Front" : "Back"}</figcaption>
              </figure>
            ))}
          </div>
          <ul className="legend"><li><Swatch level={null} />Not ranked</li>{report.ranks.map((r, n) => <li key={r}><Swatch level={n} />{r}</li>)}</ul>
        </div>
        <ul className="muscle-list">
          {report.muscles.map(m => (
            <li key={m.id}>
              <button type="button" aria-expanded={selected === m.id} onClick={() => pick(m.id)}>
                <Swatch level={m.level} /><span>{m.title}</span><b>{m.rank ?? "—"}</b>
                <span className="track"><span style={{ width: `${m.progress * 100}%` }} /></span>
              </button>
              {selected === m.id && <p>{m.best ? <>Best: {m.best}{m.best_at && ` (${new Date(m.best_at).toLocaleDateString()})`}<br />{m.next ? `Next: ${m.next}` : "Top rank reached"}</> : "Set a max or log a lift that works this muscle to rank it."}</p>}
            </li>
          ))}
        </ul>
      </div>
      <p className="note">Based on your maxes for your bodyweight, using approximate standards. Enter dumbbell weights per dumbbell.{report.uncounted.length > 0 && ` Not counted: ${report.uncounted.join(", ")}.`}</p>
    </section>
  </>);
}

function ProfileForm({ profile, onCancel, onSaved }: { profile: Profile | null; onCancel: () => void; onSaved: (r: Report) => void }) {
  const [weight, setWeight] = useState(profile ? String(profile.bodyweight) : "");
  const [unit, setUnit] = useState<Profile["unit"]>(profile?.unit ?? "lb");
  const [standard, setStandard] = useState<Profile["standard"] | "">(profile?.standard ?? "");
  const [error, setError] = useState("");

  async function save(event: FormEvent) {
    event.preventDefault();
    try {
      const response = await send("/api/v1/strength/profile", "PUT", { bodyweight: Number(weight), unit, standard });
      if (!response.ok) throw new Error();
      onSaved(await response.json() as Report);
    } catch {
      setError("Could not save. Check your bodyweight and try again.");
    }
  }

  return (
    <form onSubmit={save} className="add-form profile-form">
      {!profile && <p className="wide">Add your bodyweight to rank your lifts.</p>}
      {error && <div className="error wide" role="alert">{error}</div>}
      <label>Bodyweight<input type="number" step="any" min={20} max={1000} value={weight} onChange={e => setWeight(e.target.value)} required /></label>
      <label>Unit<select value={unit} onChange={e => setUnit(e.target.value as Profile["unit"])}><option>lb</option><option>kg</option></select></label>
      <label>Compare with<select value={standard} onChange={e => setStandard(e.target.value as Profile["standard"])} required><option value="" disabled>Choose…</option><option value="men">Men’s standards</option><option value="women">Women’s standards</option></select></label>
      <div className="row"><button type="submit">Save</button>{profile && <button type="button" className="plain-button" onClick={onCancel}>Cancel</button>}</div>
    </form>
  );
}

export default MuscleMap;
