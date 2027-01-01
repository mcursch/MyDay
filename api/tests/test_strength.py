from test_api import READ, WRITE, client

from myday import strength


def workout(name, *sets, day="2026-01-05", unit="kg"):
    return {"starts_at": day + "T10:00:00Z", "created_at": day + "T11:00:00Z", "exercises": [{"name": name, "type": "strength", "unit": unit,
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


def entered(lift, weight, at="2026-02-01T12:00:00.000000Z", reps=1, unit="kg"):
    return {"lift": lift, "weight": weight, "reps": reps, "unit": unit, "set_at": at}


def top(maxes, *workouts, lift="bench press"):
    result = strength.report(list(workouts), [{"day": "2026-01-01", "kg": 80, "unit": "kg"}], "men", "2026-06-01", maxes)
    return next(m for m in result["maxes"] if m["id"] == lift), {m["id"]: m for m in result["muscles"]}


def test_entered_max_replaces_logs_until_beaten():
    earlier, lighter, heavier = workout("Bench press", (1, 150)), workout("Bench press", (1, 95), day="2026-03-01"), workout("Bench press", (5, 110), day="2026-03-02")
    found, muscles = top([entered("bench press", 100)], earlier, lighter)
    assert (found["one_rep_max"], found["source"]) == (100, "set") and muscles["chest"]["rank"] == "Intermediate"
    found, muscles = top([entered("bench press", 100)], earlier, lighter, heavier)
    assert (found["one_rep_max"], found["source"], found["weight"], found["reps"]) == (128, "log", 110, 5) and muscles["chest"]["rank"] == "Advanced"
    # Equal is not better, in either unit.
    assert top([entered("bench press", 100)], workout("Bench press", (1, 100), day="2026-03-01"))[0]["source"] == "set"
    assert top([entered("bench press", 225, unit="lb")], workout("Bench press", (1, 225 * strength.LB), day="2026-03-01"))[0]["source"] == "set"
    # A past workout written down after the max was entered still counts.
    late = {**workout("Bench press", (1, 130)), "created_at": "2026-02-02T00:00:00Z"}
    assert top([entered("bench press", 100)], late)[0]["source"] == "log"
    # No entered max: the best log is used.
    assert top([], earlier, lighter)[0]["one_rep_max"] == 150


def test_bodyweight_max_uses_reps():
    found, muscles = top([entered("pull-up", None, reps=10)], workout("Pull-up", (8, None), day="2026-03-01"), lift="pull-up")
    assert (found["reps"], found["source"], found["one_rep_max"]) == (10, "set", None) and muscles["lats"]["rank"] == "Novice"
    assert top([entered("pull-up", None, reps=10)], workout("Pull-up", (12, None), day="2026-03-01"), lift="pull-up")[0]["reps"] == 12


def test_max_api(tmp_path):
    url = "/api/v1/strength/maxes/"
    with client(tmp_path) as c:
        put = lambda lift, **body: c.put(url + lift, headers=WRITE, json=body)
        get = lambda r, lift: next(m for m in r.json()["maxes"] if m["id"] == lift)
        assert put("sled push", weight=5, unit="lb").status_code == 404
        assert put("bench press", unit="lb").status_code == 422 and put("bench press", weight=0, unit="lb").status_code == 422
        assert get(put("bench press", weight=225, unit="lb"), "bench press")["one_rep_max"] == 225
        assert get(put("pull-up", reps=9, unit="lb"), "pull-up")["reps"] == 9
        body = workout("Bench press", (1, 230), unit="lb")["exercises"]
        c.post("/api/v1/entries", headers=WRITE, json={"kind": "workout", "title": "PR", "exercises": body})
        assert get(c.get("/api/v1/strength", headers=READ), "bench press")["one_rep_max"] == 230
        assert get(c.delete(url + "pull-up", headers=WRITE), "pull-up")["source"] is None


def test_entered_max_can_be_several_reps():
    known = [entered("bench press", 225, reps=2, unit="lb")]
    day = lambda *sets: workout("Bench press", *sets, day="2026-03-01", unit="lb")
    found = top(known, day((1, 225)))[0]
    assert (found["weight"], found["reps"], found["one_rep_max"], found["source"]) == (225, 2, 240, "set")
    assert top(known, day((3, 225)))[0]["source"] == "log"
