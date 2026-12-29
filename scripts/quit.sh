#!/usr/bin/env bash
# Quits cajon and waits for the end, because it returns every window to the screen first.
set -euo pipefail

exec /usr/bin/osascript -l JavaScript - io.github.anntnzrb.cajon <<'SCRIPT'
function run([id]) {
  let app
  // macOS reports an error for an app that was never installed.
  try { app = Application(id); if (!app.running()) return } catch { return }
  app.quit()
  for (let i = 0; i < 50; i++) {
    if (!app.running()) return
    delay(0.2)
  }
  throw new Error("cajon did not quit")
}
SCRIPT
