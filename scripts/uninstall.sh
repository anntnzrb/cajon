#!/usr/bin/env bash
# Removes what install.sh and the app leave on this Mac: the app, its permission, its state,
# and its log. It moves the settings folder to the Trash, because the folder can hold programs.
# Your signing certificate stays.
set -euo pipefail

here="$(dirname "$0")"
data="$HOME/Library/Application Support/cajon"

# XDG_CONFIG_HOME counts only when it is absolute.
case "${XDG_CONFIG_HOME:-}" in
  /*) config="${XDG_CONFIG_HOME%/}" ;;
  *) config="$HOME/.config" ;;
esac
settings="$config/cajon"

"$here/check-owner.sh"
"$here/quit.sh"

# Only the app can return a window that it hid, and it needs its files for that.
if grep -q '"parked":true' "$data/state.json" 2>/dev/null &&
  grep -qF "$(/usr/sbin/sysctl -n kern.bootsessionuuid)" "$data/state.json"; then
  echo "error: some windows are still hidden in a corner, because cajon could not move them." >&2
  echo "       Allow cajon in System Settings, Privacy & Security, open it, and try again." >&2
  echo "       Or restart the Mac first." >&2
  exit 1
fi

# Only the app can remove its login item.
program="$HOME/Applications/cajon.app/Contents/MacOS/cajon"
if [ -x "$program" ]; then "$program" unregister || true; fi

for path in "$HOME/Applications/cajon.app" "$data" "$HOME/Library/Logs/cajon.log"; do
  if [ -e "$path" ]; then
    rm -rf "$path"
    echo "removed $path"
  fi
done

# A link goes alone, so the folder that it points to stays.
if [ -L "$settings" ]; then
  rm "$settings"
  echo "removed the link $settings"
elif [ -e "$settings" ]; then
  /usr/bin/trash -s "$settings"
  echo "moved $settings to the Trash"
fi
