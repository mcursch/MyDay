import { FormEvent, useEffect, useRef, useState } from "react";
import { send } from "../api";
import { Exercise, ExerciseType, lastTime, library, summary, typeOf, Unit } from "../workouts";

export type Workout = { id: string; title: string; details: string; starts_at: string | null; exercises?: Exercise[] };
type DraftSet = { reps: string; weight: string; minutes: string; seconds: string; distance: string };
type Draft = { key: number; name: string; type: ExerciseType; unit: Unit; sets: DraftSet[] };

const blank: DraftSet = { reps: "", weight: "", minutes: "", seconds: "", distance: "" };
const text = (n: number | null) => n === null ? "" : String(n);
const number = (s: string) => s.trim() === "" ? null : Number(s);
let nextKey = 0;

function toDraft(e: Exercise): Draft {
  return { key: nextKey++, name: e.name, type: e.type, unit: e.unit, sets: e.sets.map(s => ({
    reps: text(s.reps), weight: text(s.weight), distance: text(s.distance),
    minutes: s.seconds === null ? "" : String(Math.floor(s.seconds / 60)), seconds: s.seconds === null ? "" : String(s.seconds % 60),
  })) };
}

function localInput(date: Date) {
  return new Date(date.getTime() - date.getTimezoneOffset() * 60_000).toISOString().slice(0, 16);
}

const saved = (key: string, fallback: Unit) => (localStorage.getItem(key) as Unit | null) ?? fallback;
const defaultUnit = (type: ExerciseType) => type === "cardio" ? saved("myday_distance", "mi") : saved("myday_weight", "lb");

