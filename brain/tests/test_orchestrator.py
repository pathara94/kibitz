from kibitz_brain.orchestrator import ACKNOWLEDGEMENT, VOICE_QUERY_ERROR_FALLBACK_TEXT, JudgeLoop, JudgeResult


class FakeProvider:
    def __init__(self, outcome, text="", check_in_outcome=None, check_in_text=""):
        self._result = JudgeResult(outcome, text)
        self._check_in_result = (
            JudgeResult(check_in_outcome, check_in_text) if check_in_outcome is not None else None
        )
        self.judge_calls = 0
        self.judge_call_tallies = []
        self.respond_calls = 0
        self.respond_call_args = []
        self.check_in_calls = 0

    def judge(self, image, advice_count=0, question_count=0):
        self.judge_calls += 1
        self.judge_call_tallies.append((advice_count, question_count))
        return self._result

    def respond(self, image, transcript, advice_count=0, question_count=0):
        self.respond_calls += 1
        self.respond_call_args.append((image, transcript, advice_count, question_count))
        return self._result

    def check_in(self, image):
        self.check_in_calls += 1
        return self._check_in_result if self._check_in_result is not None else self._result


class FakeTransport:
    def __init__(self):
        self.sent = []

    def send(self, message):
        self.sent.append(message)


class FakeClock:
    def __init__(self, now=0.0):
        self._now = now

    def now(self):
        return self._now

    def advance(self, seconds):
        self._now += seconds


class FakeRng:
    def __init__(self, value):
        self._value = value
        self.uniform_calls = []

    def uniform(self, a, b):
        self.uniform_calls.append((a, b))
        return self._value


def test_a_silence_judgement_does_not_speak():
    provider = FakeProvider("silence")
    transport = FakeTransport()
    loop = JudgeLoop(provider, transport, FakeClock(), FakeRng(0))

    loop.on_glance(image="screenshot")

    assert transport.sent == []


def test_an_acknowledgement_judgement_speaks_that_outcome_and_its_text():
    provider = FakeProvider("acknowledgement", "nice work on that refactor")
    transport = FakeTransport()
    loop = JudgeLoop(provider, transport, FakeClock(), FakeRng(0))

    loop.on_glance(image="screenshot")

    # Ticket #28: any non-silence outcome also announces cooldown_started
    # (see the dedicated tests below for that announcement's own details).
    assert transport.sent == [
        {"type": "speak", "outcome": "acknowledgement", "text": "nice work on that refactor"},
        {"type": "cooldown_started", "duration_seconds": 600.0},
    ]


def test_an_advice_judgement_speaks_that_outcome_and_its_text():
    provider = FakeProvider("advice", "try memoizing this")
    transport = FakeTransport()
    loop = JudgeLoop(provider, transport, FakeClock(), FakeRng(0))

    loop.on_glance(image="screenshot")

    assert transport.sent == [
        {"type": "speak", "outcome": "advice", "text": "try memoizing this"},
        {"type": "cooldown_started", "duration_seconds": 600.0},
    ]


def test_a_question_judgement_speaks_that_outcome_and_its_text():
    provider = FakeProvider("question", "what's the time complexity here?")
    transport = FakeTransport()
    loop = JudgeLoop(provider, transport, FakeClock(), FakeRng(0))

    loop.on_glance(image="screenshot")

    assert transport.sent == [
        {"type": "speak", "outcome": "question", "text": "what's the time complexity here?"},
        {"type": "cooldown_started", "duration_seconds": 600.0},
    ]


def test_a_non_silence_outcome_enters_cooldown_that_drops_the_next_glance():
    provider = FakeProvider("advice", "take a short break")
    transport = FakeTransport()
    clock = FakeClock(now=1000.0)
    loop = JudgeLoop(provider, transport, clock, FakeRng(0))

    loop.on_glance(image="screenshot")  # advice -> enters cooldown
    loop.on_glance(image="screenshot")  # should be silently dropped

    assert provider.judge_calls == 1
    assert transport.sent == [
        {"type": "speak", "outcome": "advice", "text": "take a short break"},
        {"type": "cooldown_started", "duration_seconds": 600.0},
    ]


