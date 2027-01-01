from test_api import READ, WRITE, client

from myday import strength


def workout(name, *sets, day="2026-01-05", unit="kg"):
    return {"starts_at": day + "T10:00:00Z", "created_at": day, "exercises": [{"name": name, "type": "strength", "unit": unit,
            "sets": [{"reps": r, "weight": w, "seconds": None, "distance": None} for r, w in sets]}]}


def rank(*workouts, weights=({"day": "2026-01-01", "kg": 80, "unit": "kg"},), standard="men"):
    result = strength.report(list(workouts), list(weights), standard, "2026-06-01")
    return result, {m["id"]: m for m in result["muscles"]}


def test_ranks_rise_and_never_fall():
    light, heavy = workout("Bench press", (1, 60)), workout("bench  press", (1, 120))
    _, m = rank(light)
    assert (m["chest"]["rank"], m["chest"]["progress"], m["triceps"]["rank"], m["quads"]["rank"]) == ("Novice", 0, "Newbie", None)
    assert m["chest"]["next"] == "Intermediate at about 92 kg for one rep"
    _, m = rank(light, heavy, workout("Bench press", (5, 40), day="2026-02-01"))
    assert m["chest"]["rank"] == "Advanced" and m["chest"]["best_at"] == "2026-01-05T10:00:00Z" and m["chest"]["best"] == "bench  press: 120 kg × 1 rep"
    # Gaining weight later does not change how an earlier lift is judged.
    _, later = rank(heavy, weights=({"day": "2026-01-01", "kg": 80, "unit": "kg"}, {"day": "2026-03-01", "kg": 110, "unit": "kg"}))
    assert later["chest"]["rank"] == "Advanced"
    result, m = rank(workout("Bench press", (1, 250)))
    assert m["chest"]["rank"] == "World class" and m["chest"]["next"] is None and m["chest"]["progress"] == 1


def test_what_counts():
    _, m = rank(workout("Pull-ups", (10, None)))
    assert m["lats"]["rank"] == "Novice" and m["lats"]["best"] == "Pull-ups: 10 reps" and m["lats"]["next"] == "Intermediate"
    result, m = rank(workout("Sled push", (5, 100)), workout("Back squat", (5, None)), workout("Deadlift", (1, 300), day="2026-07-01"))
    assert result["uncounted"] == ["Sled push"] and result["overall"] is None and not any(x["rank"] for x in m.values())
    assert strength.one_rep_max(100, 50, 12) == strength.one_rep_max(100, 12, 12)
    _, lb = rank(workout("Bench press", (1, 120 / strength.LB), unit="lb"))
    assert lb["chest"]["rank"] == "Advanced"
    _, women = rank(workout("Bench press", (1, 60)), standard="women")
    assert women["chest"]["level"] > 1


def test_every_lift_is_valid():
    for name, lift in strength.LIFTS.items():
        assert set((lift.main + " " + lift.helpers).split()) <= set(strength.MUSCLES), name
        assert all(lift.base in s for s in strength.STANDARDS.values())
    assert all(a in strength.LIFTS for a in strength.ALIASES.values())


def test_strength_api(tmp_path):
    url = "/api/v1/strength"
    with client(tmp_path) as c:
        empty = c.get(url, headers=READ).json()
        assert empty["profile"] is None and len(empty["muscles"]) == 13
        body = workout("Bench press", (5, 185), unit="lb")["exercises"]
        c.post("/api/v1/entries", headers=WRITE, json={"kind": "workout", "title": "Push", "exercises": body})
        assert c.get(url, headers=READ).json()["overall"] is None
        put = lambda **x: c.put(url + "/profile", headers=WRITE, json={"bodyweight": 180, "unit": "lb", "standard": "men", **x})
        assert put(bodyweight=25).status_code == 422 and put(standard="x").status_code == 422
        result = put().json()
        assert result["profile"] == {"bodyweight": 180, "unit": "lb", "standard": "men"}
        assert result["muscles"][0]["rank"] == "Intermediate"
        assert put(bodyweight=181.5).json()["profile"]["bodyweight"] == 181.5
