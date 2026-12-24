#!/usr/bin/env python3
"""Put mpv and the libraries it needs into one relocatable folder.

  <out>/mpv         the launcher (mpv-launcher.sh)
  <out>/bin/mpv     the program
  <out>/lib/        its libraries, found from the program ($ORIGIN)
  <out>/licenses/   the licence of every package the libraries come from
"""
import argparse
import glob
import json
import os
import shutil
import subprocess
import sys

# From the system, always: the C and C++ libraries, and what the graphics and
# sound drivers are built against (a second copy of these breaks them).
# scripts/build-linux.sh checks that the versions asked for are old enough.
SYSTEM = {
    "ld-linux-x86-64.so.2", "libc.so.6", "libm.so.6", "libpthread.so.0", "libdl.so.2", "librt.so.1",
    "libresolv.so.2", "libutil.so.1", "libstdc++.so.6", "libgcc_s.so.1",
    "libGL.so.1", "libEGL.so.1", "libGLX.so.0", "libOpenGL.so.0", "libGLdispatch.so.0", "libdrm.so.2",
    "libX11.so.6", "libX11-xcb.so.1", "libxcb.so.1", "libXext.so.6", "libXrandr.so.2", "libXfixes.so.3",
    "libXrender.so.1", "libasound.so.2",
}
SYSTEM_PREFIXES = ("libxcb-",)


def main():
    p = argparse.ArgumentParser()
    p.add_argument("--mpv", required=True)
    p.add_argument("--lib", action="append", required=True, help="library folder, the preferred one first")
    p.add_argument("--conda", required=True, help="the conda environment (for licences)")
    p.add_argument("--conda-pkgs", required=True, help="conda's package cache (for licences)")
    p.add_argument("--patchelf", required=True)
    p.add_argument("--strip", required=True)
    p.add_argument("--launcher", required=True)
    p.add_argument("--out", required=True, help="a new folder")
    a = p.parse_args()

    os.makedirs(a.out)
    for d in ("bin", "lib", "licenses"):
        os.mkdir(os.path.join(a.out, d))

    def needed(path):
        return subprocess.check_output([a.patchelf, "--print-needed", path], text=True).split()

    def find(name):
        for d in a.lib:
            f = os.path.join(d, name)
            if os.path.exists(f):
                return os.path.realpath(f)
        sys.exit(f"error: {name} is needed, but in none of {a.lib}")

    def install(src, dst, rpath):
        shutil.copyfile(src, dst)
        os.chmod(dst, 0o755)
        subprocess.check_call([a.strip, "--strip-unneeded", dst])
        subprocess.check_call([a.patchelf, "--set-rpath", rpath, dst])

    install(a.mpv, os.path.join(a.out, "bin", "mpv"), "$ORIGIN/../lib")
    todo, seen, sources, system = needed(a.mpv), set(), [], set()
    while todo:
        name = todo.pop()
        if name in seen:
            continue
        seen.add(name)
        if name in SYSTEM or name.startswith(SYSTEM_PREFIXES):
            system.add(name)
            continue
        src = find(name)
        sources.append(src)
        install(src, os.path.join(a.out, "lib", name), "$ORIGIN")
        todo += needed(src)

    shutil.copyfile(a.launcher, os.path.join(a.out, "mpv"))
    os.chmod(os.path.join(a.out, "mpv"), 0o755)

    # Which conda package each library is of, and its licence.
    owner = {}
    meta = os.path.join(a.conda, "conda-meta")
    for f in sorted(os.listdir(meta)):
        if f.endswith(".json"):
            with open(os.path.join(meta, f), encoding="utf-8") as fh:
                m = json.load(fh)
            for file in m.get("files", []):
                owner[file] = m
    rows = {}
    for src in sources:
        rel = os.path.relpath(src, os.path.realpath(a.conda))
        if rel in owner:
            m = owner[rel]
            rows[m["name"]] = (m["version"], m.get("license", ""), f'{m["name"]}-{m["version"]}-{m["build"]}')
    with open(os.path.join(a.out, "licenses", "LIBRARIES.txt"), "w", encoding="utf-8") as fh:
        for name, (version, lic, _) in sorted(rows.items()):
            fh.write(f"{name} {version}: {lic}\n")
    for name, (_, _, dist) in rows.items():
        found = glob.glob(os.path.join(a.conda_pkgs, "**", dist, "info", "licenses"), recursive=True)
        if not found:
            sys.exit(f"error: no licence text for {name}")
        shutil.copytree(found[0], os.path.join(a.out, "licenses", name))

    print("bundled:", " ".join(sorted(seen - system)))
    print("from the system:", " ".join(sorted(system)))


main()