def test_in_cooldown_reflects_whether_a_reply_or_timeout_is_still_pending():
    provider = FakeProvider("advice")
    transport = FakeTransport()
    clock = FakeClock(now=1000.0)
    loop = JudgeLoop(provider, transport, clock, FakeRng(0), cooldown_duration_seconds=600.0)

    assert loop.in_cooldown() is False

    loop.on_glance(image="screenshot")  # advice -> enters cooldown until 1600.0
    assert loop.in_cooldown() is True

    loop.on_reply()
    assert loop.in_cooldown() is False


def test_a_glance_after_the_cooldown_timeout_elapses_resumes_judging():
    provider = FakeProvider("advice")
    transport = FakeTransport()
    clock = FakeClock(now=1000.0)
    loop = JudgeLoop(provider, transport, clock, FakeRng(0), cooldown_duration_seconds=600.0)

    loop.on_glance(image="screenshot")  # advice -> enters cooldown until 1600.0
    clock.advance(600.0)  # no reply; cooldown's ~10 minute timeout elapses
    loop.on_glance(image="screenshot")

    assert provider.judge_calls == 2


def test_the_next_glance_interval_is_drawn_from_the_injected_rng_within_the_two_to_eight_minute_bounds():
    rng = FakeRng(300.0)
    loop = JudgeLoop(FakeProvider("silence"), FakeTransport(), FakeClock(), rng)

    interval = loop.next_glance_interval_seconds()

    assert interval == 300.0
    assert rng.uniform_calls == [(120.0, 480.0)]


def test_a_seeded_rng_makes_the_glance_interval_reproducible_and_in_bounds():
    import random

    loop = JudgeLoop(FakeProvider("silence"), FakeTransport(), FakeClock(), random.Random(42))

    interval = loop.next_glance_interval_seconds()

    assert interval == random.Random(42).uniform(120.0, 480.0)
    assert 120.0 <= interval <= 480.0


def test_set_cooldown_duration_changes_the_duration_used_by_a_later_on_glance():
    """Ticket #13 seam 3: `settings_update` needs a way to change an
    already-constructed `JudgeLoop`'s cooldown duration, applied to
    subsequent `on_glance` calls -- not just at construction time.
    """
    provider = FakeProvider("advice", "take a short break")
    transport = FakeTransport()
    clock = FakeClock(now=1000.0)
    loop = JudgeLoop(provider, transport, clock, FakeRng(0), cooldown_duration_seconds=600.0)

    loop.on_glance(image="screenshot")  # advice -> enters cooldown until 1600.0 (old duration)
    loop.set_cooldown_duration_seconds(10.0)
    clock.advance(20.0)  # past the NEW duration, well within the OLD one

    loop.on_glance(image="screenshot")

    assert provider.judge_calls == 2  # cooldown already elapsed under the new, shorter duration


def test_set_cooldown_duration_applies_to_the_next_cooldown_entered_too():
    provider = FakeProvider("advice", "take a short break")
    transport = FakeTransport()
    clock = FakeClock(now=1000.0)
    loop = JudgeLoop(provider, transport, clock, FakeRng(0), cooldown_duration_seconds=600.0)

    loop.set_cooldown_duration_seconds(5.0)
    loop.on_glance(image="screenshot")  # advice -> enters cooldown until 1005.0 (new duration)
    clock.advance(5.0)

    loop.on_glance(image="screenshot")

    assert provider.judge_calls == 2


def test_next_glance_interval_accepts_explicit_bounds():
    rng = FakeRng(300.0)
    loop = JudgeLoop(FakeProvider("silence"), FakeTransport(), FakeClock(), rng)

    interval = loop.next_glance_interval_seconds(min_seconds=10.0, max_seconds=20.0)

    assert interval == 300.0
    assert rng.uniform_calls == [(10.0, 20.0)]


