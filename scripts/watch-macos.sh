#!/usr/bin/env bash
# Opens an issue for each macOS version that Apple lists, and adds each new build to it.
# macos.yml runs it every day. Running it again changes nothing.
#
# usage: watch-macos.sh [--print]
#   --print  show the builds to test, and leave GitHub alone
set -euo pipefail

feed="https://developer.apple.com/news/releases/rss/releases.rss"
guide="https://github.com/anntnzrb/cajon/blob/main/docs/macos-updates.md"

# One line for each build, the newest first, such as `27.4 26D5036l beta 1 v2`.
# The pattern also keeps anything else in the feed out of the commands and the issues.
builds="$(curl --fail --silent --show-error --location --retry 3 "$feed" |
  sed -nE 's/.*<title>macOS ([0-9]+(\.[0-9]+)+)( [A-Za-z0-9. ]+)? \(([0-9A-Za-z]+)\)<\/title>.*/\1 \4\3/p')"
released="$(awk 'NF == 2 { print $1 }' <<<"$builds" | sort -V | tail -1)"
if [ -z "$released" ]; then
  echo "error: no released macOS in $feed, so its format has changed." >&2
  exit 1
fi

# The last release, and every beta after it. The oldest first, so that the issues keep the order.
waiting="$(tail -r <<<"$builds" 2>/dev/null || tac <<<"$builds")"
waiting="$(while read -r version build kind; do
  if [ "$(printf '%s\n' "$released" "$version" | sort -V | head -1)" = "$released" ]; then
    echo "$version $build $kind"
  fi
done <<<"$waiting")"
if [ "${1:-}" = "--print" ]; then
  echo "$waiting"
  exit 0
fi

gh label create macos --force --color 1d76db \
  --description "A new macOS version to test" >/dev/null
while read -r version build kind; do
  title="macOS $version"
  line="\`$build\` is out: macOS $version${kind:+ $kind}."
  issue="$(gh issue list --label macos --state all --limit 500 --json number,title,state,body,comments |
    jq --compact-output --arg title "$title" 'map(select(.title == $title)) | first // empty')"
  if [ -z "$issue" ]; then
    notes="macos-$(cut -d. -f1,2 <<<"$version" | tr . _)-release-notes"
    gh issue create --title "$title" --label macos --assignee "$GITHUB_REPOSITORY_OWNER" --body "$line

Follow [the guide for a new macOS]($guide). It says how to test this version, where Apple describes the changes, and how to correct cajon.

[Release notes](https://developer.apple.com/documentation/macos-release-notes/$notes)"
  elif ! jq --exit-status --arg build "\`$build\`" \
    '[.body, .comments[].body] | any(contains($build))' <<<"$issue" >/dev/null; then
    number="$(jq .number <<<"$issue")"
    # A version that worked as a beta can break in the next build.
    if [ "$(jq --raw-output .state <<<"$issue")" = CLOSED ]; then gh issue reopen "$number"; fi
    gh issue comment "$number" --body "$line"
  fi
done <<<"$waiting"
