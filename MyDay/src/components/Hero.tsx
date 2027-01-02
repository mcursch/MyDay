import { HabitsState, progress } from "../habits";
import { scenes, useScene } from "../theme";
import Icon, { IconName } from "./Icon";
import Scene from "./Scene";

const look: Record<typeof scenes[number], [IconName, string]> = {
  auto: ["clock", "Match the time of day"], dawn: ["dawn", "Dawn"], day: ["sun", "Day"], dusk: ["dusk", "Dusk"], night: ["sleep", "Night"],
};
const XP = 10;

function greeting(name: string) {
  const hour = new Date().getHours();
  const first = name.split("@")[0];
  const hello = hour < 5 || hour >= 18 ? "Good evening" : hour < 12 ? "Good morning" : "Good afternoon";
  return first ? `${hello}, ${first[0].toUpperCase()}${first.slice(1)}` : hello;
}

function Hero({ name, state }: { name: string; state: HabitsState }) {
  const [scene, setScene] = useScene();
  const habits = state.habits ?? [];
  const done = habits.filter(h => progress(h) >= 1).length;
  const today = new Date().toLocaleDateString(undefined, { weekday: "long", month: "long", day: "numeric" });
  return (
    <section className="hero">
      <Scene bloom={habits.length ? done / habits.length : 1} />
      <div className="hero-words"><h1>{greeting(name)}</h1><p>{today}{habits.length > 0 && (done === habits.length ? ". Everything is in bloom." : ". Finish a habit to make the trees bloom.")}</p></div>
      <div className="hero-side">
        {habits.length > 0 && <div className="pills"><span title="Days in a row with at least one habit done"><Icon name="flame" />{state.streak} day{state.streak === 1 ? "" : "s"}</span><span title={`${XP} XP for each habit done today`}><Icon name="bolt" />{done * XP} XP today</span></div>}
        <div className="scene-picker" role="group" aria-label="Scenery">
          {name && <button type="button" aria-label="Color scheme" title="Color scheme" onClick={() => document.getElementById("color-scheme")?.scrollIntoView({ behavior: "smooth", block: "center" })}><Icon name="palette" /></button>}
          {scenes.map(s => <button key={s} type="button" aria-label={look[s][1]} title={look[s][1]} aria-pressed={scene === s} onClick={() => setScene(s)}><Icon name={look[s][0]} /></button>)}
        </div>
      </div>
    </section>
  );
}

export default Hero;
