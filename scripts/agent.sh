#!/usr/bin/env bash
# Starts the app for launchd, after signing it again if the build or the identity changed.
# The nix-darwin and Home Manager modules run it. It signs here because the keychain is open in this session.
#
# usage: agent.sh <built cajon.app> <identity> [settings file]
set -euo pipefail

app="$1"
identity="$2"
target="$HOME/Applications/cajon.app"
program="$target/Contents/MacOS/cajon"

mkdir -p "$HOME/Library/Logs"
exec 2>>"$HOME/Library/Logs/cajon.log"

if [ "$(cat "$target/Contents/Resources/source" 2>/dev/null)" != "$app $identity" ] &&
  ! "$(dirname "$0")/sign.sh" "$app" "$target" "$identity"; then
  echo "error: cannot sign the new build, so the previous one starts, if there is one." >&2
fi

if [ ! -x "$program" ]; then
  # launchd would try again and again, and only the user can create the certificate.
  echo "error: there is no signed cajon.app to start." >&2
  exit 0
fi
exec "$program" run ${3:+--settings "$3"}
