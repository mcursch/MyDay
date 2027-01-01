"""Turns logged lifts into a strength rank for each muscle group.

Every lift becomes an estimated one-rep max, adjusted for bodyweight and compared with a
reference lift. The standards are MyDay's own rounded guideposts, not an official table.
A max entered by hand counts until a later workout beats it. Progress from workouts is worked
out each time rather than stored, so correcting a mistyped workout corrects the rank.
"""
from __future__ import annotations

import math
from datetime import datetime
from typing import NamedTuple

RANKS = ["Newbie", "Novice", "Intermediate", "Advanced", "Elite", "World class"]
MUSCLES = {
    "chest": "Chest", "shoulders": "Shoulders", "traps": "Traps", "lats": "Lats", "lower_back": "Lower back",
    "biceps": "Biceps", "triceps": "Triceps", "forearms": "Forearms", "abs": "Abs",
    "glutes": "Glutes", "quads": "Quads", "hamstrings": "Hamstrings", "calves": "Calves",
}
LB = 0.45359237
# One-rep max as a multiple of bodyweight needed for Novice ... World class, at the reference bodyweight.
REFERENCE_KG = {"men": 80, "women": 63}
STANDARDS = {
    "men": {"bench": (.75, 1.15, 1.5, 2.0, 2.5), "squat": (1.0, 1.5, 2.0, 2.6, 3.4), "deadlift": (1.25, 1.75, 2.35, 3.0, 3.8),
            "press": (.5, .75, 1.0, 1.3, 1.6), "row": (.6, .9, 1.25, 1.6, 2.0)},
    "women": {"bench": (.4, .65, .95, 1.35, 1.9), "squat": (.65, 1.05, 1.5, 2.1, 3.0), "deadlift": (.8, 1.25, 1.75, 2.4, 3.4),
              "press": (.3, .45, .65, .85, 1.1), "row": (.35, .55, .8, 1.05, 1.35)},
}
SECONDARY = 0.8  # Helper muscles get partial credit for a lift.


class Lift(NamedTuple):
    base: str               # reference lift
    share: float            # expected weight relative to the reference lift
    main: str               # muscles fully credited
    helpers: str = ""       # muscles partly credited
    body: float = 0         # fraction of bodyweight moved


# Dumbbell weights are per dumbbell.
LIFTS = {
    "bench press": Lift("bench", 1, "chest", "shoulders triceps"),
    "incline bench press": Lift("bench", .85, "chest", "shoulders triceps"),
    "dumbbell bench press": Lift("bench", .42, "chest", "shoulders triceps"),
    "incline dumbbell press": Lift("bench", .36, "chest", "shoulders triceps"),
    "chest fly": Lift("bench", .4, "chest"),
    "cable crossover": Lift("bench", .35, "chest"),
    "push-up": Lift("bench", 1, "chest", "shoulders triceps", .64),
    "dip": Lift("bench", 1.2, "chest triceps", "shoulders", 1),
    "deadlift": Lift("deadlift", 1, "glutes hamstrings lower_back", "traps quads forearms"),
    "romanian deadlift": Lift("deadlift", .75, "hamstrings glutes", "lower_back forearms"),
    "hip thrust": Lift("deadlift", 1, "glutes", "hamstrings"),
    "shrug": Lift("deadlift", .85, "traps", "forearms"),
    "power clean": Lift("deadlift", .6, "traps", "glutes quads shoulders"),
    "clean and jerk": Lift("deadlift", .58, "shoulders traps", "glutes quads"),
    "snatch": Lift("deadlift", .45, "shoulders traps", "glutes quads"),
    "pull-up": Lift("row", 1.5, "lats", "biceps forearms", 1),
    "chin-up": Lift("row", 1.55, "lats biceps", "forearms", 1),
    "lat pulldown": Lift("row", .95, "lats", "biceps"),
    "barbell row": Lift("row", 1, "lats traps", "biceps forearms"),
    "dumbbell row": Lift("row", .5, "lats traps", "biceps forearms"),
    "seated cable row": Lift("row", 1, "lats traps", "biceps"),
    "t-bar row": Lift("row", 1, "lats traps", "biceps"),
    "back squat": Lift("squat", 1, "quads glutes", "hamstrings lower_back"),
    "front squat": Lift("squat", .82, "quads", "glutes"),
    "goblet squat": Lift("squat", .45, "quads", "glutes"),
    "leg press": Lift("squat", 2, "quads", "glutes"),
    "lunge": Lift("squat", .6, "quads glutes", "hamstrings"),
    "bulgarian split squat": Lift("squat", .5, "quads glutes", "hamstrings"),
    "leg extension": Lift("squat", .75, "quads"),
    "leg curl": Lift("squat", .5, "hamstrings"),
    "calf raise": Lift("squat", 1.1, "calves"),
    "overhead press": Lift("press", 1, "shoulders", "triceps"),
    "dumbbell shoulder press": Lift("press", .42, "shoulders", "triceps"),
    "thruster": Lift("press", 1, "shoulders", "quads triceps"),
    "lateral raise": Lift("press", .22, "shoulders"),
    "front raise": Lift("press", .25, "shoulders"),
    "rear delt fly": Lift("press", .25, "shoulders", "traps"),
    "face pull": Lift("press", .6, "shoulders", "traps"),
    "barbell curl": Lift("press", .8, "biceps", "forearms"),
    "dumbbell curl": Lift("press", .35, "biceps", "forearms"),
    "hammer curl": Lift("press", .38, "biceps forearms"),
    "preacher curl": Lift("press", .7, "biceps"),
    "triceps pushdown": Lift("press", .8, "triceps"),
    "skull crusher": Lift("press", .7, "triceps"),
    "overhead triceps extension": Lift("press", .7, "triceps"),
    "cable crunch": Lift("press", 1.1, "abs"),
    "crunch": Lift("press", 1, "abs", "", .3),
    "hanging leg raise": Lift("press", 1, "abs", "forearms", .5),
    "ab wheel rollout": Lift("press", 1, "abs", "", .5),
}
ALIASES = {"bench": "bench press", "squat": "back squat", "barbell squat": "back squat", "ohp": "overhead press", "military press": "overhead press",
           "rdl": "romanian deadlift", "pullup": "pull-up", "pull up": "pull-up", "chinup": "chin-up", "chin up": "chin-up",
           "pushup": "push-up", "push up": "push-up", "dips": "dip", "bent over row": "barbell row"}


