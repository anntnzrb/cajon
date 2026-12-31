#!/usr/bin/env bash
# Measures the idle work and memory of a running cajon, and fails above the limits.
#
# usage: check-usage.sh <pid> [memory MB] [instructions per second]
set -euo pipefail

if [ "$#" -lt 1 ] || [ "$#" -gt 3 ]; then
  echo "usage: check-usage.sh <pid> [memory MB] [instructions per second]" >&2
  exit 2
fi
pid="$1"
memory_limit_mb="${2:-30}"
instructions_limit="${3:-15000000}"

work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
cc -O2 -o "$work/usage" "$(dirname "$0")/usage.c"

# Wait for the app to settle after it starts and after the commands that set it up.
quiet=0
for _ in $(seq 60); do
  read -r instructions _ < <("$work/usage" "$pid" 1)
  if [ "$instructions" -le 50000000 ]; then
    quiet=1
    break
  fi
done
if [ "$quiet" = 0 ]; then
  echo "error: cajon did not become quiet within 60 seconds." >&2
  exit 1
fi

# The best of three, because an event of another app in between is not a regression. The memory
# counts at the end, when it is the most.
seconds=10
best_rate=
memory=0
for _ in 1 2 3; do
  read -r instructions memory < <("$work/usage" "$pid" "$seconds")
  if [ "$instructions" -eq 0 ]; then
    echo "error: the kernel counted no instructions, so this Mac cannot check them." >&2
    exit 1
  fi
  rate=$((instructions / seconds))
  if [ -z "$best_rate" ] || [ "$rate" -lt "$best_rate" ]; then
    best_rate="$rate"
  fi
done

memory_limit=$((memory_limit_mb * 1024 * 1024))
memory_mb="$(awk -v bytes="$memory" 'BEGIN { printf "%.1f", bytes / 1048576 }')"
rate_millions="$(awk -v rate="$best_rate" 'BEGIN { printf "%.1f", rate / 1000000 }')"
printf 'cajon uses %s MB and %s million instructions per second\n' "$memory_mb" "$rate_millions"

failed=0
if [ "$memory" -gt "$memory_limit" ]; then
  echo "error: cajon uses $memory_mb MB of memory, over the limit of $memory_limit_mb MB." >&2
  failed=1
fi
if [ "$best_rate" -gt "$instructions_limit" ]; then
  echo "error: cajon uses $rate_millions million instructions per second, over the limit of $instructions_limit." >&2
  failed=1
fi
exit "$failed"
