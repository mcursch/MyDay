import { FormEvent, useRef, useState } from "react";
import { send } from "../api";
import type { LiftMax, Report } from "./MuscleMap";

export function describeMax(m: LiftMax) {
  if (m.bodyweight) return `${m.reps} rep${m.reps === 1 ? "" : "s"}${m.weight ? ` with ${m.weight} ${m.unit} added` : ""}`;
  return m.reps === 1 ? `${m.one_rep_max} ${m.unit}` : `about ${m.one_rep_max} ${m.unit} (${m.weight} × ${m.reps})`;
}

function Maxes({ maxes, unit: preferred, onSaved }: { maxes: LiftMax[]; unit: "lb" | "kg"; onSaved: (r: Report) => void }) {
  const [lift, setLift] = useState("");
  const [weight, setWeight] = useState("");
  const [reps, setReps] = useState("");
  const [unit, setUnit] = useState(preferred);
  const [error, setError] = useState("");
  const form = useRef<HTMLFormElement>(null);
  const chosen = maxes.find(m => m.id === lift);
  const groups = [...new Set(maxes.map(m => m.group))];

  function choose(id: string) {
    const m = maxes.find(x => x.id === id);
    setLift(id); setError("");
    setWeight(String((m?.bodyweight ? m.weight : m?.one_rep_max) ?? "")); setReps(String(m?.bodyweight && m.reps || ""));
    setUnit(m?.unit ?? preferred);
  }

  async function change(id: string, method: "PUT" | "DELETE", body?: object) {
    try {
      const response = await send(`/api/v1/strength/maxes/${encodeURIComponent(id)}`, method, body);
      if (!response.ok) throw new Error();
      onSaved(await response.json() as Report);
      setLift(""); setError("");
    } catch {
      setError("Could not save your max. Check the numbers and try again.");
    }
  }

  function save(event: FormEvent) {
    event.preventDefault();
    void change(lift, "PUT", { weight: weight ? Number(weight) : null, reps: chosen?.bodyweight ? Number(reps) : 1, unit });
  }

  return (
    <div className="maxes">
      <h3>Your maxes</h3>
      <p>Set what you can lift now. A later workout that beats it becomes your new max.</p>
      {error && <div className="error" role="alert">{error}</div>}
      <form ref={form} onSubmit={save} className="add-form">
        <label>Exercise<select value={lift} onChange={e => choose(e.target.value)} required><option value="" disabled>Choose…</option>{groups.map(g => <optgroup label={g} key={g}>{maxes.filter(m => m.group === g).map(m => <option value={m.id} key={m.id}>{m.title}</option>)}</optgroup>)}</select></label>
        {chosen?.bodyweight && <label>Most reps in a row<input type="number" min={1} max={1000} step={1} value={reps} onChange={e => setReps(e.target.value)} required /></label>}
        <label>{chosen?.bodyweight ? "Added weight (optional)" : "One-rep max"}<input type="number" min={0.5} max={5000} step="any" value={weight} onChange={e => setWeight(e.target.value)} required={!chosen?.bodyweight} /></label>
        <label>Unit<select value={unit} onChange={e => setUnit(e.target.value as "lb" | "kg")}><option>lb</option><option>kg</option></select></label>
        <button type="submit">Save max</button>
      </form>
      <ul>{maxes.filter(m => m.source).map(m => (
        <li key={m.id}><span><b>{m.title}</b> {describeMax(m)}<small>{m.source === "set" ? "Set by you" : "From a workout"}{m.at && ` · ${new Date(m.at).toLocaleDateString()}`}</small></span>
          <button type="button" className="plain-button" aria-label={`Change ${m.title} max`} onClick={() => { choose(m.id); form.current?.scrollIntoView({ behavior: "smooth", block: "center" }); }}>Change</button></li>
      ))}</ul>
      {chosen?.source === "set" && <button type="button" className="plain-button" onClick={() => void change(lift, "DELETE")}>Use my logged {chosen.title.toLowerCase()} instead</button>}
    </div>
  );
}

export default Maxes;
