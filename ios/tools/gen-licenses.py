#!/usr/bin/env python3
"""Writes App/Resources/Licenses.json (关于, 致谢): what is in the iOS app and
under which licence. usage: gen-licenses.py <SwiftPM checkouts> <libass folder>
Kubai's licence is read from frontend/node_modules ($KUBAI_LICENSE: another
file); the sources of the Rust crates are fetched into $MPG_CRATES_DIR
(ios/build/crates) and checked.
"""
import hashlib, json, os, re, subprocess, sys, tarfile, urllib.request

here = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
spm, ass = sys.argv[1:3]
out = []

def read(*p):
    with open(os.path.join(*p), encoding="utf-8", errors="replace") as f:
        return f.read().strip() + "\n"

def add(name, licence, url, text):
    out.append({"name": name, "license": licence, "url": url, "text": text})

def pin(name):
    r = json.load(open(os.path.join(here, "Packages/PlayerEngine/Package.resolved")))
    return next(p["state"]["version"] for p in r["pins"] if p["identity"] == name.lower())

root = os.path.dirname(here)
add("MyPlayerGO", "GPL-3.0-or-later", "https://github.com/WhiteBr1ck/MyPlayerGO", read(root, "LICENSE"))
v = pin("AetherEngine")
engine = read(spm, "AetherEngine/LICENSE")
add(f"AetherEngine {v}", "LGPL-3.0 with App Store exception", f"https://github.com/superuser404notfound/AetherEngine/tree/{v}", engine)
v = pin("FFmpegBuild")
build = f"https://github.com/superuser404notfound/FFmpegBuild/tree/{v}"
folder = os.path.join(spm, "FFmpegBuild/LICENSES")
for name, licence, files in [
    ("FFmpeg", "LGPL-2.1-or-later", ["LGPL-2.1.txt"]), ("dav1d", "BSD-2-Clause", ["dav1d.BSD-2-Clause.txt"]),
    ("zimg", "WTFPL", ["zimg.WTFPL.txt"]), ("libzvbi", "LGPL-2.0-or-later", ["LGPL-2.1.txt", "libzvbi-ure.MIT.txt"])]:
    add(name, licence, build, "\n\n".join(read(folder, f) for f in files))
v = pin("LibDovi")
add(f"libdovi (LibDovi {v})", "MIT", f"https://github.com/superuser404notfound/LibDovi/tree/{v}", read(spm, "LibDovi/LICENSE"))


# What libdovi.a is made of. LibDovi writes down with each build what cargo put
# into it, and the lock file with every checksum; procedural macros run in the
# compiler and are in no library.
crates_dir = os.environ.get("MPG_CRATES_DIR") or os.path.join(here, "build", "crates")
RUST = "ac68faa20c58cbccd01ee7208bf3b6e93a7d7f96"  # 1.96.0, as BUILD-INFO.txt has it
RUST_FILES = {  # of that commit, with their SHA-256
    "library/Cargo.lock": "c7fbe8811bd7b2a3737deb1bc5d1ec2ee6d631bc00221d3d8a58d05814b3e965",
    "LICENSE-MIT": "b71bd43a069ca0641a9ecfe585ca7b3c53b5cc1608f8b68321168698e28b5ea1",
    "library/compiler-builtins/LICENSE.txt": "ab6eec6caf0fa5775e411c7a8bc6a45c4ef2956b0980b157ab74fc5cd62a928b",
    "LICENSES/Unicode-3.0.txt": "f5062c9a188d81dfe66b56db4182dcf9e4b17c0d9b0d311a8e20b3a1b075c443",
}
# The crates of Rust's own library that are in the archive (`ar -t libdovi.a`).
STD_CRATES = ["addr2line", "adler2", "cfg-if", "gimli", "hashbrown", "libc", "memchr", "miniz_oxide", "object", "rustc-demangle"]

def fetched(url, name, sha):
    f = os.path.join(crates_dir, name)
    if not os.path.exists(f):
        os.makedirs(crates_dir, exist_ok=True)
        ask = urllib.request.Request(url, headers={"User-Agent": "MyPlayerGO gen-licenses (https://github.com/WhiteBr1ck/MyPlayerGO)"})
        with urllib.request.urlopen(ask, timeout=60) as r: data = r.read()
        with open(f, "wb") as o: o.write(data)
    data = open(f, "rb").read()
    if hashlib.sha256(data).hexdigest() != sha: sys.exit(f"{f} isn't what it should be")
    return f

