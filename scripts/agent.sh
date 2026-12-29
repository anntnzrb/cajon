#!/usr/bin/env bash
# Starts the app for launchd, after signing it again if the build or the identity changed.
# The nix-darwin and Home Manager modules run it. It signs here because the keychain is open in this session.
#
# usage: agent.sh <built cajon.app> <identity>
set -euo pipefail

app="$1"
identity="$2"
target="$HOME/Applications/cajon.app"

mkdir -p "$HOME/Applications" "$HOME/Library/Logs"
exec 2>>"$HOME/Library/Logs/cajon.log"

if [ "$(cat "$target/Contents/Resources/source" 2>/dev/null)" != "$app $identity" ]; then
  staging="$(mktemp -d)"
  if "$(dirname "$0")/sign.sh" "$app" "$staging/cajon.app" "$identity"; then
    rm -rf "$target"
    mv "$staging/cajon.app" "$target"
  elif [ -d "$target" ]; then
    echo "error: cannot sign the new build, so the previous one starts." >&2
  fi
  rm -rf "$staging"
fi

exec "$target/Contents/MacOS/cajon" run
