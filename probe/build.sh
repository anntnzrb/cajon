#!/usr/bin/env bash
# build.sh <source worktree> <name>: builds lean-bench from a copy, so the worktree stays clean.
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"; dst="$here/build/$2"; mkdir -p "$dst" "$here/bin"
rsync -a --delete --exclude .build --exclude .git "$1/" "$dst/"
mkdir -p "$dst/Tests/LeanBench" "$dst/Tests/LeanCount/include"
cp "$here/harness/main.swift" "$dst/Tests/LeanBench/"; cp "$here/harness/LeanCount.c" "$dst/Tests/LeanCount/"; cp "$here/harness/LeanCount.h" "$dst/Tests/LeanCount/include/"
python3 - "$dst/Package.swift" <<'P'
import sys
p=sys.argv[1]; s=open(p).read(); i=s.rindex("    ]\n)")
s=s[:i]+'''        .target(name: "LeanCount", path: "Tests/LeanCount"),
        .executableTarget(name: "lean-bench", dependencies: ["CajonCore", "CajonMac", "CajonProtocol", "LeanCount"], path: "Tests/LeanBench", swiftSettings: [.defaultIsolation(MainActor.self)]),
'''+s[i:]
open(p,"w").write(s)
P
cd "$dst"; ${SWIFT:-swift} build -c release -j 4 -Xswiftc -Osize -Xswiftc -enable-testing --product lean-bench 2>&1 | grep -v '^\[' | tail -30
cp "$(${SWIFT:-swift} build -c release -Xswiftc -Osize -Xswiftc -enable-testing --show-bin-path )/lean-bench" "$here/bin/$2"