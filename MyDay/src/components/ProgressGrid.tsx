import { HabitsState } from "../habits";
import { dayOffset } from "./Imported";

const WEEKS = 53, STEP = 14, TOP = 16;
/** 0 for nothing, then a third at a time up to 3, and 4 only when every habit is done. */
const stage = (done: number, total: number) => total < 1 || done < 1 ? 0 : done >= total ? 4 : 1 + Math.floor(done * 3 / total);

/** A year of days, like GitHub's contribution grid. Narrow screens start at the latest part and scroll back. */
function ProgressGrid({ state }: { state: HabitsState }) {
  const { habits, progress } = state;
  if (!habits?.length) return null;
  const now = new Date(), doneToday = habits.filter(h => h.week[dayOffset(0)]?.done).length;
  const days = Array.from({ length: (WEEKS - 1) * 7 + now.getDay() + 1 }, (_, n) => {
    const offset = n - (WEEKS - 1) * 7 - now.getDay(), date = new Date(now.getFullYear(), now.getMonth(), now.getDate() + offset);
    const { done, total } = offset === 0 ? { done: doneToday, total: habits.length } : progress[dayOffset(offset)] ?? { done: 0, total: 0 };
    return { date, done, total, stage: stage(done, total), x: Math.floor(n / 7) * STEP, y: TOP + n % 7 * STEP };
  });
  const complete = days.filter(d => d.stage === 4).length;
  return (
    <section className="card progress" aria-label="Progress">
      <div className="panel-head"><div><h2>Progress</h2><p><b>{doneToday} of {habits.length}</b> done today, {complete} complete day{complete === 1 ? "" : "s"} this past year</p></div></div>
      <div className="year" tabIndex={0} role="group" aria-label="Progress grid"><svg viewBox={`0 0 ${WEEKS * STEP} ${TOP + 7 * STEP}`} role="img" aria-label={`Progress each day: ${complete} complete days in the past year`}>
        {days.filter(d => d.date.getDate() === 1 && d.x < (WEEKS - 2) * STEP).map(d => <text key={d.x} x={d.x} y="9">{d.date.toLocaleDateString(undefined, { month: "short" })}</text>)}
        {days.map(d => <rect key={`${d.x} ${d.y}`} className={`s${d.stage}`} x={d.x + 1} y={d.y + 1} width={STEP - 2.5} height={STEP - 2.5} rx="2.6">
          <title>{d.date.toLocaleDateString(undefined, { weekday: "long", month: "long", day: "numeric" })}: {d.done ? d.done === d.total ? "every habit done" : `${d.done} of ${d.total} habits done` : "nothing done"}</title></rect>)}
      </svg></div>
      <div className="year-foot"><span>None</span>{[0, 1, 2, 3, 4].map(n => <i key={n} className={`s${n}`} />)}<span>All done</span></div>
    </section>
  );
}

export default ProgressGrid;
