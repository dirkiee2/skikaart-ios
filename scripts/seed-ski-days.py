#!/usr/bin/env python3
"""Zet drie fictieve skidagen in de app-map van een simulator, voor de schermtests.

Gebruik: seed-ski-days.py <skidag-ischgl.json> <Documents/skikaart van de app>
De punten hebben de vorm [ms vanaf het begin, lengte, breedte, hoogte, snelheid, nauwkeurigheid].
"""
import datetime
import json
import sys
from pathlib import Path

points = json.loads(Path(sys.argv[1]).read_text())
root = Path(sys.argv[2])
(root / "days").mkdir(parents=True, exist_ok=True)
dates = []
# Gisteren is de volledige dag en dus het record. De twee dagen ervoor stoppen eerder.
for back, part in ((1, 1.0), (2, 0.55), (3, 0.6)):
    start = (datetime.datetime.now() - datetime.timedelta(days=back)).replace(hour=9, minute=0, second=0, microsecond=0)
    ms = int(start.timestamp() * 1000)
    date = start.strftime("%Y-%m-%d")
    day = [[ms + p[0], *p[1:]] for p in points[: int(len(points) * part)]]
    (root / "days" / f"{date}.json").write_text(json.dumps({"date": date, "areaId": "7c2f2690d339", "points": day}))
    dates.append(date)
(root / "days-index.json").write_text(json.dumps(dates))
print("Fictieve skidagen:", ", ".join(dates))
