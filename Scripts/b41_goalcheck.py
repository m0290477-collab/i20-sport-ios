#!/usr/bin/env python3
"""Build 41 check: lineup goal / assist counts from an ESPN soccer summary, same rule as LineupGoalCount (Swift).
Default game: ESPN 401882698 Real Sociedad 0-4 Real Madrid. Expected: Güler 1 goal + 2 assists, Diomande 1 assist,
Camavinga / Rüdiger / Vinícius Júnior 1 goal each; total goals == final score."""
import json, sys, urllib.request
ev = sys.argv[1] if len(sys.argv) > 1 else "401882698"
j = json.load(urllib.request.urlopen(f"https://site.api.espn.com/apis/site/v2/sports/soccer/esp.1/summary?event={ev}", timeout=20))
def goals(pl): return sum(1 for p in pl if p.get("scoringPlay") and not p.get("ownGoal") and (p.get("didScore") or ("didScore" not in p and not p.get("didAssist"))))
def assists(pl): return sum(1 for p in pl if p.get("scoringPlay") and p.get("didAssist") and not p.get("ownGoal"))
got = {}
for r in j["rosters"]:
    for p in r["roster"]:
        g, a = goals(p.get("plays", [])), assists(p.get("plays", []))
        if g or a: got[p["athlete"]["displayName"]] = (g, a)
print(got)
total = sum(g for g, _ in got.values())
score = sum(int(c["score"]) for c in j["header"]["competitions"][0]["competitors"])
own = sum(1 for k in j.get("keyEvents", []) if k.get("scoringPlay") and "own goal" in k["type"]["text"].lower())
assert total + own == score, (total, own, score)
if ev == "401882698":
    exp = {"Arda Güler": (1, 2), "Yan Diomande": (0, 1), "Eduardo Camavinga": (1, 0), "Antonio Rüdiger": (1, 0), "Vinícius Júnior": (1, 0)}
    assert got == exp, got
print("OK", ev, "goals", total, "own", own, "score", score)
