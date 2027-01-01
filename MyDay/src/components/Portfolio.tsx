import { PointerEvent, useState } from "react";

export type PortfolioData = { currency: string; estimated: boolean; mixed: boolean; points: { t: number; v: number }[] };

const ranges = { "1D": "past day", "1W": "past week", "1M": "past month", "3M": "past 3 months", "1Y": "past year", All: "all time" } as const;
type Range = keyof typeof ranges;
const W = 800, H = 230, TOP = 12, BOTTOM = 28, LEFT = 64;

function rangeStart(range: Range) {
  const d = new Date();
  if (range === "1D") d.setDate(d.getDate() - 1);
  else if (range === "1W") d.setDate(d.getDate() - 7);
  else if (range === "1M") d.setMonth(d.getMonth() - 1);
  else if (range === "3M") d.setMonth(d.getMonth() - 3);
  else if (range === "1Y") d.setFullYear(d.getFullYear() - 1);
  else return null;
  return d.getTime() / 1000;
}

/** The line begins at the range's start with the value known then, and ends now. */
function pointsIn({ points }: PortfolioData, range: Range) {
  const start = rangeStart(range), now = Date.now() / 1000, last = points[points.length - 1];
  const shown = start === null ? [...points] : points.filter(p => p.t > start);
  const before = start === null ? undefined : points.filter(p => p.t <= start).pop();
  if (start !== null && before) shown.unshift({ t: start, v: before.v });
  if (last.t < now) shown.push({ t: now, v: last.v });
  return shown;
}

function Portfolio({ data }: { data: PortfolioData }) {
  const [range, setRange] = useState<Range>("1M");
  const [touched, setTouched] = useState<number | null>(null);
  const points = pointsIn(data, range);
  const money = (v: number, options?: Intl.NumberFormatOptions) => new Intl.NumberFormat(undefined, { style: "currency", currency: data.currency, ...options }).format(v);
  const first = points[0], last = points[points.length - 1];
  const low = Math.min(...points.map(p => p.v)), high = Math.max(...points.map(p => p.v));
  const room = Math.max((high - low) * .12, high * .005, 1);
  const x = (t: number) => LEFT + (t - first.t) / Math.max(last.t - first.t, 1) * (W - LEFT - 10);
  const y = (v: number) => TOP + (high + room - v) / (high - low + 2 * room) * (H - TOP - BOTTOM);
  const selected = touched === null ? null : points.reduce((a, b) => Math.abs(b.t - touched) < Math.abs(a.t - touched) ? b : a);
  const shown = selected ?? last, change = shown.v - first.v;
  const isNew = data.points.length === 1;
  const hours = range === "1D" || range === "1W";
  const when = (t: number) => new Date(t * 1000).toLocaleString(undefined, hours ? { dateStyle: "medium", timeStyle: "short" } : { dateStyle: "medium" });
  const tick = (t: number) => new Date(t * 1000).toLocaleString(undefined, last.t - first.t < 6 * 3600 ? { hour: "numeric", minute: "2-digit" } : last.t - first.t < 2 * 86400 ? { hour: "numeric" } : last.t - first.t > 200 * 86400 ? { month: "short", year: "2-digit" } : { month: "short", day: "numeric" });
  const cents = high - low + 2 * room < 10 ? 2 : 0;

  function move(event: PointerEvent<SVGSVGElement>) {
    const box = event.currentTarget.getBoundingClientRect();
    setTouched(first.t + ((event.clientX - box.left) / box.width * W - LEFT) / (W - LEFT - 10) * (last.t - first.t));
  }

  return (
    <div className="portfolio">
      <div className="portfolio-head">
        <div><strong>{money(shown.v)}</strong><p>{isNew ? "Your graph starts today" : <>{change < 0 ? "▼ " : change > 0 ? "▲ " : ""}{money(Math.abs(change))}{first.v > 0 && ` (${(Math.abs(change) / first.v * 100).toFixed(2)}%)`} {selected ? `by ${when(selected.t)}` : ranges[range]}</>}</p></div>
        <div className="ranges" role="group" aria-label="Range">{(Object.keys(ranges) as Range[]).map(r => <button type="button" className="plain-button" aria-pressed={r === range} onClick={() => { setRange(r); setTouched(null); }} key={r}>{r}</button>)}</div>
      </div>
      <svg viewBox={`0 0 ${W} ${H}`} role="img" aria-label={`Investment value, ${ranges[range]}: from ${money(first.v)} to ${money(last.v)}`} onPointerMove={move} onPointerDown={move} onPointerLeave={() => setTouched(null)}>
        {[0, 1, 2, 3].map(n => { const v = low - room / 2 + (high - low + room) * n / 3; return <g key={n}><line className="grid-line" x1={LEFT} x2={W - 10} y1={y(v)} y2={y(v)} /><text x={LEFT - 10} y={y(v) + 4} textAnchor="end">{money(v, { maximumFractionDigits: cents, minimumFractionDigits: cents })}</text></g>; })}
        {!isNew && [0, 1, 2, 3].map(n => <text key={n} x={LEFT + (W - LEFT - 10) * n / 3} y={H - 6} textAnchor={n === 0 ? "start" : n === 3 ? "end" : "middle"}>{tick(first.t + (last.t - first.t) * n / 3)}</text>)}
        {selected && <line className="cursor" x1={x(shown.t)} x2={x(shown.t)} y1={TOP} y2={H - BOTTOM} />}
        <path d={points.map((p, n) => `${n ? "L" : "M"}${x(p.t).toFixed(1)} ${y(p.v).toFixed(1)}`).join("")} />
        <circle cx={x(shown.t)} cy={y(shown.v)} r={5} />
      </svg>
      <p className="note">Your brokerage’s value updates about once a day. Changes include deposits and withdrawals. {data.estimated ? "Values from before you connected are estimates." : <>To see up to a year before you connected, turn on SnapTrade’s free <a href="https://dashboard.snaptrade.com/add-ons" target="_blank" rel="noreferrer">balance history add-on</a>.</>}{data.mixed && ` Only ${data.currency} accounts are included.`}</p>
    </div>
  );
}

export default Portfolio;
