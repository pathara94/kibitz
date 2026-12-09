SILENCE = "silence"

COOLDOWN_DURATION_SECONDS = 600.0  # ~10 minutes, per kibitz-v0-spec.md Cadence defaults
GLANCE_INTERVAL_MIN_SECONDS = 120.0  # ~2 minutes
GLANCE_INTERVAL_MAX_SECONDS = 480.0  # ~8 minutes


class JudgeLoop:
    """The Brain's glance -> Judge -> speak -> Cooldown orchestration core.

    Given a glance, judges it via the injected `provider`, and speaks any
    non-silence outcome over the injected `transport`. Any non-silence
    outcome enters a Cooldown (per GLOSSARY.md) that silently drops further
    glances until a reply is received or the cooldown times out.
    """

    def __init__(
        self,
        provider,
        transport,
        clock,
        rng,
        cooldown_duration_seconds: float = COOLDOWN_DURATION_SECONDS,
    ):
        self._provider = provider
        self._transport = transport
        self._clock = clock
        self._rng = rng
        self._cooldown_duration_seconds = cooldown_duration_seconds
        self._cooldown_until = None

    def on_glance(self, image) -> None:
        if self.in_cooldown():
            return
        outcome = self._provider.judge(image)
        if outcome == SILENCE:
            return
        self._transport.send({"type": "speak", "outcome": outcome})
        self._cooldown_until = self._clock.now() + self._cooldown_duration_seconds

    def on_reply(self) -> None:
        self._cooldown_until = None

    def in_cooldown(self) -> bool:
        """Whether a non-silence outcome is still awaiting a reply or timeout.

        Public so a future glance-timer loop can pause itself entirely during
        Cooldown (per kibitz-v0-spec.md's Cadence defaults), rather than
        relying on `on_glance` silently dropping judged glances taken while
        the timer kept firing.
        """
        return self._cooldown_until is not None and self._clock.now() < self._cooldown_until

    def next_glance_interval_seconds(self) -> float:
        """A randomized Glance interval, ~2-8 minutes, per the injected rng."""
        return self._rng.uniform(GLANCE_INTERVAL_MIN_SECONDS, GLANCE_INTERVAL_MAX_SECONDS)