def test_a_reply_clears_cooldown_immediately_regardless_of_time_remaining():
    provider = FakeProvider("advice")
    transport = FakeTransport()
    clock = FakeClock(now=1000.0)
    loop = JudgeLoop(provider, transport, clock, FakeRng(0), cooldown_duration_seconds=600.0)

    loop.on_glance(image="screenshot")  # advice -> enters cooldown until 1600.0
    loop.on_reply()  # reply arrives well before the 1600.0 timeout
    loop.on_glance(image="screenshot")

    assert provider.judge_calls == 2


# --- Ticket #28: cooldown_started / cooldown_ended announcements ---


def test_cooldown_started_announces_the_duration_actually_in_effect():
    provider = FakeProvider("advice", "take a short break")
    transport = FakeTransport()
    loop = JudgeLoop(provider, transport, FakeClock(now=1000.0), FakeRng(0), cooldown_duration_seconds=45.0)

    loop.on_glance(image="screenshot")

    assert transport.sent[-1] == {"type": "cooldown_started", "duration_seconds": 45.0}


def test_cooldown_started_reflects_a_duration_changed_before_this_cooldown_began():
    # Catches a stale/frozen duration being announced: `settings_update`
    # (ticket #13) can change the duration at any time, and the very next
    # Cooldown entered afterward must announce the *new* value, not the
    # one `JudgeLoop` was originally constructed with.
    provider = FakeProvider("advice", "take a short break")
    transport = FakeTransport()
    loop = JudgeLoop(provider, transport, FakeClock(now=1000.0), FakeRng(0), cooldown_duration_seconds=600.0)

    loop.set_cooldown_duration_seconds(30.0)
    loop.on_glance(image="screenshot")

    assert transport.sent[-1] == {"type": "cooldown_started", "duration_seconds": 30.0}


def test_a_reply_outside_an_active_cooldown_sends_no_cooldown_ended_message():
    # The common case -- most replies arrive with nothing active -- must
    # not produce a confusing "cooldown ended" when nothing was happening.
    provider = FakeProvider("silence")
    transport = FakeTransport()
    loop = JudgeLoop(provider, transport, FakeClock(now=1000.0), FakeRng(0))

    loop.on_reply()

    assert transport.sent == []


def test_a_reply_during_an_active_cooldown_sends_cooldown_ended():
    provider = FakeProvider("advice", "take a short break")
    transport = FakeTransport()
    loop = JudgeLoop(provider, transport, FakeClock(now=1000.0), FakeRng(0))

    loop.on_glance(image="screenshot")  # advice -> cooldown_started
    loop.on_reply()

    assert transport.sent[-1] == {"type": "cooldown_ended"}


def test_on_voice_query_sends_no_cooldown_ended_when_nothing_was_active():
    provider = FakeProvider("acknowledgement", "looking good")
    transport = FakeTransport()
    loop = JudgeLoop(provider, transport, FakeClock(now=1000.0), FakeRng(0))

    loop.on_voice_query(image="screenshot", transcript="how am I doing?")

    # acknowledgement doesn't start a new Cooldown either, so nothing at
    # all should be sent beyond the speak message itself.
    assert transport.sent == [{"type": "speak", "outcome": "acknowledgement", "text": "looking good"}]


def test_on_check_in_request_sends_cooldown_ended_only_when_a_cooldown_was_active():
    provider = FakeProvider("advice", "take a short break", check_in_outcome="acknowledgement", check_in_text="still with you")
    transport = FakeTransport()
    loop = JudgeLoop(provider, transport, FakeClock(now=1000.0), FakeRng(0))

    loop.on_glance(image="screenshot")  # advice -> speak, cooldown_started
    loop.on_check_in_request(image="screenshot")  # clears it -> cooldown_ended, then ambient_check_in

    assert transport.sent == [
        {"type": "speak", "outcome": "advice", "text": "take a short break"},
        {"type": "cooldown_started", "duration_seconds": 600.0},
        {"type": "cooldown_ended"},
        {"type": "ambient_check_in", "text": "still with you"},
    ]


# --- Ticket #26: on_voice_query ---