def rust(path):
    return fetched(f"https://raw.githubusercontent.com/rust-lang/rust/{RUST}/{path}", "rust-1.96.0-" + path.replace("/", "_"), RUST_FILES[path])

def locked(lock):
    out = {}
    for p in lock.split("[[package]]")[1:]:
        v = dict(re.findall(r'^(name|version|checksum) = "([^"]+)"', p, re.M))
        out[v["name"], v["version"]] = v.get("checksum")
    return out

def crate(name, version, sha):
    """The licence a crate names, and the text it is used under here."""
    f = fetched(f"https://static.crates.io/crates/{name}/{name}-{version}.crate", f"{name}-{version}.crate", sha)
    with tarfile.open(f) as t:  # only read, never unpacked
        top = f"{name}-{version}/"
        files = {m.name[len(top):]: m for m in t.getmembers() if m.isfile() and m.name.startswith(top)}
        text = lambda n: t.extractfile(files[n]).read().decode("utf-8", "replace").strip() + "\n"
        m = re.search(r'^license = "([^"]+)"', text("Cargo.toml"), re.M)
        if not m: sys.exit(f"{name} {version} names no licence")
        licence = m.group(1).replace("/", " OR ")
        choices = {x.strip(" ()") for x in licence.split(" OR ")}
        if "MIT" not in choices: sys.exit(f"{name} {version}: {licence}: look at it")
        own = [n for n in sorted(files) if re.match(r"(?i)(LICENSES/[^/]+$|(licen[cs]e|copying|copyright)[^/]*$)", n)]
        mit = [n for n in own if "Permission is hereby granted" in re.sub(r"\s+", " ", text(n))]
        if not mit: sys.exit(f"{name} {version}: no text of the MIT licence among {own}")
        notes = [n for n in own if re.match(r"(?i)copyright", n) and n not in mit]
        out = "\n".join(text(n) for n in notes + mit[:1])
        if not re.search(r"(?i)copyright (?!notice|holders)[^<\n]*\w", out):  # the text names nobody
            who = re.search(r"^authors = \[(.*?)\]", text("Cargo.toml"), re.M | re.S)
            who = [re.sub(r"\s*<[^>]*>", "", x) for x in re.findall(r'"([^"]+)"', who.group(1))] if who else []
            out = ("By " + ", ".join(who) + "\n\n" if who else f"By the authors of {name}\n\n") + out
        return licence, out

info = read(spm, "LibDovi/BUILD-INFO.txt")
if RUST not in info: sys.exit("LibDovi was built with another Rust: look at RUST and STD_CRATES again")
tree, skip = [], None
for line in info[info.index("## Resolved dependencies"):info.index("## Shipped files")].splitlines():
    m = re.match(r"^([│ ├└─]*)([a-z0-9_-]+) v([0-9.]+)(.*)$", line)
    if not m or m.group(2) == "dolby_vision": continue
    depth = len(m.group(1))
    if skip is not None and depth > skip: continue
    skip = depth if "(proc-macro)" in m.group(4) else None
    if skip is None and (m.group(2), m.group(3)) not in tree: tree.append((m.group(2), m.group(3)))
if not tree: sys.exit("no crates in BUILD-INFO.txt")
lock = locked(read(spm, "LibDovi/BUILD-INFO.Cargo.lock"))
std = locked(read(rust("library/Cargo.lock")))
found = {k: lock[k] for k in tree} | {k: std[k] for k in std if k[0] in STD_CRATES}
if {k[0] for k in std} & set(STD_CRATES) != set(STD_CRATES): sys.exit("a crate of Rust's library is missing in its lock file")
for (name, version), sha in sorted(found.items()):
    licence, text = crate(name, version, sha)
    add(f"{name} {version}", licence, f"https://crates.io/crates/{name}/{version}", text)
