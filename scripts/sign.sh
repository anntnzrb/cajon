#!/usr/bin/env bash
# Puts a signed copy of the app outside Nix.
#
# macOS ties the permission to control windows to the signature. The same identity keeps the
# permission after an update.
#
# usage: sign.sh <built cajon.app> <new cajon.app> <identity>
set -euo pipefail

app="$1"
target="$2"
identity="$3"

if [ "$identity" != "-" ] &&
  ! /usr/bin/security find-identity -p codesigning | grep -F "\"$identity\"" >/dev/null; then
  echo "error: the keychain has no code signing certificate named '$identity'." >&2
  echo "       docs/install.md explains how to create one." >&2
  exit 1
fi

# On the same volume, so the last step only renames.
mkdir -p "$(dirname "$target")"
staging="$(mktemp -d "$(dirname "$target")/.cajon.XXXXXX")"
trap 'rm -rf "$staging"' EXIT
copy="$staging/cajon.app"
cp -R "$app" "$copy"
chmod -R u+w "$copy"
# agent.sh compares this with the build that it wants.
mkdir -p "$copy/Contents/Resources"
echo "$app $identity" >"$copy/Contents/Resources/source"
/usr/bin/codesign --force --options runtime --timestamp=none --sign "$identity" "$copy"
/usr/bin/codesign --verify --strict "$copy"

if [ -e "$target" ]; then mv "$target" "$staging/old.app"; fi
if ! mv "$copy" "$target"; then
  if [ -e "$staging/old.app" ]; then mv "$staging/old.app" "$target"; fi
  exit 1
fi