def test_on_voice_query_sends_the_providers_outcome_and_text():
    provider = FakeProvider("advice", "try a hash map here")
    transport = FakeTransport()
    loop = JudgeLoop(provider, transport, FakeClock(), FakeRng(0))

    loop.on_voice_query(image="screenshot", transcript="what should I do here?")

    assert transport.sent == [
        {"type": "speak", "outcome": "advice", "text": "try a hash map here"},
        {"type": "cooldown_started", "duration_seconds": 600.0},
    ]
    assert provider.respond_calls == 1
    assert provider.respond_call_args[0][:2] == ("screenshot", "what should I do here?")


def test_on_voice_query_is_never_blocked_by_an_active_cooldown():
    provider = FakeProvider("advice", "take a short break")
    transport = FakeTransport()
    clock = FakeClock(now=1000.0)
    loop = JudgeLoop(provider, transport, clock, FakeRng(0), cooldown_duration_seconds=600.0)

    loop.on_glance(image="screenshot")  # advice -> enters cooldown until 1600.0
    assert loop.in_cooldown() is True

    loop.on_voice_query(image="screenshot", transcript="hello?")

    assert provider.respond_calls == 1
    # The pre-existing Cooldown is cleared (ending it, since it was active)
    # before the new speak+cooldown_started pair for this reply's own
    # advice outcome -- see the dedicated cooldown_started/_ended tests
    # below for that sequencing in isolation.
    assert transport.sent[-2:] == [
        {"type": "speak", "outcome": "advice", "text": "take a short break"},
        {"type": "cooldown_started", "duration_seconds": 600.0},
    ]


def test_on_voice_query_clears_any_pre_existing_cooldown():
    provider = FakeProvider("acknowledgement", "you've got this")
    transport = FakeTransport()
    clock = FakeClock(now=1000.0)
    loop = JudgeLoop(provider, transport, clock, FakeRng(0), cooldown_duration_seconds=600.0)
    loop._cooldown_started_at = 1000.0  # simulate a Cooldown already in progress

    loop.on_voice_query(image="screenshot", transcript="hello?")

    assert loop.in_cooldown() is False


def test_on_voice_query_with_advice_starts_a_fresh_cooldown():
    provider = FakeProvider("advice", "try memoizing this")
    transport = FakeTransport()
    clock = FakeClock(now=1000.0)
    loop = JudgeLoop(provider, transport, clock, FakeRng(0), cooldown_duration_seconds=600.0)

    loop.on_voice_query(image="screenshot", transcript="what should I do?")

    assert loop.in_cooldown() is True


def test_on_voice_query_with_question_starts_a_fresh_cooldown():
    provider = FakeProvider("question", "what's the time complexity?")
    transport = FakeTransport()
    clock = FakeClock(now=1000.0)
    loop = JudgeLoop(provider, transport, clock, FakeRng(0), cooldown_duration_seconds=600.0)

    loop.on_voice_query(image="screenshot", transcript="is this right?")

    assert loop.in_cooldown() is True


def test_on_voice_query_with_acknowledgement_does_not_start_a_cooldown():
    provider = FakeProvider("acknowledgement", "looking good so far")
    transport = FakeTransport()
    clock = FakeClock(now=1000.0)
    loop = JudgeLoop(provider, transport, clock, FakeRng(0), cooldown_duration_seconds=600.0)

    loop.on_voice_query(image="screenshot", transcript="how am I doing?")

    assert loop.in_cooldown() is False


def test_on_voice_query_with_a_silence_result_sends_the_fixed_fallback_text_instead():
    # respond()'s prompt never legitimately returns SILENCE on success --
    # seeing it here means the underlying provider call itself failed.
    provider = FakeProvider("silence", "")
    transport = FakeTransport()
    clock = FakeClock(now=1000.0)
    loop = JudgeLoop(provider, transport, clock, FakeRng(0), cooldown_duration_seconds=600.0)

    loop.on_voice_query(image="screenshot", transcript="hello?")

    assert transport.sent == [{"type": "speak", "outcome": ACKNOWLEDGEMENT, "text": VOICE_QUERY_ERROR_FALLBACK_TEXT}]
    assert loop.in_cooldown() is False  # a failure is not a real exchange either


