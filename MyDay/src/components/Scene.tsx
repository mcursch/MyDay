import { memo } from "react";

// Fixed positions, so the picture never changes between renders.
const scatter = (n: number, seed: number) => { const v = Math.sin(n * 127.1 + seed * 311.7) * 43758.5453; return v - Math.floor(v); };
const stars = Array.from({ length: 90 }, (_, n) => ({ x: scatter(n, 1) * 1600, y: scatter(n, 2) * 290, r: .6 + scatter(n, 3) * 1.3, delay: scatter(n, 4) * 6 }));
const petals = Array.from({ length: 14 }, (_, n) => ({ x: scatter(n, 5) * 1600, y: 250 + scatter(n, 6) * 120, delay: -scatter(n, 7) * 18, time: 13 + scatter(n, 8) * 9 }));
const ripples = Array.from({ length: 26 }, (_, n) => ({ x: 380 + scatter(n, 9) * 860, y: 362 + scatter(n, 10) * 100, w: 20 + scatter(n, 11) * 60 }));
// Listed in the order they bloom, from the middle of the picture outwards.
const trees = [[560, 448, 1], [1040, 446, 1], [410, 430, .9], [1190, 428, .95], [255, 428, 1.1], [1320, 424, .8], [110, 436, 1.05], [1545, 408, .8]];
const lanterns = [[330, 462], [505, 474], [625, 482], [975, 482], [1110, 470], [1260, 462], [180, 470]];
const tufts = [[0, -58, 27], [-27, -46, 21], [27, -47, 22], [-13, -69, 19], [15, -70, 18], [-42, -37, 13], [43, -37, 13]];

export function Tree({ bloom }: { bloom: number }) {
  return (
    <g className="tree">
      <path className="bark" d="M-5 0C-3-14-7-22-3-32L-25-47M-3-30 0-60M-2-27 26-48M5 0C4-12 2-20 2-30" />
      {tufts.map(([x, y, r], n) => {
        const open = bloom * tufts.length > n;
        return <g key={n} className={open ? "blossom open" : "blossom"} style={{ transformOrigin: `${x}px ${y}px`, transitionDelay: `${n * 70}ms` }}>
          <circle cx={x} cy={y} r={r} /><circle className="lit" cx={x - r * .25} cy={y - r * .3} r={r * .6} />
        </g>;
      })}
      {tufts.map(([x, y], n) => <circle key={n} className="bud" cx={x * .85} cy={y * .9} r="2.4" />)}
    </g>
  );
}

