#!/usr/bin/env python3
"""Puts the test user's watched marks on the lab's Jellyfin and Emby back.

Every test that plays something leaves its place there, and after some rounds
继续观看 and the next episode are others than the interface tests look for.
usage: reset-watched.py [jellyfin] [emby]     both when none is named"""
import json, sys, urllib.parse, urllib.request

BASE = {"jellyfin": "http://127.0.0.1:18096", "emby": "http://127.0.0.1:18196/emby"}
WHO = 'MediaBrowser Client="lab", Device="mac", DeviceId="lab-reset", Version="1"'
# The newest first, and how much of each was seen.
GOES_ON = [("银翼杀手2049", 0.5), ("2001太空漫游", 0.05)]
SEEN = [("庆余年", 1, 1), ("庆余年", 1, 2)]


def reset(kind):
    token = ""

    def call(method, path, body=None):
        r = urllib.request.Request(BASE[kind] + path, None if body is None else json.dumps(body).encode(), method=method)
        r.add_header("Content-Type", "application/json")
        r.add_header("Authorization", WHO + (f', Token="{token}"' if token else ""))
        r.add_header("X-Emby-Authorization", WHO)
        if token: r.add_header("X-Emby-Token", token)
        with urllib.request.urlopen(r, timeout=30) as a:
            b = a.read()
        return json.loads(b) if b else None

    s = call("POST", "/Users/AuthenticateByName", {"Username": "test", "Pw": "test123"})
    token, user = s["AccessToken"], s["User"]["Id"]
    q = urllib.parse.urlencode({"Recursive": "true", "IncludeItemTypes": "Movie,Episode,Video", "EnableUserData": "true", "Limit": 5000})
    every = call("GET", f"/Users/{user}/Items?{q}")["Items"]
    n = 0
    for i in every:
        d = i.get("UserData", {})
        if d.get("Played") or d.get("PlaybackPositionTicks", 0) > 0:
            call("DELETE", f"/Users/{user}/PlayedItems/{i['Id']}")
            n += 1
    for hour, (name, part) in enumerate(GOES_ON):
        for i in every:
            if i["Name"] == name and i.get("RunTimeTicks"):
                call("POST", f"/Users/{user}/Items/{i['Id']}/UserData",
                     {"PlaybackPositionTicks": int(i["RunTimeTicks"] * part), "Played": False, "LastPlayedDate": f"2026-12-20T{20 - hour:02d}:00:00.000Z"})
                break
    for i in every:
        if (i.get("SeriesName"), i.get("ParentIndexNumber"), i.get("IndexNumber")) in SEEN:
            call("POST", f"/Users/{user}/PlayedItems/{i['Id']}")
    on = call("GET", f"/Users/{user}/Items/Resume?Limit=20&Recursive=true")["Items"]
    print(f"{kind}: {n} marks taken away; 继续观看: {', '.join(i['Name'] for i in on)}")


for k in sys.argv[1:] or BASE:
    reset(k)
