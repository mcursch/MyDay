from test_api import READ, WRITE, client

URL = "/api/v1/habits"


def habits(c, today="2027-01-10"):
    return c.get(f"{URL}?today={today}", headers=READ).json()


def make(c, **fields):
    response = c.post(URL, headers=WRITE, json={"title": "Water", "icon": "water", "unit": "glasses", "target": 2, **fields})
    assert response.status_code == 201, response.text
    return response.json()["id"]


def log(c, habit, day, amount):
    assert c.put(f"{URL}/{habit}/days/{day}", headers=WRITE, json={"amount": amount}).status_code == 204


def test_habit_crud_and_validation(tmp_path):
    with client(tmp_path) as c:
        assert c.get(f"{URL}?today=2027-01-10").status_code == 401
        assert c.get(URL, headers=READ).status_code == 422
        assert habits(c) == {"streak": 0, "progress": {}, "habits": []}
        assert c.post(URL, headers=READ, json={"title": "No"}).status_code == 401
        for bad in ({"title": ""}, {"target": 0}, {"unit": "miles"}, {"icon": "<svg>"}):
            assert c.post(URL, headers=WRITE, json={"title": "Bad", **bad}).status_code == 422
        habit = make(c)
        assert c.put(f"{URL}/{habit}", headers=WRITE, json={"title": "Skincare", "unit": "once", "target": 9}).status_code == 204
        assert habits(c)["habits"] == [{"id": habit, "title": "Skincare", "icon": "star", "unit": "once", "target": 1, "streak": 0, "week": {}}]
        assert c.put(f"{URL}/missing/days/2027-01-10", headers=WRITE, json={"amount": 1}).status_code == 404
        assert c.put(f"{URL}/{habit}/days/someday", headers=WRITE, json={"amount": 1}).status_code == 422
        assert c.put(f"{URL}/{habit}/days/2027-01-10", headers=WRITE, json={"amount": -1}).status_code == 422
        log(c, habit, "2027-01-10", 1)
    with client(tmp_path) as c:
        assert habits(c)["habits"][0]["week"] == {"2027-01-10": {"amount": 1, "done": True}}
        assert c.delete(f"{URL}/{habit}", headers=WRITE).status_code == 204
        assert c.delete(f"{URL}/{habit}", headers=WRITE).status_code == 404
        assert habits(c) == {"streak": 0, "progress": {}, "habits": []}


def test_streaks(tmp_path):
    with client(tmp_path) as c:
        water, read = make(c), make(c, title="Read", unit="pages", target=10)
        for day in ("2027-01-06", "2027-01-08", "2027-01-09"):
            log(c, water, day, 2)
        log(c, water, "2027-01-10", 1)
        log(c, read, "2027-01-07", 12)
        seen = habits(c)
        # Today is unfinished, so it neither counts nor breaks the run.
        assert [h["streak"] for h in seen["habits"]] == [2, 0]
        assert seen["streak"] == 4
        assert habits(c, "2027-01-11")["streak"] == 0
        # Raising the goal leaves finished days finished.
        assert c.put(f"{URL}/{water}", headers=WRITE, json={"title": "Water", "unit": "glasses", "target": 8}).status_code == 204
        assert habits(c)["habits"][0]["streak"] == 2
        log(c, water, "2027-01-10", 8)
        assert habits(c)["habits"][0]["streak"] == 3
        log(c, water, "2027-01-09", 0)
        assert habits(c)["habits"][0]["streak"] == 1


def test_daily_progress_counts_each_habit_done(tmp_path):
    with client(tmp_path) as c:
        far = "2099-06-15"  # After both habits were added.
        water, read = make(c), make(c, title="Read", unit="pages", target=10)
        log(c, water, "2099-06-14", 2)
        log(c, water, far, 2)
        log(c, read, far, 9)
        assert habits(c, far)["progress"] == {"2099-06-14": {"done": 1, "total": 2}, far: {"done": 1, "total": 2}}
        log(c, read, far, 10)
        assert habits(c, far)["progress"][far] == {"done": 2, "total": 2}
        # Before a habit existed it was not missed; a day logged for it still counts.
        log(c, water, "2020-01-02", 2)
        assert habits(c, "2020-01-03")["progress"] == {"2020-01-02": {"done": 1, "total": 1}}
        # Only the last year is sent.
        assert "2020-01-02" not in habits(c, far)["progress"]
