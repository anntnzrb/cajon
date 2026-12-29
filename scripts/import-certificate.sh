#!/usr/bin/env bash
# Puts a certificate into a new keychain on a CI machine, where codesign can use it without a dialog.
# The password comes from CERTIFICATE_PASSWORD.
#
# usage: import-certificate.sh <.p12 file>
set -euo pipefail

: "${CI:?only for a CI machine, because it changes the keychain search list}"
: "${CERTIFICATE_PASSWORD:?}"
keychain="${RUNNER_TEMP:?}/signing.keychain-db"
password="$(uuidgen)"
security create-keychain -p "$password" "$keychain"
security set-keychain-settings "$keychain"
security unlock-keychain -p "$password" "$keychain"
security import "$1" -k "$keychain" -P "$CERTIFICATE_PASSWORD" -T /usr/bin/codesign >/dev/null
security set-key-partition-list -S apple-tool:,apple: -s -k "$password" "$keychain" >/dev/null
security list-keychains -d user -s "$keychain" login.keychain-db
