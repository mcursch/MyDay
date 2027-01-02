import { amountOn, HabitsState, progress, starters } from "../habits";
import Icon from "./Icon";

/** A big glass for the first habit measured in glasses. */
function Water({ state }: { state: HabitsState }) {
  if (!state.habits) return null;
  const habit = state.habits.find(h => h.unit === "glasses");
  const amount = habit ? amountOn(habit) : 0;
  const level = 268 - 226 * (habit ? progress(habit) : 0);
  return (
    <section className="card water" aria-label="Water">
      <div className="panel-head"><div><h2>{habit?.title ?? "Drink water"}</h2><p>{habit ? <><b>{amount} of {habit.target}</b> glasses</> : "Not tracked yet"}</p></div></div>
      <svg className="glass" viewBox="0 0 240 290" role="img" aria-label={habit ? `${amount} of ${habit.target} glasses` : "Empty glass"}>
        <defs><clipPath id="in-glass"><path d="M22 20h196l-24 240q-1 10-12 10H58q-11 0-12-10Z" /></clipPath></defs>
        <path className="glass-back" d="M16 14h208l-25 248q-2 16-17 16H58q-15 0-17-16Z" />
        <g clipPath="url(#in-glass)"><g className="pour" style={{ transform: `translateY(${level}px)` }}>
          <path className="wave back" d="M-240 6q30-12 60 0t60 0 60 0 60 0 60 0 60 0 60 0 60 0v290h-480Z" /><path className="wave" d="M-240 8q30 12 60 0t60 0 60 0 60 0 60 0 60 0 60 0 60 0v290h-480Z" /></g></g>
        <ellipse className="rim" cx="120" cy="14" rx="104" ry="6" /><path className="shine" d="M40 44l16 176M200 44l-5 50" />
      </svg>
      {habit ? <div className="pour-row"><button type="button" className="solid" onClick={() => void state.setAmount(habit, amount + 1)}><Icon name="plus" />Pour a glass</button>
        <button type="button" className="round" aria-label="Take one glass back" disabled={amount === 0} onClick={() => void state.setAmount(habit, amount - 1)}><Icon name="minus" /></button></div>
        : <div className="pour-row"><button type="button" className="solid" onClick={() => void state.add([starters[0]])}>Track water</button></div>}
    </section>
  );
}

export default Water;
