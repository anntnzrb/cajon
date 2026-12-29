#!/usr/bin/env bash
# Signs the app outside Nix and opens it, for a Mac without nix-darwin or Home Manager.
# The app adds itself to the login items when it is opened.
#
# CAJON_APP            the built cajon.app (the flake sets it)
# CAJON_SIGN_IDENTITY  the certificate in the keychain (default: cajon)
set -euo pipefail

app="${CAJON_APP:?CAJON_APP must be the path of a built cajon.app}"
identity="${CAJON_SIGN_IDENTITY:-cajon}"
target="$HOME/Applications/cajon.app"
here="$(dirname "$0")"

"$here/check-owner.sh"
"$here/quit.sh"
"$here/sign.sh" "$app" "$target" "$identity"
/usr/bin/open "$target"
echo "installed and opened $target"
echo "next: $target/Contents/MacOS/cajon doctor"
