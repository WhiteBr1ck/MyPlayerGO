#!/usr/bin/env python3
"""Sets up Jellyfin or Emby through its HTTP API: the account test / test123,
the libraries, a collection. Can run again: what is there stays.

Usage: mediaserver-setup.py jellyfin|emby <lab folder>
"""
import json
import sys
import time
import urllib.error
import urllib.parse
import urllib.request

KIND, LAB = sys.argv[1], sys.argv[2]
BASE = {"jellyfin": "http://127.0.0.1:18096", "emby": "http://127.0.0.1:18196/emby"}[KIND]
USER, PASSWORD = "test", "test123"
token = ""


def call(method, path, body=None, ok_missing=False, **query):
    url = BASE + path
    if query:
        url += "?" + urllib.parse.urlencode(query)
    data = None if body is None else json.dumps(body).encode()
    auth = 'MediaBrowser Client="lab", Device="lab", DeviceId="lab-setup", Version="1"'
    if token:
        auth += f', Token="{token}"'
    req = urllib.request.Request(url, data=data if method != "POST" or data else b"", method=method)
    req.add_header("Content-Type", "application/json")
    req.add_header("X-Emby-Authorization" if KIND == "emby" else "Authorization", auth)
    if token and KIND == "emby":
        req.add_header("X-Emby-Token", token)
    try:
        with urllib.request.urlopen(req, timeout=120) as r:
            raw = r.read()
    except urllib.error.HTTPError as e:
        if ok_missing:
            return None
        sys.exit(f"{method} {path}: HTTP {e.code} {e.read()[:300]!r}")
    return json.loads(raw) if raw[:1] in (b"{", b"[") else raw


def sign_in():
    global token
    r = call("POST", "/Users/AuthenticateByName", {"Username": USER, "Pw": PASSWORD}, ok_missing=True)
    if r:
        token = r["AccessToken"]
        return r["User"]["Id"]


uid = sign_in()
if not uid:
    call("POST", "/Startup/Configuration", {"UICulture": "zh-CN", "MetadataCountryCode": "CN", "PreferredMetadataLanguage": "zh"})
    call("GET", "/Startup/User")
    call("POST", "/Startup/User", {"Name": USER, "Password": PASSWORD})
    call("POST", "/Startup/RemoteAccess", {"EnableRemoteAccess": False, "EnableAutomaticPortMapping": False})
    call("POST", "/Startup/Complete")
    uid = sign_in() or sys.exit("the new account can't sign in")
if KIND == "emby":
    call("POST", "/Startup/Complete", ok_missing=True)
config = call("GET", "/System/Configuration")
want = {"RunAtStartup": False, "IsStartupWizardCompleted": True} if KIND == "emby" else {"MinResumeDurationSeconds": 10, "MinResumePct": 2}
if any(config.get(k) != v for k, v in want.items()):
    call("POST", "/System/Configuration", {**config, **want})
print("account", USER, uid)

# Emby fetches nothing unless each kind says from where. Our clips are
# short: progress counts from ten seconds on.
emby_options = {
    "TypeOptions": [{"Type": t, "MetadataFetchers": ["TheMovieDb"], "MetadataFetcherOrder": ["TheMovieDb"],
                     "ImageFetchers": ["TheMovieDb", "Image Capture"], "ImageFetcherOrder": ["TheMovieDb", "Image Capture"]}
                    for t in ("Movie", "Series", "Season", "Episode")],
    "MinResumeDurationSeconds": 10,
}

have = {f["Name"] for f in call("GET", "/Library/VirtualFolders")}
libraries = [("电影", "movies", ["电影"]), ("剧集", "tvshows", ["剧集"]), ("动漫", "tvshows", ["动漫"]), ("音乐", "music", ["音乐"]), ("测试片", "homevideos", ["测试"])]
for name, kind, folders in libraries:
    if name in have:
        continue
    options = {"PathInfos": [{"Path": f"{LAB}/media/{f}"} for f in folders], "PreferredMetadataLanguage": "zh", "MetadataCountryCode": "CN",
               "EnableRealtimeMonitor": False, "EnableChapterImageExtraction": False, "EnableTrickplayImageExtraction": False}
    if KIND == "emby":
        options.update(emby_options)
    call("POST", "/Library/VirtualFolders", {"LibraryOptions": options}, name=name, collectionType=kind, refreshLibrary="false",
         **({"paths": options["PathInfos"][0]["Path"]} if KIND == "emby" else {}))
    print("library", name)

if KIND == "emby":  # libraries made without them, too
    for f in call("GET", "/Library/VirtualFolders"):
        if not f["LibraryOptions"].get("TypeOptions"):
            call("POST", "/Library/VirtualFolders/LibraryOptions", {"Id": f["ItemId"], "LibraryOptions": {**f["LibraryOptions"], **emby_options}})
            call("POST", f"/Items/{f['ItemId']}/Refresh", Recursive="true", MetadataRefreshMode="FullRefresh", ImageRefreshMode="FullRefresh", ReplaceAllMetadata="true")

call("POST", "/Library/Refresh")
print("scanning", end="", flush=True)
time.sleep(3)
for _ in range(400):
    task = [t for t in call("GET", "/ScheduledTasks") if t.get("Key") == "RefreshLibrary"][0]
    if task["State"] == "Idle":
        break
    print(".", end="", flush=True)
    time.sleep(3)
print()


def items(**q):
    return call("GET", f"/Users/{uid}/Items", Recursive="true", **q)["Items"]


# Emby fetches pictures and texts after the scan has ended: wait until
# nothing new has come for half a minute.
last, quiet = -1, 0
while quiet < 6:
    n = sum(1 for f in items(IncludeItemTypes="Movie,Series,Episode") if f.get("ImageTags", {}).get("Primary"))
    last, quiet = n, quiet + 1 if n == last else 0
    time.sleep(5)

films = items(IncludeItemTypes="Movie", Fields="ProviderIds,Path")
if not items(IncludeItemTypes="BoxSet"):
    pair = [f["Id"] for f in films if "/教父" in f.get("Path", "")]
    if pair:
        call("POST", "/Collections", Name="教父系列", Ids=",".join(pair))
        print("collection 教父系列,", len(pair), "films")
print("films", len(films), "with TMDB numbers", sum(1 for f in films if f.get("ProviderIds", {}).get("Tmdb")),
      "with posters", sum(1 for f in films if f.get("ImageTags", {}).get("Primary")))
for t in ("Series", "Season", "Episode", "MusicAlbum", "Audio", "Video"):
    l = items(IncludeItemTypes=t)
    print(t, len(l), "with pictures", sum(1 for f in l if f.get("ImageTags", {}).get("Primary")))
