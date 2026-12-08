# Detect the active browser tab's URL via AppleScript, not a browser extension

The shell reads which site is focused inside Chrome/Safari/Arc via Apple Events (`osascript -e 'tell application "Google Chrome" to get URL of active tab of front window'`), not a companion browser extension.

We considered a browser extension — the more conventional approach for screen-time/privacy tools — because it doesn't depend on each browser's scripting dictionary staying stable across versions. We chose AppleScript instead because it needs no separate install, store listing, or per-browser extension codebase, and Chrome/Safari/Arc all already expose this reliably. If a target browser ever lacks AppleScript support, a extension becomes the fallback for that browser specifically, not a wholesale replacement.
