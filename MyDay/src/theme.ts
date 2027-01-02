import { useEffect, useState } from "react";

// Each scheme's colors are CSS variables in App.css. The choice is remembered per browser.
export const themes = [
  { id: "blossom", title: "Blossom", color: "#f7b9d3" },
  { id: "green", title: "Green", color: "#9edbb2" },
  { id: "mono", title: "Black & white", color: "#f2f2f2" },
  { id: "blue", title: "Blue", color: "#a3cffe" },
  { id: "purple", title: "Purple", color: "#d3befa" },
  { id: "orange", title: "Orange", color: "#f4be92" },
  { id: "rose", title: "Rose", color: "#fbb4c3" },
];

export const currentTheme = () => {
  // The old key held "green" for everyone who never chose, so green there is not a choice.
  const old = localStorage.getItem("myday_theme");
  const saved = localStorage.getItem("myday_scheme") ?? (old === "green" ? null : old);
  return themes.some(t => t.id === saved) ? saved! : "blossom";
};

export function applyTheme(id: string) {
  document.documentElement.dataset.theme = id;
}
export function chooseTheme(id: string) {
  applyTheme(id);
  localStorage.setItem("myday_scheme", id);
}

// The time of day sets the picture and the background colors. "auto" follows the clock.
export const scenes = ["auto", "dawn", "day", "dusk", "night"] as const;
export type SceneChoice = typeof scenes[number];

export const currentScene = (): SceneChoice => scenes.find(s => s === localStorage.getItem("myday_scene")) ?? "auto";
export function applyScene(choice: SceneChoice) {
  const hour = new Date().getHours();
  document.documentElement.dataset.scene = choice !== "auto" ? choice : hour < 5 || hour >= 20 ? "night" : hour < 8 ? "dawn" : hour < 17 ? "day" : "dusk";
}

export function useScene() {
  const [scene, setScene] = useState(currentScene);
  useEffect(() => {
    applyScene(scene);
    const interval = window.setInterval(() => applyScene(scene), 60_000);
    return () => window.clearInterval(interval);
  }, [scene]);
  return [scene, (next: SceneChoice) => { localStorage.setItem("myday_scene", next); setScene(next); }] as const;
}
