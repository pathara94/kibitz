from typing import NamedTuple

SILENCE = "silence"

COOLDOWN_DURATION_SECONDS = 600.0  # ~10 minutes, per kibitz-v0-spec.md Cadence defaults
GLANCE_INTERVAL_MIN_SECONDS = 120.0  # ~2 minutes
GLANCE_INTERVAL_MAX_SECONDS = 480.0  # ~8 minutes


class JudgeResult(NamedTuple):
    """What `provider.judge(image)` returns (ticket #8): the four-outcome
    Judge taxonomy (per GLOSSARY.md) plus the spoken text that goes with it.

    A bare outcome string (the pre-#8 contract) was enough while nothing
    ever read the judge's actual words, but a non-silence outcome needs real
    text to put in the Shell's chat bubble rather than the literal word
    "advice" — see `JudgeLoop.on_glance`, which forwards `.text` into the
    `speak` message it sends. `text` is meaningless (and ignored) when
    `outcome == SILENCE`.
    """

    outcome: str
    text: str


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
        # The timestamp Cooldown was entered at, not its precomputed end
        # time -- so a `set_cooldown_duration_seconds` call made *during* an
        # active Cooldown (ticket #13's `settings_update`) changes how much
        # longer it lasts immediately (`in_cooldown` always recomputes the
        # end time from the *current* duration), rather than only affecting
        # a Cooldown entered later.
        self._cooldown_started_at = None

    def on_glance(self, image) -> None:
        if self.in_cooldown():
            return
        result = self._provider.judge(image)
        if result.outcome == SILENCE:
            return
        self._transport.send({"type": "speak", "outcome": result.outcome, "text": result.text})
        self._cooldown_started_at = self._clock.now()

    def on_reply(self) -> None:
        self._cooldown_started_at = None

    def set_cooldown_duration_seconds(self, cooldown_duration_seconds: float) -> None:
        """Changes the cooldown duration used by `in_cooldown`/`on_glance`
        from this point on, on this same, already-constructed instance --
        the Brain-side half of a `settings_update` message (ticket #13),
        since `cooldown_duration_seconds` is otherwise only ever set at
        construction time (one `JudgeLoop` per connection, per
        `main.serve_forever`). Applies to a Cooldown already in progress
        too, since `in_cooldown` recomputes the end time from the current
        duration on every call rather than caching it.
        """
        self._cooldown_duration_seconds = cooldown_duration_seconds

    def in_cooldown(self) -> bool:
        """Whether a non-silence outcome is still awaiting a reply or timeout.

        Public so a future glance-timer loop can pause itself entirely during
        Cooldown (per kibitz-v0-spec.md's Cadence defaults), rather than
        relying on `on_glance` silently dropping judged glances taken while
        the timer kept firing.
        """
        if self._cooldown_started_at is None:
            return False
        cooldown_until = self._cooldown_started_at + self._cooldown_duration_seconds
        return self._clock.now() < cooldown_until

    def next_glance_interval_seconds(
        self,
        min_seconds: float = GLANCE_INTERVAL_MIN_SECONDS,
        max_seconds: float = GLANCE_INTERVAL_MAX_SECONDS,
    ) -> float:
        """A randomized Glance interval, per the injected rng, within
        `[min_seconds, max_seconds]` -- ~2-8 minutes by default, per
        kibitz-v0-spec.md's Cadence defaults, but overridable (ticket #13)
        so a settings-driven value can flow through from the Shell instead
        of only ever reading the hardcoded module constants.
        """
        return self._rng.uniform(min_seconds, max_seconds)
