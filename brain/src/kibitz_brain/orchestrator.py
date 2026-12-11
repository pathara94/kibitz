from typing import NamedTuple

SILENCE = "silence"
ACKNOWLEDGEMENT = "acknowledgement"
ADVICE = "advice"
QUESTION = "question"

COOLDOWN_DURATION_SECONDS = 600.0  # ~10 minutes, per kibitz-v0-spec.md Cadence defaults
GLANCE_INTERVAL_MIN_SECONDS = 120.0  # ~2 minutes
GLANCE_INTERVAL_MAX_SECONDS = 480.0  # ~8 minutes

# Ticket #19: the automatic ambient-filler path's minimum spacing between
# occurrences -- "a few minutes" per the ticket's own guidance, not
# independently tuned further. Deliberately not wired into `settings_update`
# (unlike cooldown/cadence): this is a filler-tier nicety, not a user-facing
# setting, for v0.
AMBIENT_FILLER_MIN_SPACING_SECONDS = 180.0

# Ticket #26: a provider error during `respond()` fails safely into
# `JudgeResult(SILENCE, "")` -- the same fail-safe `judge()` already uses --
# but unlike `on_glance`, `on_voice_query` can't just drop it: the user
# asked something and is waiting, so silence here would reproduce the exact
# disappointment that motivated this feature. `respond()`'s prompt is
# instructed to never return SILENCE on a real success, so seeing it here
# is itself the error signal; this fixed, non-model-generated phrase is
# substituted instead.
VOICE_QUERY_ERROR_FALLBACK_TEXT = "Hmm, having trouble right now."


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
        ambient_filler_min_spacing_seconds: float = AMBIENT_FILLER_MIN_SPACING_SECONDS,
    ):
        self._provider = provider
        self._transport = transport
        self._clock = clock
        self._rng = rng
        self._cooldown_duration_seconds = cooldown_duration_seconds
        self._ambient_filler_min_spacing_seconds = ambient_filler_min_spacing_seconds
        # Ticket #19: when the automatic filler last actually showed (not
        # merely attempted) -- `None` means "never yet," so the very first
        # eligible silence after connecting can show one immediately rather
        # than waiting out a full spacing interval first.
        self._last_ambient_filler_at = None
        # The timestamp Cooldown was entered at, not its precomputed end
        # time -- so a `set_cooldown_duration_seconds` call made *during* an
        # active Cooldown (ticket #13's `settings_update`) changes how much
        # longer it lasts immediately (`in_cooldown` always recomputes the
        # end time from the *current* duration), rather than only affecting
        # a Cooldown entered later.
        self._cooldown_started_at = None
        # Ticket #26: a lightweight per-connection tally (two integers, not
        # conversation content/history) spanning both `on_glance` and
        # `on_voice_query`, fed into every provider call as a steering hint
        # so the two don't drift toward one outcome dominating the other.
        # Resets with the rest of this object on reconnect, matching
        # Cooldown's own per-connection scoping -- no persistence across
        # restarts for v0.
        self._advice_count = 0
        self._question_count = 0

    def on_glance(self, image) -> None:
        if self.in_cooldown():
            return
        result = self._provider.judge(
            image, advice_count=self._advice_count, question_count=self._question_count
        )
        if result.outcome == SILENCE:
            self._maybe_send_ambient_filler(image)
            return
        self._record_outcome(result.outcome)
        self._transport.send({"type": "speak", "outcome": result.outcome, "text": result.text})
        self._start_cooldown()

    def _maybe_send_ambient_filler(self, image) -> None:
        """Ticket #19: on an otherwise-true-silence glance, shows a brief,
        model-generated, varied encouragement instead -- but throttled to
        `_ambient_filler_min_spacing_seconds`, so this doesn't fire on
        every single silent glance (which, at a fast cadence, would be
        exactly the naggy failure mode this is trying to avoid, just via
        text instead of voice). Deliberately *not* gated by `in_cooldown()`
        here -- `on_glance` already returned early above if Cooldown were
        active, so by the time this runs, Cooldown is guaranteed clear.
        """
        now = self._clock.now()
        if (
            self._last_ambient_filler_at is not None
            and now - self._last_ambient_filler_at < self._ambient_filler_min_spacing_seconds
        ):
            return
        result = self._provider.check_in(image)
        if result.outcome == SILENCE:
            return  # provider error -- fail safe into nothing; this is filler, not owed.
        self._last_ambient_filler_at = now
        self._transport.send({"type": "ambient_check_in", "text": result.text})

    def on_check_in_request(self, image) -> None:
        """An on-demand check-in (double-tap/long-press Fn with no speech
        captured at all, ticket #19) -- a deliberate user action, so unlike
        the passive automatic filler above, never throttled and never
        gated by/blocked by Cooldown. Also clears any existing Cooldown
        immediately, mirroring `on_voice_query`'s exemption (ticket #26):
        a deliberate Fn press is the same "the user is back" signal
        Cooldown exists to wait for, whether or not they said anything.
        """
        self._clear_cooldown()
        result = self._provider.check_in(image)
        if result.outcome == SILENCE:
            return  # provider error -- fail safe into nothing; filler tier, not a direct answer owed.
        self._transport.send({"type": "ambient_check_in", "text": result.text})

    def on_voice_query(self, image, transcript: str) -> None:
        """A deliberate voice reply (double-tap/long-press Fn, ticket #26)
        that expects a real response, not just Cooldown-clearing -- unlike
        `on_glance`, never gated by `in_cooldown()`: the user explicitly
        asked something and is owed an answer regardless of whether an
        unrelated ambient Cooldown happens to be running. Also clears any
        such Cooldown immediately (same as the old `on_reply`), since
        deliberately engaging with kibitz is exactly the kind of "the user
        is back" signal Cooldown exists to wait for.

        Live-mic mode is explicitly out of scope (per the ticket) and keeps
        sending the old `user_reply` -> `on_reply` path unchanged -- this
        method is only ever reached via the Shell's new `voice_query`
        message, which only double-tap/long-press Fn send.
        """
        self._clear_cooldown()
        result = self._provider.respond(
            image, transcript, advice_count=self._advice_count, question_count=self._question_count
        )
        if result.outcome == SILENCE:
            # `respond()`'s prompt never returns SILENCE on a real success
            # (see VOICE_QUERY_ERROR_FALLBACK_TEXT's doc comment) -- seeing
            # it here means the underlying call failed, not that there was
            # genuinely nothing to say.
            self._transport.send(
                {"type": "speak", "outcome": ACKNOWLEDGEMENT, "text": VOICE_QUERY_ERROR_FALLBACK_TEXT}
            )
            return
        self._record_outcome(result.outcome)
        self._transport.send({"type": "speak", "outcome": result.outcome, "text": result.text})
        # Only a real substantive answer starts a fresh Cooldown -- a plain
        # acknowledgement is filler, not a real exchange, and shouldn't buy
        # the same silence penalty a real answer would (ticket #26).
        if result.outcome in (ADVICE, QUESTION):
            self._start_cooldown()

    def _record_outcome(self, outcome: str) -> None:
        if outcome == ADVICE:
            self._advice_count += 1
        elif outcome == QUESTION:
            self._question_count += 1

    def on_reply(self) -> None:
        self._clear_cooldown()

    def _start_cooldown(self) -> None:
        """Enters Cooldown and announces it (ticket #28) -- `duration_seconds`
        is the *current* duration (which `settings_update` may have already
        changed), so the Shell always gets an accurate starting point to
        count down from, even if the duration was changed before this
        particular Cooldown began.
        """
        self._cooldown_started_at = self._clock.now()
        self._transport.send({"type": "cooldown_started", "duration_seconds": self._cooldown_duration_seconds})

    def _clear_cooldown(self) -> None:
        """Clears Cooldown, announcing `cooldown_ended` (ticket #28) only if
        one was actually active -- a natural, uninterrupted timeout needs
        no such message (the Shell can already tell that on its own from
        the duration `cooldown_started` gave it), so this only covers the
        *early* clear case: a reply or deliberate Fn press arriving before
        Cooldown would have expired on its own. Calling this when nothing
        was active (the common case -- most replies/check-ins arrive
        outside any Cooldown) is a silent no-op, not a spurious message.
        """
        was_active = self.in_cooldown()
        self._cooldown_started_at = None
        if was_active:
            self._transport.send({"type": "cooldown_ended"})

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
