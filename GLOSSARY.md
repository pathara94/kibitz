# kibitz

A screen-watching AI mentor/peer. It observes an allowlisted set of apps and sites, occasionally offers advice or a single teaching question, and paces itself with pauses so it never nags.

## Language

**Shell**:
The native, OS-specific process (Swift on macOS) that owns screen/window capture, focused-app and active-browser-URL detection, the floating chat bubble UI, mic input, and TTS playback. A new OS target means writing a new shell, not touching the brain.
_Avoid_: Client, frontend, app

**Brain**:
The portable process that owns everything not OS-specific: the allowlist, the speak/stay-silent decision, conversation and pacing state, and all LLM provider calls. Talks to the shell over local IPC.
_Avoid_: Backend, server, core

**Allowlist**:
The set of apps and, for browsers, specific sites (optionally scoped to a path, e.g. one Claude Project's URL, not the whole domain), that the shell is permitted to ever capture. Nothing outside the allowlist is captured, full stop — this is a hard privacy gate, not a filter applied after the fact.
_Avoid_: Whitelist, watch list

**Glance**:
One capture-and-interpret cycle: the shell grabs a screenshot of the focused allowlisted app/site and hands it to the brain. Glances happen on a randomized interval; most glances end in silence.
_Avoid_: Scan, poll, check-in

**Judge**:
The brain's step, on each glance, of asking the vision LLM whether anything is worth a comment right now, and if so, which of the four outcomes (silence, acknowledgement, advice, question) applies. Judging happens every glance; speaking does not.
_Avoid_: Evaluate, classify

**Cooldown**:
The quiet period after kibitz speaks, during which it won't speak again until you reply or a timeout passes. Exists so a question isn't re-asked or piled on while you're still thinking about the last one.
_Avoid_: Debounce, throttle