def find_lift(name: str) -> str | None:
    """The key in LIFTS for a logged exercise name."""
    key = " ".join(name.lower().split())
    for candidate in (key, key.removesuffix("s")):
        candidate = ALIASES.get(candidate, candidate)
        if candidate in LIFTS:
            return candidate
    return None


def one_rep_max(load: float, reps: int, most_reps: int) -> float:
    """Epley estimate. Long sets say little about strength, so extra reps stop counting."""
    return load if reps == 1 else load * (1 + min(reps, most_reps) / 30)


def level_of(ratio: float, steps: tuple[float, ...]) -> float:
    """0-5, where the whole part is the rank and the rest is progress to the next one."""
    previous = 0.0
    for index, step in enumerate(steps):
        if ratio < step:
            return index + (ratio - previous) / (step - previous)
        previous = step
    return float(len(steps))


def describe(name: str, unit: str, reps: int, weight: float, body: float) -> str:
    amount = f"{weight:g} {unit}" if weight else ""
    if body:
        return f"{name}: {reps} rep{'s' if reps > 1 else ''}" + (f" with {amount} added" if amount else "")
    return f"{name}: {amount} × {reps} rep{'s' if reps > 1 else ''}"


class Max(NamedTuple):
    """The current max for one lift: what was lifted, and the estimated one-rep load in kg."""
    load: float
    weight: float
    reps: int
    unit: str
    name: str
    at: str
    source: str     # "set" by hand, or from a "log"
    body: float     # bodyweight at the time


def measure(lift: Lift, name: str, weight: float | None, reps: int, unit: str, at: str, source: str, body: float) -> Max | None:
    weight = weight or 0
    moved = weight * (LB if unit == "lb" else 1) + lift.body * body
    if not moved or (not lift.body and not weight):
        return None
    return Max(one_rep_max(moved, reps, 30 if lift.body else 12), weight, reps, unit, name, at, source, body)