def test_on_voice_query_passes_the_current_tally_to_the_provider():
    provider = FakeProvider("advice", "try that")
    transport = FakeTransport()
    loop = JudgeLoop(provider, transport, FakeClock(), FakeRng(0))

    loop.on_voice_query(image="screenshot", transcript="first question")  # advice -> tally becomes (1, 0)
    loop.on_voice_query(image="screenshot", transcript="second question")

    assert provider.respond_call_args[0][2:] == (0, 0)
    assert provider.respond_call_args[1][2:] == (1, 0)


def test_advice_and_question_outcomes_from_either_path_share_one_tally():
    provider = FakeProvider("question", "what approach?")
    transport = FakeTransport()
    loop = JudgeLoop(provider, transport, FakeClock(), FakeRng(0))

    loop.on_glance(image="screenshot")  # question -> tally becomes (0, 1)
    loop.on_voice_query(image="screenshot", transcript="hi")

    assert provider.respond_call_args[0][2:] == (0, 1)


def test_acknowledgement_and_silence_outcomes_do_not_affect_the_tally():
    provider = FakeProvider("acknowledgement", "nice")
    transport = FakeTransport()
    loop = JudgeLoop(provider, transport, FakeClock(), FakeRng(0))

    loop.on_glance(image="screenshot")
    loop.on_voice_query(image="screenshot", transcript="hi")

    assert provider.respond_call_args[0][2:] == (0, 0)


# --- Ticket #19: ambient filler (automatic, throttled) + on-demand check-in ---


def test_a_silent_glance_sends_an_ambient_filler_when_none_has_been_shown_yet():
    provider = FakeProvider("silence", check_in_outcome="acknowledgement", check_in_text="keep going")
    transport = FakeTransport()
    loop = JudgeLoop(provider, transport, FakeClock(now=1000.0), FakeRng(0))

    loop.on_glance(image="screenshot")

    assert transport.sent == [{"type": "ambient_check_in", "text": "keep going"}]
    assert provider.check_in_calls == 1
    assert loop.in_cooldown() is False  # filler never starts Cooldown


def test_a_second_silent_glance_within_the_spacing_window_is_not_shown_again():
    provider = FakeProvider("silence", check_in_outcome="acknowledgement", check_in_text="keep going")
    transport = FakeTransport()
    clock = FakeClock(now=1000.0)
    loop = JudgeLoop(provider, transport, clock, FakeRng(0), ambient_filler_min_spacing_seconds=180.0)

    loop.on_glance(image="screenshot")  # shows a filler at t=1000
    clock.advance(60.0)  # well within the 180s spacing window
    loop.on_glance(image="screenshot")

    assert transport.sent == [{"type": "ambient_check_in", "text": "keep going"}]
    assert provider.check_in_calls == 1


def test_a_silent_glance_after_the_spacing_window_elapses_shows_another_filler():
    provider = FakeProvider("silence", check_in_outcome="acknowledgement", check_in_text="keep going")
    transport = FakeTransport()
    clock = FakeClock(now=1000.0)
    loop = JudgeLoop(provider, transport, clock, FakeRng(0), ambient_filler_min_spacing_seconds=180.0)

    loop.on_glance(image="screenshot")  # shows a filler at t=1000
    clock.advance(180.0)  # exactly the spacing window
    loop.on_glance(image="screenshot")

    assert transport.sent == [
        {"type": "ambient_check_in", "text": "keep going"},
        {"type": "ambient_check_in", "text": "keep going"},
    ]
    assert provider.check_in_calls == 2


def test_an_ambient_filler_provider_error_fails_safely_into_nothing_shown():
    # check_in()'s own fail-safe signal, same convention as judge()/respond().
    provider = FakeProvider("silence", check_in_outcome="silence")
    transport = FakeTransport()
    loop = JudgeLoop(provider, transport, FakeClock(now=1000.0), FakeRng(0))

    loop.on_glance(image="screenshot")

    assert transport.sent == []


