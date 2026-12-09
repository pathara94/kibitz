# Allowlist format

Established by ticket [#3](https://github.com/pathara94/kibitz/issues/3) (Allowlist capture gate). See `kibitz-v0-spec.md`'s "Allowlist format" and "Capture gate" bullets for the originating decision; this file is where the schema's details live as it grows.

## File

Human-edited YAML, read directly by the Shell (not the Brain — see `kibitz-v0-spec.md`'s Capture gate decision). Default path `~/.kibitz/allowlist.yaml`, overridable via a path argument on `kibitz-gate-check` (and, later, the Shell's main process), the same pattern as the socket-path argument in `ipc-protocol.md`.

Do not commit a real allowlist file under `~/.kibitz/` to this repo — that's local machine state, not repo content. The example below is the reference shape.

## Schema

A flat top-level YAML list. Each entry is one of two map shapes:

- **App entry** — allowlists a whole native app by bundle ID, so every window of that app is in scope:
  ```yaml
  - type: app
    bundle_id: com.microsoft.VSCode
  ```
- **Site entry** — allowlists a specific site within a named browser, optionally scoped to a path prefix within that domain:
  ```yaml
  - type: site
    browser: chrome
    domain: leetcode.com
  - type: site
    browser: chrome
    domain: claude.ai
    path_prefix: /project/interview-prep-abc123
  ```
  `path_prefix` is optional. When present, only URLs whose path starts with it match; when absent, the whole domain matches.

## v0 example (full file)

```yaml
- type: app
  bundle_id: com.microsoft.VSCode
- type: site
  browser: chrome
  domain: leetcode.com
- type: site
  browser: chrome
  domain: claude.ai
  path_prefix: /project/interview-prep-abc123
```

(Xcode is explicitly excluded per `kibitz-v0-spec.md`'s Non-Goals — the user doesn't use it.)

## Matching

- App entries match on exact bundle ID equality against the focused app.
- Site entries match on exact `browser` name equality and exact `domain`/host equality against the focused browser tab's URL, plus a path-prefix check when `path_prefix` is present.
- Anything not matched by any entry defaults to blocked — the allowlist is a hard gate, not a filter (per `GLOSSARY.md`'s Allowlist entry).

## Implementations

- **Parsing + matching (Swift):** `shell/Sources/KibitzAllowlist/` (`AllowlistEntry`, `AllowlistParser`, `Focus`, `AllowlistDecision`, `AllowlistMatch`); tests in `shell/Tests/KibitzAllowlistTests/`.
- **YAML parsing approach:** hand-rolled, scoped tightly to this exact schema (a flat list of two known map shapes with ~4 known keys, no nesting/anchors/multiline), rather than a general-purpose YAML library — consistent with [ADR 0002](../adr/0002-brain-language-python-first.md)'s "avoid heavy dependencies when the real need is simple" philosophy. If the schema grows more YAML features (nested structures, multi-line values, anchors), revisit in favor of a library such as Yams.
- **OS glue (thin, untested per `kibitz-v0-spec.md`'s Testing Decisions):** `shell/Sources/kibitz-gate-check/main.swift` — reads the allowlist file, uses `NSWorkspace` for the focused app's bundle ID, and (for a known browser) `osascript` for the active tab's URL per [ADR 0003](../adr/0003-browser-url-via-applescript.md), then runs `AllowlistMatch.evaluate` and prints `allowed: ...` / `blocked: ...`. One-shot per invocation, not a polling loop. Known browsers: Chrome (`com.google.Chrome`), Safari (`com.apple.Safari`), Arc (`company.thebrowser.Browser`).
