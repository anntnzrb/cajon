#!/usr/bin/env bash
# Where does the time of `cajon workspace` go?
set -uo pipefail
cd "$(dirname "$0")/.."
cajon="$PWD/built-base/bin/cajon"
scripts/agent.sh "$PWD/built-base/Applications/cajon.app" - &
for _ in $(seq 30); do "$cajon" state > /dev/null 2>&1 && break; sleep 1; done
for count in 2 20; do
  .build/release/bench windows "$count" & owner=$!
  sleep 5
  ids=($("$cajon" state --json | jq -r --argjson pid "$owner" '.windows[] | select(.pid == $pid) | .id'))
  echo "WINDOWS ${#ids[@]}"
  for i in "${!ids[@]}"; do "$cajon" send "w$((i % 2))" --window "${ids[$i]}" > /dev/null; done
  sleep 2
  for i in 1 2 3 4 5 6; do
    echo "DIAG $count workspace $(./once "$cajon" workspace "w$((i % 2))" --json)"
    echo "DIAG $count state-after $(./once "$cajon" state --json)"
    sleep 1
    echo "DIAG $count state-quiet $(./once "$cajon" state --json)"
    echo "DIAG $count same $(./once "$cajon" workspace "w$((i % 2))" --json)"
    sleep 1
  done
  pid="$(pgrep -x cajon)"
  sample "$pid" 6 1 -file "cajon-$count.sample" > /dev/null 2>&1 &
  sample "$owner" 6 1 -file "owner-$count.sample" > /dev/null 2>&1 &
  sleep 1
  for i in $(seq 12); do "$cajon" workspace "w$((i % 2))" > /dev/null; sleep 0.1; done
  wait %+ 2> /dev/null; sleep 4
  echo "=== cajon $count"; python3 probe/tree.py "cajon-$count.sample" 'ControlClient|Runner.answer' 2 2
  echo "=== owner $count"; python3 probe/tree.py "owner-$count.sample" 'Main Thread|start ' 3 14
  kill "$owner"; sleep 2
done
"$cajon" events --last 6 --debug --json | jq -c '{trigger, ms, calls: [.calls[] | "\(.call) \(.ms)"]}'
pkill -x cajon
exit 0