/** A lake below Mount Fuji. Colors come from the time of day in App.css; `bloom` (0–1) is how much of the day's habits are done. */
function Scene({ bloom }: { bloom: number }) {
  return (
    <svg className="scene" viewBox="0 0 1600 520" preserveAspectRatio="xMidYMax slice" aria-hidden="true">
      <defs>
        <linearGradient id="sky" x1="0" y1="0" x2="0" y2="1"><stop className="sky-a" /><stop offset=".6" className="sky-b" /><stop offset="1" className="sky-c" /></linearGradient>
        <linearGradient id="water" x1="0" y1="0" x2="0" y2="1"><stop className="water-a" /><stop offset="1" className="water-b" /></linearGradient>
        <linearGradient id="fuji" x1="0" y1="0" x2="0" y2="1"><stop className="fuji-a" /><stop offset="1" className="fuji-b" /></linearGradient>
        <linearGradient id="land" x1="0" y1="0" x2="0" y2="1"><stop className="land-a" /><stop offset="1" className="land-b" /></linearGradient>
        <radialGradient id="glow"><stop stopColor="#ffdf9a" stopOpacity=".75" /><stop offset=".35" stopColor="#ffc46b" stopOpacity=".28" /><stop offset="1" stopColor="#ffb655" stopOpacity="0" /></radialGradient>
        <radialGradient id="halo"><stop className="orb" stopOpacity=".5" /><stop offset="1" className="orb" stopOpacity="0" /></radialGradient>
        <clipPath id="peak"><path d="M285 352C470 312 610 205 724 84q12-11 26-7 14 6 27 0 15-7 27 1 14 6 25 0 15-5 27 7c114 120 262 227 450 267Z" /></clipPath>
      </defs>
      <rect width="1600" height="360" fill="url(#sky)" />
      <g className="stars">{stars.map((s, n) => <circle key={n} cx={s.x} cy={s.y} r={s.r} style={{ animationDelay: `${s.delay}s` }} />)}</g>
      <g className="orb-at"><circle r="120" fill="url(#halo)" /><circle r="31" className="orb" /><g className="craters"><circle cx="-9" cy="-8" r="6" /><circle cx="10" cy="5" r="8" /><circle cx="-7" cy="13" r="4" /></g></g>
      <g className="clouds"><path d="M90 205q40-26 78-8 34-30 78-4 42-10 62 16H60q6-8 30-4Z" /><path d="M1130 150q34-20 62-6 34-24 70 0 36-6 54 14h-214q4-10 28-8Z" /></g>
      <path className="far" d="M0 352V322q110-34 230-16 120-40 250-4 140-26 260 6h240q140-30 260-4 130-32 220-4 80-16 140 2v50Z" />
      <path fill="url(#fuji)" d="M285 352C470 312 610 205 724 84q12-11 26-7 14 6 27 0 15-7 27 1 14 6 25 0 15-5 27 7c114 120 262 227 450 267Z" />
      <path className="snow" clipPath="url(#peak)" d="M560 60h490v118l-40-12-30 22-24-32-26 56-22-50-26 74-24-60-20 34-24-46-26 82-26-76-22 44-24-58-28 48-22-40-34 30Z" />
      <rect y="350" width="1600" height="170" fill="url(#water)" />
      <path className="reflection" d="M420 352h770q-150 34-250 62-130 34-240 0-110-32-280-62Z" />
      <g className="ripples">{ripples.map((r, n) => <path key={n} d={`M${r.x} ${r.y}h${r.w}`} />)}</g>
      <g className="boat"><path d="M0 0h62q-8 12-20 12H18Q6 12 0 0Z" /><path d="M20-14h22V0H20Z" /><circle className="window" cx="31" cy="-7" r="3" /></g>
      {/* Torii */}
      <g className="torii" transform="translate(750 404)">
        <path d="M-54-76q54 12 108 0l5-9q-59 12-118 0Z" /><path d="M-44-54h88v7h-88Z" /><path d="M-36-70h8l-3 76h-9ZM28-70h8l4 76h-9Z" /><path d="M-4-68h8v16h-8Z" />
      </g>
      {/* Shores */}
      <path fill="url(#land)" d="M0 384q120-26 236 2 150 2 236 36 120 20 196 66 20 18 14 32H0Z" />
      <path fill="url(#land)" d="M1600 366q-120-8-206 20-160 4-252 38-116 20-196 64-20 18-14 32h668Z" />
      {/* Bridge */}
      <g className="bridge"><path d="M618 500q182-84 364 0v12q-182-76-364 0Z" /><path d="M618 478q182-84 364 0v4q-182-84-364 0Z" />
        {[640, 690, 745, 800, 855, 910, 960].map(x => { const y = 458 + ((x - 800) / 182) ** 2 * 42; return <path key={x} d={`M${x - 2.5} ${y - 24}h5v28h-5Z`} />; })}</g>
      {/* Pagoda */}
      <g className="pagoda" transform="translate(1440 392)">
        <path d="M-1-176h2v28h-2Z" />
        {[0, 1, 2, 3, 4].map(n => { const w = 38 - n * 5, y = -n * 29; return <g key={n}><path d={`M${-w + 12} ${y}h${2 * w - 24}v-20h${24 - 2 * w}Z`} /><path className="window" d={`M${-w + 18} ${y - 4}h${2 * w - 36}v-10h${36 - 2 * w}Z`} /><path d={`M${-w - 5} ${y - 17}q12-3 18-12h${2 * w - 26}q6 9 18 12Z`} /></g>; })}
      </g>
      {/* Tea house */}
      <g className="house" transform="translate(1448 470)"><path d="M-64 0h128v-36H-64Z" /><path className="window" d="M-52-5h32v-24h-32ZM-14-5h28v-24h-28ZM20-5h32v-24H20Z" /><path className="roof" d="M-84-32q22-6 34-28H50q12 22 34 28Z" /></g>
      {trees.map(([x, y, size], n) => <g key={x} transform={`translate(${x} ${y}) scale(${size})`}><Tree bloom={bloom * trees.length - n} /></g>)}
      {lanterns.map(([x, y]) => <g key={x} className="lantern" transform={`translate(${x} ${y})`}><circle className="glow" cy="-15" r="46" fill="url(#glow)" /><path d="M-5 0h10l-2-9h-6ZM-9-21h18l-5-7h-8Z" /><path className="window" d="M-5.500-9h11v-12h-11Z" /></g>)}
      <g className="deer" transform="translate(372 486)"><path d="M0 0v-14l-7-13-7 1 2-5 8-3 8 13h17q7 1 7 8v13h-3l-1-10h-16l-1 10h-3l-1-10-2 10Z" /><path className="antlers" d="M-5-33l-3-9M-6-37l-5-3M-3-33l4-9M-1-37l5-2" /></g>
      <g className="deer" transform="translate(1216 492) scale(-.9 .9)"><path d="M0 0v-14l-7-13-7 1 2-5 8-3 8 13h17q7 1 7 8v13h-3l-1-10h-16l-1 10h-3l-1-10-2 10Z" /><path className="antlers" d="M-5-33l-3-9M-6-37l-5-3M-3-33l4-9M-1-37l5-2" /></g>
      <g className="petals">{petals.map((p, n) => <ellipse key={n} cx={p.x} cy={p.y} rx="3.6" ry="2" style={{ animationDelay: `${p.delay}s`, animationDuration: `${p.time}s` }} />)}</g>
    </svg>
  );
}

export default memo(Scene);
