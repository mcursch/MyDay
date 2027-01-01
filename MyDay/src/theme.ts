// Each scheme's colors are CSS variables in App.css. The choice is remembered per browser.
export const themes = [
  { id: "green", title: "Green", color: "#9edbb2" },
  { id: "mono", title: "Black & white", color: "#f2f2f2" },
  { id: "blue", title: "Blue", color: "#a3cffe" },
  { id: "purple", title: "Purple", color: "#d3befa" },
  { id: "orange", title: "Orange", color: "#f4be92" },
  { id: "rose", title: "Rose", color: "#fbb4c3" },
];

export const currentTheme = () => {
  const saved = localStorage.getItem("myday_theme");
  return themes.some(t => t.id === saved) ? saved! : "green";
};

export function applyTheme(id: string) {
  document.documentElement.dataset.theme = id;
  localStorage.setItem("myday_theme", id);
}
