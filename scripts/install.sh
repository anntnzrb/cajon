#!/usr/bin/env bash
# Signs the app outside Nix and starts it at login, for a Mac without nix-darwin or Home Manager.
#
# usage: install.sh [--no-start]
#
# CAJON_APP            the built cajon.app (the flake sets it)
# CAJON_SIGN_IDENTITY  the certificate in the keychain (default: cajon)
set -euo pipefail

app="${CAJON_APP:?CAJON_APP must be the path of a built cajon.app}"
identity="${CAJON_SIGN_IDENTITY:-cajon}"
label="io.github.anntnzrb.cajon"
target="$HOME/Applications/cajon.app"
program="$target/Contents/MacOS/cajon"
agent="$HOME/Library/LaunchAgents/$label.plist"
start=true

case "${1:-}" in
  "") ;;
  --no-start) start=false ;;
  *)
    echo "usage: install.sh [--no-start]" >&2
    exit 2
    ;;
esac

staging="$(mktemp -d)"
trap 'rm -rf "$staging"' EXIT
"$(dirname "$0")/sign.sh" "$app" "$staging/cajon.app" "$identity"

# Quitting returns every window to the screen.
if $start; then
  /bin/launchctl bootout "gui/$(id -u)/$label" 2>/dev/null || true
fi

mkdir -p "$HOME/Applications" "$HOME/Library/LaunchAgents" "$HOME/Library/Logs"
rm -rf "$target"
mv "$staging/cajon.app" "$target"

cat >"$agent" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
	<key>Label</key>
	<string>$label</string>
	<key>ProgramArguments</key>
	<array>
		<string>$program</string>
		<string>run</string>
	</array>
	<key>RunAtLoad</key>
	<true/>
	<key>KeepAlive</key>
	<dict>
		<key>SuccessfulExit</key>
		<false/>
	</dict>
	<key>LimitLoadToSessionType</key>
	<string>Aqua</string>
	<key>ProcessType</key>
	<string>Interactive</string>
	<key>StandardErrorPath</key>
	<string>$HOME/Library/Logs/cajon.log</string>
</dict>
</plist>
PLIST
/usr/bin/plutil -lint "$agent" >/dev/null
echo "installed $target"

if $start; then
  # The old copy can need a moment to return its windows.
  for attempt in 1 2 3 4 5; do
    if /bin/launchctl bootstrap "gui/$(id -u)" "$agent"; then break; fi
    if [ "$attempt" = 5 ]; then exit 1; fi
    sleep 1
  done
  echo "started. Run: $program doctor"
fi
