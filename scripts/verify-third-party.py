#!/usr/bin/env python3
"""Compares every file in third_party/ with the official release by checksum: make verify

Nothing is downloaded: GitHub's public API returns the checksums, `git hash-object` counts the local ones.
The expected differences are listed in EXPECTED and explained in THIRD_PARTY.md.
"""
import json
import os
import subprocess
import sys
import urllib.request

SOURCES = [  # local folder, repository, commit
    ("chiaki-ng", "streetpea/chiaki-ng", "f30da0aaeb96fc0026cc03683153f682352e7d7c"),
    ("nanopb", "nanopb/nanopb", "160d4f09e5fabb2b66aa2dea32d4f38ace2c4b3f"),
    ("jerasure", "streetpea/jerasure", "505ccb4bc69eee8d7ea40a6089a056b99671134f"),
    ("gf-complete", "streetpea/gf-complete", "fa54a4670a5705c84abf6c24b92b0cd479625478"),
]
EXPECTED = {("chiaki-ng", file) for file in ("lib/src/takion.c", "lib/src/regist.c", "lib/src/ctrl.c", "lib/include/chiaki/ctrl.h",
                                                    "lib/src/packetstats.c", "lib/src/session.c", "lib/src/remote/holepunch.c",
                                                    "lib/src/takionsendbuffer.c", "lib/include/chiaki/takionsendbuffer.h")}


def upstream(repo, commit):
    url = f"https://api.github.com/repos/{repo}/git/trees/{commit}?recursive=1"
    request = urllib.request.Request(url, headers={"User-Agent": "third-party-check"})
    with urllib.request.urlopen(request, timeout=30) as answer:
        return {item["path"]: item["sha"] for item in json.load(answer)["tree"]}


def checksum(path):
    return subprocess.run(["git", "hash-object", "--no-filters", path], capture_output=True, text=True, check=True).stdout.strip()


root = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "third_party")
changed = set()
for name, repo, commit in SOURCES:
    official = upstream(repo, commit)
    count = 0
    for folder, _, files in os.walk(os.path.join(root, name)):
        for file in files:
            if file == ".DS_Store":
                continue
            path = os.path.join(folder, file)
            relative = os.path.relpath(path, os.path.join(root, name))
            count += 1
            if official.get(relative) != checksum(path):
                changed.add((name, relative))
    print(f"{name}: {count} files compared with {repo} at {commit[:8]}")

for name, file in sorted(changed):
    print(("expected change: " if (name, file) in EXPECTED else "UNEXPECTED CHANGE: ") + name + "/" + file)
sys.exit(changed != EXPECTED)
