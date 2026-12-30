#!/usr/bin/env bash
# Installs, updates, and removes cajon with Homebrew on a CI machine, with a window of TextEdit.
# It checks that no window is lost and that nothing stays behind.
#
# usage: test-homebrew.sh <signed cajon.app> <identity>
set -euo pipefail

: "${CI:?only for a CI machine, because it changes the permissions of macOS}"
app="$1"
identity="$2"
id="io.github.anntnzrb.cajon"
work="$(mktemp -d)"
tap="cajon-test/tap"
permissions="$HOME/Library/Application Support/com.apple.TCC/TCC.db"
system_permissions="/Library/Application Support/com.apple.TCC/TCC.db"
export HOMEBREW_NO_AUTO_UPDATE=1 HOMEBREW_NO_INSTALL_CLEANUP=1

step() { printf '\n== %s\n' "$*"; }
fail() { echo "error: $*" >&2; exit 1; }
eventually() {
  local what="$1"
  shift
  for _ in $(seq 60); do
    if "$@" >/dev/null 2>&1; then return 0; fi
    sleep 0.5
  done
  cajon doctor || true
  job || true
  tail -20 "$HOME/Library/Logs/cajon.log" || true
  fail "$what"
}
never() { ! "$@" >/dev/null 2>&1; }

# publish <version>: writes a release and its cask, like release.yml
publish() {
  rm -rf "$work/cajon.app"
  cp -R "$app" "$work/cajon.app"
  /usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString $1" "$work/cajon.app/Contents/Info.plist"
  codesign --force --options runtime --timestamp=none --sign "$identity" "$work/cajon.app"
  mkdir -p "$work/$1"
  ditto -c -k --keepParent "$work/cajon.app" "$work/$1/cajon.zip"
  "$(dirname "$0")/make-cask.sh" "$1" "$work/$1/cajon.zip" |
    sed "s|^  url .*|  url \"file://$work/#{version}/cajon.zip\"|" \
      >"$(brew --repository "$tap")/Casks/cajon.rb"
}

answers() { (cajon doctor --json || true) | jq -e '.status'; }
ready() { cajon doctor --json | jq -e '.ok'; }
window() { cajon state --json | jq -er '.windows[] | select(.app_id == "com.apple.TextEdit") | .id' | head -1; }
position() { "$work/position" "$id_of_window"; }
steps() { "$work/steps"; }
version_is() { [ "$(defaults read /Applications/cajon.app/Contents/Info CFBundleShortVersionString)" = "$1" ]; }
job() { launchctl print "gui/$(id -u)/$id"; }
permission() { sudo sqlite3 "$system_permissions" "select auth_value from access where client = '$id'" | grep .; }
leftovers() {
  find "$HOME/Library" "$HOME/Applications" "$HOME/.config" /Applications /Library \
    "$(brew --prefix)/bin" "$(brew --prefix)/Caskroom" "$(brew --prefix)/share" \
    "$(brew --prefix)/etc" -iname '*cajon*' -not -path '*/Trash/*' \
    2>/dev/null | grep -v -e "/Taps/" -e '/Library/Caches/Homebrew/' || true
}

# It asks macOS, because cajon could be wrong and is gone at the end.
cat >"$work/position.swift" <<'SWIFT'
import AppKit

let id = CGWindowID(CommandLine.arguments[1])!
let list = CGWindowListCopyWindowInfo([.optionIncludingWindow], id) as! [[String: Any]]
print(CGRect(dictionaryRepresentation: list[0]["kCGWindowBounds"] as! CFDictionary)!)
SWIFT
swiftc -o "$work/position" "$work/position.swift"

# Whether cajon shows a normal window. The menu bar item is on another layer.
cat >"$work/steps.swift" <<'SWIFT'
import AppKit

let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly], 0) as! [[String: Any]]
let isShown = list.contains {
    $0["kCGWindowOwnerName"] as? String == "cajon"
        && $0["kCGWindowLayer"] as? Int == Int(CGWindowLevelForKey(.floatingWindow))
}
exit(isShown ? 0 : 1)
SWIFT
swiftc -o "$work/steps" "$work/steps.swift"

# It asks macOS whether a program that init starts has the permission. A compiled binary,
# because the CI image gives the permission to shells.
cat >"$work/init.swift" <<SWIFT
import ApplicationServices
import Foundation

