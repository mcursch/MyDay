import { useCallback, useEffect, useRef, useState } from "react";
import { send } from "./api";
import { dayOffset } from "./components/Imported";

export const icons = ["water", "gym", "sleep", "sun", "leaf", "work", "savings", "book", "heart", "star"] as const;
export const units = { once: "Just once", glasses: "glasses", min: "minutes", hours: "hours", pages: "pages", times: "times" };
export type HabitFields = { title: string; icon: typeof icons[number]; unit: keyof typeof units; target: number };
export type Habit = HabitFields & { id: string; streak: number; week: Record<string, { amount: number; done: boolean }> };
/** Days with nothing done are missing. */
export type Progress = Record<string, { done: number; total: number }>;
type Report = { streak: number; habits: Habit[]; progress?: Progress };
type Timer = { id: string; start: number };

export const starters: HabitFields[] = [
  { title: "Drink water", icon: "water", unit: "glasses", target: 8 },
  { title: "Gym / workout", icon: "gym", unit: "min", target: 45 },
  { title: "Sleep", icon: "sleep", unit: "hours", target: 8 },
  { title: "Skincare", icon: "sun", unit: "once", target: 1 },
  { title: "Meditation", icon: "leaf", unit: "min", target: 10 },
  { title: "Read", icon: "book", unit: "min", target: 20 },
];

export const amountOn = (h: Habit, day = dayOffset(0)) => h.week[day]?.amount ?? 0;
export const progress = (h: Habit) => Math.min(1, amountOn(h) / h.target);

const TIMER = "myday_timer";
function savedTimer(): Timer | null {
  try { return JSON.parse(localStorage.getItem(TIMER) ?? "null"); } catch { return null; }
}

export function useHabits(signedIn: boolean, refreshKey: number) {
  const [report, setReport] = useState<Report | null>(null);
  const [error, setError] = useState("");
  const [timer, setTimerState] = useState<Timer | null>(savedTimer);
  // A reply is ignored if anything was tapped after it was requested, so quick taps never jump back.
  const version = useRef(0);
  const queue = useRef<Promise<unknown>>(Promise.resolve());

  const load = useCallback(async () => {
    const asked = ++version.current;
    try {
      const response = await send(`/api/v1/habits?today=${dayOffset(0)}`);
      if (!response.ok) throw new Error();
      const next = await response.json() as Report;
      if (asked === version.current) { setReport(next); setError(""); }
    } catch {
      if (asked === version.current) setError("Could not load habits");
    }
  }, []);

  useEffect(() => {
    if (!signedIn) { setReport(null); return; }
    void load();
    const refresh = () => { if (document.visibilityState === "visible") void queue.current.then(load); };
    document.addEventListener("visibilitychange", refresh);
    const interval = window.setInterval(refresh, 30_000);
    return () => { document.removeEventListener("visibilitychange", refresh); window.clearInterval(interval); };
  }, [signedIn, load, refreshKey]);

  /** Runs changes one at a time and in order. Resolves to whether it worked. */
  function change(path: string, method: string, body?: object): Promise<boolean> {
    version.current++;
    const result = queue.current.then(async () => {
      let ok = false;
      try { ok = (await send(`/api/v1/habits${path}`, method, body)).ok; } catch { /* Reported below. */ }
      return ok;
    });
    queue.current = result;
    return result.then(async ok => {
      if (queue.current === result) await load();
      if (!ok) setError("Could not save that change. Please try again.");
      return ok;
    });
  }

  function setAmount(habit: Habit, amount: number, day = dayOffset(0)) {
    const value = Math.max(0, Math.min(10000, Math.round(amount * 100) / 100));
    setReport(r => r && { ...r, habits: r.habits.map(h => h.id === habit.id ? { ...h, week: { ...h.week, [day]: { amount: value, done: value >= h.target } } } : h) });
    return change(`/${habit.id}/days/${day}`, "PUT", { amount: value });
  }

  function setTimer(next: Timer | null) {
    setTimerState(next);
    if (next) localStorage.setItem(TIMER, JSON.stringify(next)); else localStorage.removeItem(TIMER);
  }

  /** Starts timing a habit. Stopping adds the whole minutes to the day the timer started. */
  function toggleTimer(habit: Habit) {
    const running = timer && report?.habits.find(h => h.id === timer.id);
    if (timer && running) {
      const began = new Date(timer.start), today = new Date();
      const daysAgo = Math.round((new Date(today.getFullYear(), today.getMonth(), today.getDate()).getTime() - new Date(began.getFullYear(), began.getMonth(), began.getDate()).getTime()) / 86_400_000);
      const day = dayOffset(-daysAgo), minutes = Math.round((Date.now() - timer.start) / 60_000);
      if (minutes > 0) void setAmount(running, amountOn(running, day) + minutes, day);
    }
    setTimer(timer?.id === habit.id ? null : { id: habit.id, start: Date.now() });
  }

  async function add(list: HabitFields[]) {
    const results = await Promise.all(list.map(h => change("", "POST", h)));
    return results.every(Boolean);
  }
  async function save(habit: Habit, fields: HabitFields, amount: number) {
    if (!await change(`/${habit.id}`, "PUT", fields)) return false;
    // Logging again also judges today by the new goal.
    return amount === amountOn(habit) && amount === 0 || setAmount(habit, amount);
  }
  async function remove(habit: Habit) {
    if (timer?.id === habit.id) setTimer(null);
    return change(`/${habit.id}`, "DELETE");
  }

  return { habits: report?.habits ?? null, streak: report?.streak ?? 0, progress: report?.progress ?? {} as Progress, error, timer, toggleTimer, setAmount, add, save, remove };
}
export type HabitsState = ReturnType<typeof useHabits>;
