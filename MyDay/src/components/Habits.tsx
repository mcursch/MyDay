import { FormEvent, useEffect, useRef, useState } from "react";
import { amountOn, Habit, HabitFields, HabitsState, icons, progress, starters, units } from "../habits";
import { clock } from "../workouts";
import { dayOffset } from "./Imported";
import Icon from "./Icon";
import { Tree } from "./Scene";

const short = (h: HabitFields) => h.unit === "min" ? "m" : "";
function status(h: Habit) {
  const amount = amountOn(h);
  if (h.unit === "once") return amount >= 1 ? "Done" : "Not yet";
  return h.unit === "min" ? `${amount}${short(h)} / ${h.target}${short(h)}` : `${amount} / ${h.target} ${h.unit}`;
}

function Habits({ state }: { state: HabitsState }) {
  const { habits, timer, error } = state;
  const [editing, setEditing] = useState<Habit | "new" | null>(null);
  const [busy, setBusy] = useState(false);
  const [, tick] = useState(0);
  const timing = !!timer && !!habits?.some(h => h.id === timer.id);
  useEffect(() => {
    if (!timing) return;
    const interval = window.setInterval(() => tick(n => n + 1), 1000);
    return () => window.clearInterval(interval);
  }, [timing]);

  function tap(h: Habit) {
    const amount = amountOn(h);
    if (h.unit === "glasses") void state.setAmount(h, amount + 1);
    else void state.setAmount(h, amount >= h.target ? 0 : h.target);
  }

  const week = Array.from({ length: 7 }, (_, n) => dayOffset(n - 6));
  return (
    <section className="card habits" aria-label="Habits">
      <div className="panel-head"><div><h2>Habits</h2><p>Tap one when it’s done</p></div>
        {!!habits?.length && <div className="week" role="img" aria-label={`Habits done each day, last 7 days: ${week.map(d => habits.filter(h => h.week[d]?.done).length).join(", ")} of ${habits.length}`}>
          {week.map(d => <i key={d} style={{ opacity: .25 + .75 * habits.filter(h => h.week[d]?.done).length / habits.length }} className={habits.some(h => h.week[d]?.done) ? "some" : ""} />)}</div>}
        <button type="button" className="round" aria-label="Add a habit" onClick={() => setEditing("new")}><Icon name="plus" /></button></div>
      {error && <div className="error" role="alert">{error}</div>}
      {habits?.length === 0 && <div className="starter"><p>No habits yet. Start with a few common ones, then change them to suit you.</p>
        <ul>{starters.map(s => <li key={s.title}><Icon name={s.icon} />{s.title}</li>)}</ul>
        <button type="button" className="solid" disabled={busy} onClick={async () => { setBusy(true); await state.add(starters); setBusy(false); }}>{busy ? "Planting…" : "Add these six"}</button></div>}
      <div className="habit-grid">
        {habits?.map(h => {
          const done = progress(h) >= 1, running = timer?.id === h.id;
          return (
            <div key={h.id} className={`habit ${h.icon}${done ? " done-today" : ""}`}>
              <button type="button" className="habit-tap" onClick={() => tap(h)} aria-pressed={h.unit === "glasses" ? undefined : done}
                aria-label={`${h.title}, ${status(h)}. ${h.unit === "glasses" ? "Add a glass" : done ? "Mark not done" : "Mark done"}`} />
              <div className="habit-top"><span className="habit-icon"><Icon name={h.icon} /></span>
                {h.streak > 0 && <span className="streak" title={`${h.streak} day${h.streak === 1 ? "" : "s"} in a row`}><Icon name="flame" />{h.streak}</span>}
                {h.unit === "min" && <button type="button" className="round small" aria-label={running ? `Stop timing ${h.title}` : `Time ${h.title}`} onClick={() => state.toggleTimer(h)}><Icon name={running ? "stop" : "play"} /></button>}</div>
              <div className="habit-foot"><div><strong>{h.title}</strong><span>{running ? `${clock(Math.max(0, Math.floor((Date.now() - timer.start) / 1000)))} running` : status(h)}</span></div>
                <svg className="habit-tree" viewBox="-58 -94 116 102" aria-hidden="true"><ellipse className="mound" cy="1" rx="34" ry="5" /><Tree bloom={progress(h)} /></svg></div>
              <button type="button" className="habit-edit" aria-label={`Edit ${h.title}`} onClick={() => setEditing(h)}><Icon name="more" /></button>
            </div>
          );
        })}
      </div>
      {editing && <HabitDialog key={editing === "new" ? "new" : editing.id} habit={editing === "new" ? null : editing} state={state} onClose={() => setEditing(null)} />}
    </section>
  );
}

