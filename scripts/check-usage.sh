#!/usr/bin/env bash
# Measures the idle work and the memory of a running cajon, and fails above the limits.
#
# usage: check-usage.sh <pid> <memory in MB> <processor time in microseconds per second>
set -euo pipefail

pid="$1"
memory_limit="$2"
time_limit="$3"

work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
cc -O2 -o "$work/usage" "$(dirname "$0")/usage.c"

# The start and the commands before this are not idle work.
sleep 15

# The best of three, because an event of another app in between is not a regression. The memory
# counts when it is the most.
seconds=20
best=
most=0
for _ in 1 2 3; do
  line="$("$work/usage" "$pid" "$seconds")"
  read -r time memory <<<"$line"
  if [ "$time" -eq 0 ] || [ "$memory" -eq 0 ]; then
    echo "error: it used no processor time or no memory, so it does not run as it should." >&2
    exit 1
  fi
  time=$((time / seconds))
  if [ -z "$best" ] || [ "$time" -lt "$best" ]; then best="$time"; fi
  if [ "$memory" -gt "$most" ]; then most="$memory"; fi
done
memory=$(((most + 1048575) / 1048576))
echo "cajon uses $memory MB, and $best microseconds of processor time per second when idle"

failed=0
if [ "$memory" -gt "$memory_limit" ]; then
  echo "error: the limit for the memory is $memory_limit MB. Raise it in ci.yml only on purpose." >&2
  failed=1
fi
if [ "$best" -gt "$time_limit" ]; then
  echo "error: the limit for the processor time is $time_limit. Raise it in ci.yml only on purpose." >&2
  failed=1
fi
exit "$failed"