add("Rust standard library 1.96.0", "MIT OR Apache-2.0", "https://github.com/rust-lang/rust", "Copyright (c) The Rust Project Developers (see https://thanks.rust-lang.org)\nCopyright (c) 2014 Alex Crichton (backtrace)\nCopyright (c) 2019 The Crossbeam Project Developers (std::sync::mpmc)\n\n" + read(rust("LICENSE-MIT"))
    + "\nThe tables of Unicode in it:\n\n" + read(rust("LICENSES/Unicode-3.0.txt")))
add("compiler-builtins 0.1.160", "MIT AND Apache-2.0 WITH LLVM-exception", "https://github.com/rust-lang/compiler-builtins", read(rust("library/compiler-builtins/LICENSE.txt")))

def anime4k():
    d = os.path.join(spm, "AetherEngine/Sources/AetherEngine/Video/Metal/LineArt")
    for f in sorted(os.listdir(d)):
        lines = [l[2:].strip() for l in read(d, f).splitlines()[:60] if l.startswith("//")]
        text = "\n".join(lines)
        if "Permission is hereby granted" in text:
            return text[text.index("MIT License") if "MIT License" in text else 0:]
    sys.exit("no Anime4K notice")
add("Anime4K", "MIT", "https://github.com/bloc97/Anime4K", anime4k())
add("libass 0.17.5", "ISC", "https://github.com/libass/libass", read(ass, "libass/COPYING"))
add("FreeType 2.15.0", "FreeType License", "https://freetype.org", read(ass, "freetype/docs/FTL.TXT"))
add("HarfBuzz 15.2.0", "MIT", "https://github.com/harfbuzz/harfbuzz", read(ass, "harfbuzz/COPYING"))
add("libunibreak 6.1", "zlib", "https://github.com/adah1972/libunibreak", read(ass, "libunibreak/LICENCE"))
add("FriBidi 1.0.18", "LGPL-2.1-or-later", "https://github.com/fribidi/fribidi", read(ass, "fribidi/COPYING"))
kubai = os.environ.get("KUBAI_LICENSE") or os.path.join(root, "frontend/node_modules/kubai-icons-react/LICENSE")
add("Kubai Icons", "MIT", "https://www.npmjs.com/package/kubai-icons-react", read(kubai))

# The Go modules the archive is made of.
env = dict(os.environ, GOOS="ios", GOARCH="arm64", CGO_ENABLED="1")
mods = subprocess.run(["go", "list", "-deps", "-f", "{{with .Module}}{{if not .Main}}{{.Path}} {{.Version}} {{.Dir}}{{end}}{{end}}", "."],
                      cwd=os.path.join(here, "backend"), env=env, capture_output=True, text=True, check=True).stdout
goroot = subprocess.run(["go", "env", "GOROOT", "GOVERSION"], capture_output=True, text=True, check=True).stdout.split()
add(f"Go {goroot[1][2:]}", "BSD-3-Clause", "https://go.dev", read(goroot[0], "LICENSE"))

def kind(t):
    t = re.sub(r"\s+", " ", t)
    if "Apache License" in t: return "Apache-2.0"
    if "Mozilla Public License" in t: return "MPL-2.0"
    if "Permission is hereby granted" in t: return "MIT"
    if "Permission to use, copy, modify" in t: return "ISC"
    if "Redistribution and use" in t: return "BSD-3-Clause" if re.search(r"[Nn]either the name", t) else "BSD-2-Clause"
    sys.exit("unknown licence: " + t[:200])

for line in sorted(set(mods.split("\n"))):
    if not line or line.startswith("github.com/WhiteBr1ck/") or line.startswith("github.com/egoist/mygo "):
        continue
    path, version, folder = line.split(" ", 2)
    f = next((x for x in sorted(os.listdir(folder)) if re.match(r"(?i)(licen[cs]e|copying)", x)), None)
    if not f:
        sys.exit("no licence in " + folder)
    text = read(folder, f)
    add(f"{path} {version}", kind(text), "https://pkg.go.dev/" + path, text)

with open(os.path.join(here, "App/Resources/Licenses.json"), "w", encoding="utf-8") as f:
    json.dump(out, f, ensure_ascii=False, indent=0)
    f.write("\n")
for o in out: print(f"| {o['name']} | {o['license']} | {o['url']} |")
