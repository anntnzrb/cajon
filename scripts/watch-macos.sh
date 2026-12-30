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
# GitHub lists a new issue only after some seconds, so read the list once and visit each version once.
issues="$(gh issue list --label macos --state all --limit 500 --json number,title,state,body,comments)"
versions="$(cut -d ' ' -f 1 <<<"$waiting" | sort -u -V)"
for version in $versions; do
  title="macOS $version"
  issue="$(jq --compact-output --arg title "$title" \
    'map(select(.title == $title)) | min_by(.number) // empty' <<<"$issues")"
  known="$(jq --raw-output '.body, .comments[].body' <<<"$issue")"
  news="$(while read -r other build kind; do
    if [ "$other" = "$version" ] && [[ "$known" != *"\`$build\`"* ]]; then
      echo "\`$build\` is out: macOS $version${kind:+ $kind}."
    fi
  done <<<"$waiting")"
  if [ -z "$issue" ]; then
    notes="macos-$(cut -d. -f1,2 <<<"$version" | tr . _)-release-notes"
    gh issue create --title "$title" --label macos --assignee "$GITHUB_REPOSITORY_OWNER" --body "$news

Follow [the guide for a new macOS]($guide). It says how to test this version, where Apple describes the changes, and how to correct cajon.

[Release notes](https://developer.apple.com/documentation/macos-release-notes/$notes)"
  elif [ -n "$news" ]; then
    number="$(jq .number <<<"$issue")"
    # A version that worked as a beta can break in the next build.
    if [ "$(jq --raw-output .state <<<"$issue")" = CLOSED ]; then gh issue reopen "$number"; fi
    gh issue comment "$number" --body "$news"
  fi
done
