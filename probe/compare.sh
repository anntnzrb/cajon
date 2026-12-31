#!/usr/bin/env bash
# Runs the same workloads for each commit of probe/refs, one at a time and in turns.
set -uo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
cd "$here/.."
names=()
while read -r name _; do names+=("$name"); done < probe/refs

for name in "${names[@]}"; do
  app="built-$name/Applications/cajon.app"
  echo "SIZE $name program $(stat -Lf %z "$app/Contents/MacOS/cajon") app $(find -L "$app" -type f -exec cat {} + | wc -c)"
done
for round in 1 2 3; do
  for name in "${names[@]}"; do
    for command in --version guide; do
      echo "CLIENT $name $command $(./startup 200 "built-$name/bin/cajon" "$command")"
    done
  done
done
for round in 1 2 3; do
  for name in "${names[@]}"; do
    for workload in idle switch same state event start; do
      runs=100
      case "$workload" in switch | event | start) runs=30 ;; esac
      echo "INNER $name $(probe/bin/"$name" "$workload" --windows 20 --runs "$runs" --journal 1000 2>&1 | tail -1)"
    done
  done
done
for round in 1 2 3; do
  for name in "${names[@]}"; do
    scripts/agent.sh "$PWD/built-$name/Applications/cajon.app" - &
    agent=$!
    for _ in $(seq 30); do "built-$name/bin/cajon" state > /dev/null 2>&1 && break; sleep 1; done
    PATH="$PWD/built-$name/bin:$PATH" .build/release/bench cajon --windows 20 --switches 100 2>&1 | sed "s/^/REAL $name /"
    echo "CLIENT $name state $(./startup 200 "built-$name/bin/cajon" state --json)"
    pid="$(pgrep -x cajon)"
    sleep 10
    echo "IDLE $name $(./usage "$pid" 20)"
    echo "JOURNAL $name $(jq -s -c '[.[] | select(.trigger | startswith("workspace bench"))] | {n: length, ms: ([.[].ms] | sort | .[length / 2 | floor]), calls: ([.[] | [.calls[].ms] | add] | sort | .[length / 2 | floor])}' ~/Library/"Application Support"/cajon/journal.jsonl)"
    pkill -x cajon
    wait "$agent"
    rm -rf ~/Library/"Application Support"/cajon
  done
done