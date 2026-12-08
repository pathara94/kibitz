# Brain starts in Python; Rust is a planned later port, not v1 scope

The brain (see [ADR 0001](./0001-shell-brain-split.md)) is written in Python for v1, not Rust. We considered Rust seriously — it fits the brain's profile well (long-running background daemon, simple REST calls to LLM providers, no heavy SDK needed) — but chose to prioritize iteration speed while the glance/judge/speak/cooldown behavior is still being shaped by hand. Python is easier to read and faster to tweak during that phase.

Rust remains the planned destination once the behavior stabilizes: a straight port once there's nothing left to iterate on quickly, not a decision to revisit from scratch. Keep the provider abstraction and message schema simple and explicit now, since both get re-expressed in Rust later.
