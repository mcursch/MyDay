import { useState } from "react";
import { chooseTheme, currentTheme, themes } from "../theme";

function ThemePicker() {
  const [theme, setTheme] = useState(currentTheme);
  return (
    <section id="color-scheme" className="card finance" aria-label="Color scheme">
      <div className="card-head"><h2>Color scheme</h2></div>
      <div className="themes">{themes.map(t => (
        <button key={t.id} type="button" className="plain-button" aria-pressed={theme === t.id} onClick={() => { chooseTheme(t.id); setTheme(t.id); }}><i style={{ background: t.color }} />{t.title}</button>
      ))}</div>
    </section>
  );
}

export default ThemePicker;
