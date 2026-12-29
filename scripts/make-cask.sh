#!/usr/bin/env bash
# Prints the Homebrew cask of a release.
#
# usage: make-cask.sh <version> <cajon.zip>
set -euo pipefail

checksum="$(shasum -a 256 "$2" | cut -d ' ' -f 1)"
sed -e "s/@VERSION@/$1/" -e "s/@SHA256@/$checksum/" "$(dirname "$0")/../packaging/cajon.rb"