function WorkoutForm({ workout, history, onClose, onSaved }: { workout: Workout | null; history: Workout[]; onClose: () => void; onSaved: () => void }) {
  const [title, setTitle] = useState(workout?.title ?? "");
  const [when, setWhen] = useState(localInput(workout?.starts_at ? new Date(workout.starts_at) : new Date()));
  const [notes, setNotes] = useState(workout?.details ?? "");
  const [items, setItems] = useState<Draft[]>(() => workout?.exercises?.map(toDraft) ?? []);
  const [error, setError] = useState("");
  const [busy, setBusy] = useState(false);
  const section = useRef<HTMLElement>(null);

  useEffect(() => { section.current?.scrollIntoView({ behavior: "smooth", block: "start" }); }, []);

  const change = (key: number, patch: Partial<Draft>) => setItems(all => all.map(i => i.key === key ? { ...i, ...patch } : i));
  const changeSet = (item: Draft, index: number, patch: Partial<DraftSet>) => change(item.key, { sets: item.sets.map((s, n) => n === index ? { ...s, ...patch } : s) });
  const setType = (item: Draft, type: ExerciseType) => change(item.key, { type, unit: (type === "cardio") === (item.type === "cardio") ? item.unit : defaultUnit(type) });

  function rename(item: Draft, name: string) {
    const type = typeOf(name) ?? lastTime(name, history)?.type;
    change(item.key, { name });
    if (type && type !== item.type) setItems(all => all.map(i => i.key === item.key ? { ...i, type, unit: defaultUnit(type) } : i));
  }

  function setUnit(item: Draft, unit: Unit) {
    localStorage.setItem(item.type === "cardio" ? "myday_distance" : "myday_weight", unit);
    change(item.key, { unit });
  }

  async function save(event: FormEvent) {
    event.preventDefault();
    const exercises = items.map(i => ({ name: i.name.trim(), type: i.type, unit: i.unit, sets: i.sets.map(s => ({
      reps: i.type === "strength" ? number(s.reps) : null,
      weight: i.type === "cardio" ? null : number(s.weight),
      seconds: i.type === "strength" ? null : (number(s.minutes) ?? 0) * 60 + (number(s.seconds) ?? 0),
      distance: i.type === "cardio" ? number(s.distance) : null,
    })) }));
    const untimed = exercises.find(e => e.type !== "strength" && e.sets.some(s => !s.seconds));
    if (untimed) { setError(`Enter a time for every set of ${untimed.name}`); return; }
    setBusy(true);
    try {
      const body = { title: title.trim() || "Workout", details: notes.trim(), starts_at: new Date(when).toISOString(), exercises };
      const response = workout ? await send(`/api/v1/entries/${workout.id}`, "PATCH", body) : await send("/api/v1/entries", "POST", { ...body, kind: "workout" });
      if (!response.ok) throw new Error();
      onSaved();
    } catch {
      setError("Could not save the workout. Your entries are still here; try again.");
      setBusy(false);
    }
  }

  const field = (label: string, value: string, set: (v: string) => void, props: object) =>
    <label>{label}<input type="number" inputMode="decimal" aria-label={label} value={value} onChange={e => set(e.target.value)} {...props} /></label>;

  return (
    <section ref={section} className="card finance workout-form" aria-label={workout ? "Edit workout" : "Log workout"}>
      <div className="card-head"><h2>{workout ? "Edit workout" : "Log workout"}</h2><button type="button" className="plain-button push" onClick={onClose}>Cancel</button></div>
      {error && <div className="error" role="alert">{error}</div>}
      <form onSubmit={save} className="add-form">
        <label>Name<input maxLength={200} value={title} onChange={e => setTitle(e.target.value)} placeholder="Push day, leg day, morning run…" /></label>
        <label>When<input type="datetime-local" value={when} onChange={e => setWhen(e.target.value)} required /></label>
        <datalist id="exercise-names">{library.flatMap(g => g.names.map(n => <option key={n} value={n}>{g.group}</option>))}</datalist>
        {items.map(item => {
          const previous = item.name.trim() ? lastTime(item.name, history, workout?.id) : undefined;
          return (
            <fieldset className="exercise wide" key={item.key}>
              <div className="exercise-head">
                <input list="exercise-names" aria-label="Exercise" placeholder="Choose or type an exercise" maxLength={100} pattern=".*\S.*" value={item.name} onChange={e => rename(item, e.target.value)} required />
                <select aria-label="Exercise type" value={item.type} onChange={e => setType(item, e.target.value as ExerciseType)}><option value="strength">Reps</option><option value="timed">Timed</option><option value="cardio">Cardio</option></select>
                <select aria-label="Unit" value={item.unit} onChange={e => setUnit(item, e.target.value as Unit)}>{(item.type === "cardio" ? ["mi", "km"] : ["lb", "kg"]).map(u => <option key={u}>{u}</option>)}</select>
                <button type="button" className="plain-button" aria-label={`Remove ${item.name || "exercise"}`} onClick={() => setItems(all => all.filter(i => i.key !== item.key))}>Remove</button>
              </div>
              {previous && <p className="previous">Last time: {summary(previous)} <button type="button" className="plain-button" onClick={() => { const d = toDraft(previous); change(item.key, { type: d.type, unit: d.unit, sets: d.sets }); }}>Use these</button></p>}
              {item.sets.map((set, n) => (
                <div className="set" key={n}>
                  <span>Set {n + 1}</span>
                  {item.type === "strength" && field("Reps", set.reps, v => changeSet(item, n, { reps: v }), { min: 1, max: 1000, step: 1, required: true })}
                  {item.type !== "strength" && field("Min", set.minutes, v => changeSet(item, n, { minutes: v }), { min: 0, max: 2879, step: 1 })}
                  {item.type !== "strength" && field("Sec", set.seconds, v => changeSet(item, n, { seconds: v }), { min: 0, max: 59, step: 1 })}
                  {item.type !== "cardio" && field(`Weight (${item.unit})`, set.weight, v => changeSet(item, n, { weight: v }), { min: 0, max: 5000, step: "any" })}
                  {item.type === "cardio" && field(`Distance (${item.unit})`, set.distance, v => changeSet(item, n, { distance: v }), { min: 0.01, max: 1000, step: "any" })}
                  <button type="button" className="plain-button" aria-label={`Remove set ${n + 1}`} disabled={item.sets.length === 1} onClick={() => change(item.key, { sets: item.sets.filter((_, i) => i !== n) })}>×</button>
                </div>
              ))}
              <button type="button" className="plain-button" disabled={item.sets.length >= 50} onClick={() => change(item.key, { sets: [...item.sets, { ...item.sets[item.sets.length - 1] }] })}>+ Add set</button>
            </fieldset>
          );
        })}
        <button type="button" className="plain-button wide" disabled={items.length >= 50} onClick={() => setItems(all => [...all, { key: nextKey++, name: "", type: "strength", unit: defaultUnit("strength"), sets: [{ ...blank }] }])}>+ Add exercise</button>
        <label className="wide">Notes<textarea maxLength={10000} rows={2} value={notes} onChange={e => setNotes(e.target.value)} placeholder="How did it feel?" /></label>
        <button type="submit" disabled={busy}>{busy ? "Saving…" : "Save workout"}</button>
      </form>
    </section>
  );
}

export default WorkoutForm;
