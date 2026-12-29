#!/usr/bin/env bash
# Signs a copy of the app outside Nix.
#
# macOS ties the permission to control windows to the signature and the path. The same identity
# and the same path keep the permission after an update.
#
# usage: sign.sh <built Cajon.app> <new Cajon.app> <identity>
set -euo pipefail

app="$1"
copy="$2"
identity="$3"

if [ "$identity" != "-" ] &&
  ! /usr/bin/security find-identity -p codesigning | grep -F "\"$identity\"" >/dev/null; then
  echo "error: the keychain has no code signing certificate named '$identity'." >&2
  echo "       docs/install.md explains how to create one." >&2
  exit 1
fi

cp -R "$app" "$copy"
chmod -R u+w "$copy"
# The agent of the nix-darwin module compares this with the build that it wants.
mkdir -p "$copy/Contents/Resources"
echo "$app $identity" >"$copy/Contents/Resources/source"
/usr/bin/codesign --force --options runtime --timestamp=none --sign "$identity" "$copy"
/usr/bin/codesign --verify --strict "$copy"