def current_maxes(workouts: list[dict], entered: list[dict], weights: list[dict], today: str) -> tuple[dict[str, Max], list[str]]:
    """A max entered by hand stands until a workout logged after it beats it. Without one, the best log counts."""
    def body_on(day: str) -> float:
        # Without a weigh-in, any fixed bodyweight still orders pull-ups and dips correctly.
        return next((w["kg"] for w in reversed(weights) if w["day"] <= day), weights[0]["kg"] if weights else 75)

    current: dict[str, Max] = {}
    entered_at: dict[str, datetime] = {}
    for row in entered:
        if row["lift"] in LIFTS:
            found = measure(LIFTS[row["lift"]], title(row["lift"]), row["weight"], row["reps"], row["unit"], row["set_at"], "set", body_on(row["set_at"][:10]))
            if found:
                current[row["lift"]] = found
                entered_at[row["lift"]] = datetime.fromisoformat(row["set_at"])
    uncounted: dict[str, None] = {}
    for workout in workouts:
        moment = workout["starts_at"] or workout["created_at"]
        if moment[:10] > today:
            continue  # Planned, not lifted yet.
        for exercise in workout["exercises"]:
            if exercise["type"] != "strength":
                continue
            key = find_lift(exercise["name"])
            if key is None:
                uncounted.setdefault(exercise["name"])
                continue
            if key in entered_at and max(datetime.fromisoformat(moment), datetime.fromisoformat(workout["created_at"])) <= entered_at[key]:
                continue
            for s in exercise["sets"]:
                found = measure(LIFTS[key], exercise["name"], s["weight"], s["reps"], exercise["unit"], moment, "log", body_on(moment[:10]))
                # The small margin stops rounding between lb and kg from counting as progress.
                if found and (key not in current or found.load > current[key].load + 0.01):
                    current[key] = found
    return current, list(uncounted)


def title(key: str) -> str:
    return key[0].upper() + key[1:]


def report(workouts: list[dict], weights: list[dict], standard: str | None, today: str, entered: list[dict] = ()) -> dict:
    """`weights` are weigh-ins, oldest first. Each max is judged by the bodyweight from its own time."""
    current, uncounted = current_maxes(workouts, entered, weights, today)
    best: dict[str, tuple[float, Lift, float, Max]] = {}
    if weights and standard:
        reference = REFERENCE_KG[standard]
        # Lighter people lift more per kilogram, so scale by bodyweight^(2/3).
        scale = lambda kg: kg ** (2 / 3) * reference ** (1 / 3)
        for key, top in current.items():
            lift = LIFTS[key]
            for muscles, credit in ((lift.main, 1), (lift.helpers, SECONDARY)):
                level = level_of(top.load / lift.share / scale(top.body) * credit, STANDARDS[standard][lift.base])
                for muscle in muscles.split():
                    if muscle not in best or level > best[muscle][0]:
                        best[muscle] = (level, lift, credit, top)

    def row(muscle: str, name: str) -> dict:
        if muscle not in best:
            return {"id": muscle, "title": name, "level": None, "rank": None, "progress": 0, "best": None, "best_at": None, "next": None}
        score, lift, credit, top = best[muscle]
        level = int(score)
        following = None
        if level + 1 < len(RANKS):
            following = RANKS[level + 1]
            if not lift.body:
                kg = STANDARDS[standard][lift.base][level] * lift.share / credit * scale(weights[-1]["kg"])
                following += f" at about {math.ceil(kg / (LB if top.unit == 'lb' else 1))} {top.unit} for one rep"
        return {"id": muscle, "title": name, "level": level, "rank": RANKS[level], "progress": round(score - level, 3) if following else 1,
                "best": describe(top.name, top.unit, top.reps, top.weight, lift.body), "best_at": top.at, "next": following}

    def max_row(key: str, lift: Lift) -> dict:
        top = current.get(key)
        empty = {"id": key, "title": title(key), "group": MUSCLES[lift.main.split()[0]], "bodyweight": bool(lift.body),
                 "weight": None, "reps": None, "unit": None, "one_rep_max": None, "source": None, "at": None}
        if top is None:
            return empty
        estimate = None if lift.body else round(top.load / (LB if top.unit == "lb" else 1))
        return {**empty, "weight": top.weight or None, "reps": top.reps, "unit": top.unit, "one_rep_max": top.weight if top.reps == 1 and not lift.body else estimate,
                "source": top.source, "at": top.at}

    overall = int(sum(b[0] for b in best.values()) / len(best)) if best else None
    latest = weights[-1] if weights else None
    return {
        "profile": {"bodyweight": round(latest["kg"] / (LB if latest["unit"] == "lb" else 1), 1), "unit": latest["unit"], "standard": standard} if latest and standard else None,
        "ranks": RANKS, "overall": None if overall is None else RANKS[overall],
        "muscles": [row(*item) for item in MUSCLES.items()], "uncounted": uncounted,
        "maxes": [max_row(*item) for item in LIFTS.items()],
    }
