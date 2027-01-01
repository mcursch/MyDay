export type ExerciseType = "strength" | "timed" | "cardio";
export type Unit = "lb" | "kg" | "mi" | "km";
export type ExerciseSet = { reps: number | null; weight: number | null; seconds: number | null; distance: number | null };
export type Exercise = { name: string; type: ExerciseType; unit: Unit; sets: ExerciseSet[] };

export const library: { group: string; type: ExerciseType; names: string[] }[] = [
  {
    "group": "Chest",
    "type": "strength",
    "names": [
      "Bench press",
      "Incline bench press",
      "Dumbbell bench press",
      "Incline dumbbell press",
      "Chest fly",
      "Cable crossover",
      "Push-up",
      "Dip"
    ]
  },
  {
    "group": "Back",
    "type": "strength",
    "names": [
      "Deadlift",
      "Pull-up",
      "Chin-up",
      "Lat pulldown",
      "Barbell row",
      "Dumbbell row",
      "Seated cable row",
      "T-bar row",
      "Back extension"
    ]
  },
  {
    "group": "Legs",
    "type": "strength",
    "names": [
      "Back squat",
      "Front squat",
      "Goblet squat",
      "Leg press",
      "Romanian deadlift",
      "Lunge",
      "Bulgarian split squat",
      "Leg extension",
      "Leg curl",
      "Hip thrust",
      "Calf raise"
    ]
  },
  {
    "group": "Shoulders",
    "type": "strength",
    "names": [
      "Overhead press",
      "Dumbbell shoulder press",
      "Lateral raise",
      "Front raise",
      "Rear delt fly",
      "Face pull",
      "Shrug"
    ]
  },
  {
    "group": "Arms",
    "type": "strength",
    "names": [
      "Barbell curl",
      "Dumbbell curl",
      "Hammer curl",
      "Preacher curl",
      "Triceps pushdown",
      "Skull crusher",
      "Overhead triceps extension"
    ]
  },
  {
    "group": "Core",
    "type": "strength",
    "names": [
      "Crunch",
      "Hanging leg raise",
      "Cable crunch",
      "Russian twist",
      "Ab wheel rollout"
    ]
  },
  {
    "group": "Full body",
    "type": "strength",
    "names": [
      "Kettlebell swing",
      "Clean and jerk",
      "Snatch",
      "Power clean",
      "Thruster",
      "Burpee"
    ]
  },
  {
    "group": "Holds",
    "type": "timed",
    "names": [
      "Plank",
      "Side plank",
      "Wall sit",
      "Dead hang",
      "Farmer's carry"
    ]
  },
  {
    "group": "Cardio",
    "type": "cardio",
    "names": [
      "Run",
      "Walk",
      "Ride",
      "Row",
      "Swim",
      "Elliptical",
      "Stair climber",
      "Hike",
      "Jump rope"
    ]
  }
];

const same = (a: string, b: string) => a.trim().toLowerCase() === b.trim().toLowerCase();
export const typeOf = (name: string) => library.find(g => g.names.some(n => same(n, name)))?.type;

export function clock(seconds: number) {
  const h = Math.floor(seconds / 3600), m = Math.floor(seconds % 3600 / 60), s = seconds % 60;
  return h ? `${h}:${String(m).padStart(2, "0")}:${String(s).padStart(2, "0")}` : `${m}:${String(s).padStart(2, "0")}`;
}

function describe(set: ExerciseSet, exercise: Exercise) {
  if (exercise.type === "strength") return `${set.reps}${set.weight ? ` @ ${set.weight} ${exercise.unit}` : ""}`;
  const extra = exercise.type === "cardio" ? set.distance && `${set.distance} ${exercise.unit}` : set.weight && `${set.weight} ${exercise.unit}`;
  return clock(set.seconds ?? 0) + (extra ? ` · ${extra}` : "");
}

/** "3 × 10 @ 135 lb, 8 @ 145 lb": identical sets in a row are grouped. */
export function summary(exercise: Exercise) {
  const runs: { text: string; count: number }[] = [];
  for (const text of exercise.sets.map(s => describe(s, exercise))) {
    const last = runs[runs.length - 1];
    if (last?.text === text) last.count++; else runs.push({ text, count: 1 });
  }
  return runs.map(r => r.count > 1 || exercise.type === "strength" ? `${r.count} × ${r.text}` : r.text).join(", ");
}

/** The most recent time this exercise was logged. Entries arrive newest first. */
export function lastTime(name: string, workouts: { id: string; exercises?: Exercise[] }[], exceptId?: string) {
  for (const w of workouts) {
    if (w.id === exceptId) continue;
    const match = w.exercises?.find(e => same(e.name, name));
    if (match) return match;
  }
}