function HabitDialog({ habit, state, onClose }: { habit: Habit | null; state: HabitsState; onClose: () => void }) {
  const dialog = useRef<HTMLDialogElement>(null);
  const [fields, setFields] = useState<HabitFields>(habit ? { title: habit.title, icon: habit.icon, unit: habit.unit, target: habit.target } : { title: "", icon: "star", unit: "once", target: 1 });
  const [target, setTarget] = useState(String(fields.target));
  const [amount, setAmount] = useState(String(habit ? amountOn(habit) : 0));
  const [busy, setBusy] = useState(false);
  const [failed, setFailed] = useState(false);
  useEffect(() => { if (!dialog.current?.open) dialog.current?.showModal(); }, []);

  async function finish(work: Promise<boolean>) {
    setBusy(true); setFailed(false);
    if (await work) onClose(); else { setBusy(false); setFailed(true); }
  }
  function submit(event: FormEvent) {
    event.preventDefault();
    const next = { ...fields, title: fields.title.trim(), target: fields.unit === "once" ? 1 : Number(target) };
    void finish(habit ? state.save(habit, next, fields.unit === "once" ? Math.min(1, Number(amount)) : Number(amount)) : state.add([next]));
  }

  return (
    <dialog ref={dialog} className="card habit-dialog" aria-label={habit ? "Edit habit" : "New habit"} onClose={onClose}>
      <h2>{habit ? "Edit habit" : "New habit"}</h2>
      {failed && <div className="error" role="alert">Could not save. Please try again.</div>}
      <form onSubmit={submit} className="add-form">
        <label className="wide">Name<input maxLength={60} pattern=".*\S.*" value={fields.title} onChange={e => setFields({ ...fields, title: e.target.value })} placeholder="Stretch, call home, floss…" required /></label>
        <fieldset className="wide icon-choice"><legend>Icon</legend>{icons.map(i => <button key={i} type="button" className="round" aria-label={i} aria-pressed={fields.icon === i} onClick={() => setFields({ ...fields, icon: i })}><Icon name={i} /></button>)}</fieldset>
        <label>Measured in<select value={fields.unit} onChange={e => setFields({ ...fields, unit: e.target.value as HabitFields["unit"] })}>{Object.entries(units).map(([id, label]) => <option key={id} value={id}>{label}</option>)}</select></label>
        {fields.unit !== "once" && <label>Daily goal<input type="number" min="0.25" max="10000" step="0.25" value={target} onChange={e => setTarget(e.target.value)} required /></label>}
        {habit && fields.unit !== "once" && <label>So far today<input type="number" min="0" max="10000" step="any" value={amount} onChange={e => setAmount(e.target.value)} required /></label>}
        <div className="form-actions"><button type="submit" disabled={busy}>{busy ? "Saving…" : "Save"}</button><button type="button" className="plain-button" onClick={onClose}>Cancel</button>
          {habit && <button type="button" className="plain-button push" disabled={busy} onClick={() => { if (window.confirm(`Delete "${habit.title}" and its history?`)) void finish(state.remove(habit)); }}>Delete</button>}</div>
      </form>
    </dialog>
  );
}

export default Habits;
