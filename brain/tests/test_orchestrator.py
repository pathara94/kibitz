from kibitz_brain.orchestrator import JudgeLoop, JudgeResult


class FakeProvider:
    def __init__(self, outcome, text=""):
        self._result = JudgeResult(outcome, text)
        self.judge_calls = 0

    def judge(self, image):
        self.judge_calls += 1
        return self._result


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

    assert transport.sent == [
        {"type": "speak", "outcome": "acknowledgement", "text": "nice work on that refactor"}
    ]


def test_an_advice_judgement_speaks_that_outcome_and_its_text():
    provider = FakeProvider("advice", "try memoizing this")
    transport = FakeTransport()
    loop = JudgeLoop(provider, transport, FakeClock(), FakeRng(0))

    loop.on_glance(image="screenshot")

    assert transport.sent == [{"type": "speak", "outcome": "advice", "text": "try memoizing this"}]


def test_a_question_judgement_speaks_that_outcome_and_its_text():
    provider = FakeProvider("question", "what's the time complexity here?")
    transport = FakeTransport()
    loop = JudgeLoop(provider, transport, FakeClock(), FakeRng(0))

    loop.on_glance(image="screenshot")

    assert transport.sent == [
        {"type": "speak", "outcome": "question", "text": "what's the time complexity here?"}
    ]


def test_a_non_silence_outcome_enters_cooldown_that_drops_the_next_glance():
    provider = FakeProvider("advice", "take a short break")
    transport = FakeTransport()
    clock = FakeClock(now=1000.0)
    loop = JudgeLoop(provider, transport, clock, FakeRng(0))

    loop.on_glance(image="screenshot")  # advice -> enters cooldown
    loop.on_glance(image="screenshot")  # should be silently dropped

    assert provider.judge_calls == 1
    assert transport.sent == [{"type": "speak", "outcome": "advice", "text": "take a short break"}]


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