let text = AXIsProcessTrusted() ? "true" : "false"
try! text.write(toFile: "$work/init-result", atomically: true, encoding: .utf8)
SWIFT
swiftc -o "$work/init" "$work/init.swift"

step "Install"
brew tap-new --no-git "$tap" >/dev/null
mkdir -p "$(brew --repository "$tap")/Casks"
publish 0.0.1
brew trust "$tap" 2>/dev/null || true
brew style "$tap"
brew install --cask "$tap/cajon"
codesign -dr - /Applications/cajon.app
version_is 0.0.1 || fail "the first version is not installed"
man -w cajon || fail "the man page is missing"
for file in etc/bash_completion.d/cajon share/fish/vendor_completions.d/cajon.fish share/zsh/site-functions/_cajon; do
  [ -s "$(brew --prefix)/$file" ] || fail "$file is missing"
done

step "Open without the permission"
open -a cajon
eventually "cajon does not answer" answers
cajon doctor || true
eventually "launchd does not run it" job
job | grep -E 'state|program|path|last exit' || true

step "Open it again to see the steps for the permission"
open -a cajon
eventually "the window with the steps does not open" steps
[ "$(pgrep -x cajon | wc -l)" -eq 1 ] || fail "two copies run"

step "Allow it to control windows, only with this signature"
codesign -dr - /Applications/cajon.app 2>/dev/null | sed 's/^designated => //' >"$work/requirement"
csreq -r- -b "$work/requirement.bin" <"$work/requirement"
sudo sqlite3 "$system_permissions" "delete from access where client = '$id';
  insert into access (service, client, client_type, auth_value, auth_reason, auth_version, csreq, flags)
  values ('kTCCServiceAccessibility', '$id', 0, 2, 4, 1, X'$(xxd -p "$work/requirement.bin" | tr -d '\n')', 0);"
sudo killall tccd || true
# System Settings also sends this. The running app has to notice its new permission.
# shellcheck disable=SC2016
osascript -l JavaScript -e 'ObjC.import("Foundation");
  $.NSDistributedNotificationCenter.defaultCenter.postNotificationNameObject("com.apple.accessibility.api", $())'
eventually "the permission has no effect" ready
eventually "the window with the steps stays open" never steps

step "The init program does not get the permission"
mkdir -p "$HOME/.config/cajon"
install -m 755 "$work/init" "$HOME/.config/cajon/init"
rm -f "$work/init-result"
cajon reload
eventually "init did not write its result" test -s "$work/init-result"
[ "$(cat "$work/init-result")" = false ] || fail "init has the permission to control windows"

step "Hide a real window"
echo test >"$work/note.txt"
open -a TextEdit "$work/note.txt"
eventually "cajon does not see TextEdit" window
id_of_window="$(window)"
before="$(position)"
cajon send 2 --window "$id_of_window" >/dev/null
sleep 1
echo "before: $before, hidden: $(position)"
[ "$(position)" != "$before" ] || fail "the window did not move"

step "Update"
publish 0.0.2
brew upgrade --cask "$tap/cajon"
version_is 0.0.2 || fail "the second version is not installed"
eventually "it does not run after the update, or it lost the permission" ready
eventually "launchd does not run it after the update" job
cajon state --json | jq -e '.windows[] | select(.app_id == "com.apple.TextEdit") | .workspace == "2"' ||
  fail "the window forgot its workspace"

step "Uninstall"
brew uninstall --cask cajon
[ "$(position)" = "$before" ] || fail "the window is at $(position), not at $before"
never pgrep -x cajon || fail "it still runs"
job 2>&1 | head -5 || true
echo "kept:"
leftovers
permission && echo "permission kept"

step "Uninstall with everything"
brew install --cask "$tap/cajon"
open -a cajon
eventually "it does not run after a second install" ready
[ -e "$HOME/.config/cajon" ] || fail "the settings folder is gone before the zap"
brew uninstall --zap --cask cajon
[ "$(position)" = "$before" ] || fail "the window is at $(position), not at $before"
never pgrep -x cajon || fail "it still runs"
eventually "launchd still knows it" never job
never permission || fail "the permission is still there"
sudo sfltool dumpbtm 2>/dev/null | grep -i -B3 -A12 cajon || true
left="$(leftovers)"
[ -z "$left" ] || fail "this stays behind: $left"
echo "nothing stays behind"
sudo sqlite3 "$permissions" "select service, client from access where client like '%cajon%'" 2>/dev/null || true
