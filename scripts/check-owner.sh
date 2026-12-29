#!/usr/bin/env bash
# Stops when Homebrew or a Nix module installed cajon, because all copies share one permission,
# one folder of settings, and one name.
set -euo pipefail

if [ -e /Applications/cajon.app ]; then
  echo "error: /Applications/cajon.app is another copy. If it is from Homebrew, run" >&2
  echo "       brew uninstall cajon        (add --zap to remove the settings too)" >&2
  exit 1
fi
for label in org.nixos.cajon org.nix-community.home.cajon; do
  if [ -e "$HOME/Library/LaunchAgents/$label.plist" ]; then
    echo "error: a Nix module installed cajon. Set services.cajon.enable = false and rebuild." >&2
    exit 1
  fi
done