def test_a_non_silence_glance_never_triggers_the_ambient_filler():
    provider = FakeProvider("advice", "try this", check_in_outcome="acknowledgement", check_in_text="keep going")
    transport = FakeTransport()
    loop = JudgeLoop(provider, transport, FakeClock(now=1000.0), FakeRng(0))

    loop.on_glance(image="screenshot")

    assert transport.sent == [
        {"type": "speak", "outcome": "advice", "text": "try this"},
        {"type": "cooldown_started", "duration_seconds": 600.0},
    ]
    assert provider.check_in_calls == 0


def test_on_check_in_request_sends_an_ambient_check_in_message():
    provider = FakeProvider("silence", check_in_outcome="acknowledgement", check_in_text="still with you")
    transport = FakeTransport()
    loop = JudgeLoop(provider, transport, FakeClock(now=1000.0), FakeRng(0))

    loop.on_check_in_request(image="screenshot")

    assert transport.sent == [{"type": "ambient_check_in", "text": "still with you"}]
    assert provider.check_in_calls == 1


def test_on_check_in_request_is_never_blocked_by_an_active_cooldown():
    provider = FakeProvider("advice", check_in_outcome="acknowledgement", check_in_text="still with you")
    transport = FakeTransport()
    clock = FakeClock(now=1000.0)
    loop = JudgeLoop(provider, transport, clock, FakeRng(0), cooldown_duration_seconds=600.0)

    loop.on_glance(image="screenshot")  # advice -> enters cooldown
    assert loop.in_cooldown() is True

    loop.on_check_in_request(image="screenshot")

    assert provider.check_in_calls == 1
    assert transport.sent[-1] == {"type": "ambient_check_in", "text": "still with you"}


def test_on_check_in_request_clears_any_pre_existing_cooldown():
    provider = FakeProvider("acknowledgement", check_in_outcome="acknowledgement", check_in_text="still with you")
    transport = FakeTransport()
    clock = FakeClock(now=1000.0)
    loop = JudgeLoop(provider, transport, clock, FakeRng(0), cooldown_duration_seconds=600.0)
    loop._cooldown_started_at = 1000.0  # simulate a Cooldown already in progress

    loop.on_check_in_request(image="screenshot")

    assert loop.in_cooldown() is False


def test_on_check_in_request_is_not_throttled_by_the_automatic_fillers_spacing():
    provider = FakeProvider("silence", check_in_outcome="acknowledgement", check_in_text="still with you")
    transport = FakeTransport()
    clock = FakeClock(now=1000.0)
    loop = JudgeLoop(provider, transport, clock, FakeRng(0), ambient_filler_min_spacing_seconds=180.0)

    loop.on_glance(image="screenshot")  # shows an automatic filler at t=1000
    loop.on_check_in_request(image="screenshot")  # immediately after -- must not be throttled

    assert provider.check_in_calls == 2
    assert transport.sent == [
        {"type": "ambient_check_in", "text": "still with you"},
        {"type": "ambient_check_in", "text": "still with you"},
    ]


def test_on_check_in_request_does_not_start_a_cooldown_or_affect_the_tally():
    provider = FakeProvider("silence", check_in_outcome="acknowledgement", check_in_text="still with you")
    transport = FakeTransport()
    loop = JudgeLoop(provider, transport, FakeClock(now=1000.0), FakeRng(0))

    loop.on_check_in_request(image="screenshot")

    assert loop.in_cooldown() is False
    loop.on_voice_query(image="screenshot", transcript="hi")  # tally should still read (0, 0)
    assert provider.respond_call_args[0][2:] == (0, 0)


def test_on_check_in_request_with_a_provider_error_fails_safely_into_nothing_shown():
    provider = FakeProvider("silence", check_in_outcome="silence")
    transport = FakeTransport()
    loop = JudgeLoop(provider, transport, FakeClock(now=1000.0), FakeRng(0))

    loop.on_check_in_request(image="screenshot")

    assert transport.sent == []
