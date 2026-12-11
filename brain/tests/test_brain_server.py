import base64
import json
import logging
import random
import socket
import tempfile
import threading
from pathlib import Path

from kibitz_brain.ipc import BrainServer, NDJSONConnection, handle_one_message
from kibitz_brain.orchestrator import JudgeLoop, JudgeResult


def _socket_path() -> str:
    return str(Path(tempfile.mkdtemp()) / "kibitz.sock")


class FakeProvider:
    """Same style as brain/tests/test_orchestrator.py's fake: no real
    Gemini call, just a canned `JudgeResult` per `judge()` call.
    """

    def __init__(self, outcome, text=""):
        self._result = JudgeResult(outcome, text)
        self.judge_calls = 0
        self.respond_calls = 0
        self.check_in_calls = 0

    def judge(self, image, advice_count=0, question_count=0):
        self.judge_calls += 1
        return self._result

    def respond(self, image, transcript, advice_count=0, question_count=0):
        self.respond_calls += 1
        return self._result

    def check_in(self, image):
        self.check_in_calls += 1
        return self._result


class FakeClock:
    def __init__(self, now=0.0):
        self._now = now

    def now(self):
        return self._now

    def advance(self, seconds):
        self._now += seconds


def _silent_judge_loop(transport):
    """A JudgeLoop that never speaks, for tests that only exercise
    ping/pong or glance-logging and don't care about judge outcomes.
    `transport` is passed as-is (ticket #8: the real wiring in main.py
    passes the connection itself, since it already satisfies the
    `transport.send(dict)` port `speak` messages go out over).
    """
    return JudgeLoop(FakeProvider("silence"), transport, FakeClock(), random.Random())


def _glance_message(image_bytes=b"\xde\xad\xbe\xef"):
    return {
        "type": "glance",
        "identity": {"kind": "app", "bundle_id": "com.microsoft.VSCode"},
        "image_base64": base64.b64encode(image_bytes).decode(),
    }


def test_server_accepts_a_client_and_handles_one_ping_pong():
    path = _socket_path()
    server = BrainServer(path)

    def serve_one():
        conn = server.accept()
        handle_one_message(conn, _silent_judge_loop(conn))

    thread = threading.Thread(target=serve_one)
    thread.start()

    client_sock = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
    client_sock.connect(path)
    client = NDJSONConnection(client_sock)
    client.send({"type": "ping"})
    reply = client.receive()

    thread.join(timeout=2)
    assert reply == {"type": "pong"}


def test_server_accepts_a_second_client_after_the_first_disconnects():
    path = _socket_path()
    server = BrainServer(path)

    def serve_one():
        conn = server.accept()
        handle_one_message(conn, _silent_judge_loop(conn))

    first_thread = threading.Thread(target=serve_one)
    first_thread.start()
    first_client_sock = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
    first_client_sock.connect(path)
    first_client = NDJSONConnection(first_client_sock)
    first_client.send({"type": "ping"})
    first_client.receive()
    first_thread.join(timeout=2)
    first_client_sock.close()  # first client disconnects

    second_thread = threading.Thread(target=serve_one)
    second_thread.start()
    second_client_sock = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
    second_client_sock.connect(path)
    second_client = NDJSONConnection(second_client_sock)
    second_client.send({"type": "ping"})
    reply = second_client.receive()
    second_thread.join(timeout=2)

    assert reply == {"type": "pong"}


def test_server_logs_a_received_glance_with_identity_and_image_size(caplog):
    path = _socket_path()
    server = BrainServer(path)
    image_bytes = b"\xde\xad\xbe\xef"

    def serve_one():
        conn = server.accept()
        handle_one_message(conn, _silent_judge_loop(conn))

    thread = threading.Thread(target=serve_one)
    thread.start()

    client_sock = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
    client_sock.connect(path)
    client = NDJSONConnection(client_sock)
    with caplog.at_level(logging.INFO):
        client.send(
            {
                "type": "glance",
                "identity": {"kind": "app", "bundle_id": "com.microsoft.VSCode"},
                "image_base64": base64.b64encode(image_bytes).decode(),
            }
        )
        thread.join(timeout=2)

    assert any(
        "com.microsoft.VSCode" in record.message and str(len(image_bytes)) in record.message
        for record in caplog.records
    )


def test_server_rebinds_cleanly_over_a_stale_socket_file():
    path = _socket_path()
    BrainServer(path)  # simulates a Brain process that crashed, leaving the socket file behind

    second = BrainServer(path)  # restart must not raise "address already in use"

    def serve_one():
        conn = second.accept()
        handle_one_message(conn, _silent_judge_loop(conn))

    thread = threading.Thread(target=serve_one)
    thread.start()

    client_sock = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
    client_sock.connect(path)
    client = NDJSONConnection(client_sock)
    client.send({"type": "ping"})
    reply = client.receive()

    thread.join(timeout=2)
    assert reply == {"type": "pong"}


def test_a_glance_flows_through_a_real_judge_loop_and_speaks_the_judged_outcome():
    """Catches: a `glance` message really is handed to `JudgeLoop.on_glance`
    (not just logged) — a non-silence outcome produces a real `speak`
    message back to the Shell, carrying the provider's outcome and text.
    """
    path = _socket_path()
    server = BrainServer(path)
    provider = FakeProvider("advice", "try memoizing this")

    def serve_one():
        conn = server.accept()
        judge_loop = JudgeLoop(provider, conn, FakeClock(now=1000.0), random.Random())
        handle_one_message(conn, judge_loop)

    thread = threading.Thread(target=serve_one)
    thread.start()

    client_sock = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
    client_sock.connect(path)
    client = NDJSONConnection(client_sock)
    client.send(_glance_message())
    reply = client.receive()

    thread.join(timeout=2)
    assert reply == {"type": "speak", "outcome": "advice", "text": "try memoizing this"}


def test_a_voice_query_flows_through_a_real_judge_loop_and_speaks_the_response():
    """Ticket #26: a `voice_query` message really is handed to
    `JudgeLoop.on_voice_query` (not `on_glance`/`on_reply`) -- its response
    comes back as a real `speak` message, and (unlike a glance) it is never
    blocked by an active Cooldown.
    """
    path = _socket_path()
    server = BrainServer(path)
    provider = FakeProvider("advice", "try a two-pointer approach")
    clock = FakeClock(now=1000.0)

    def serve_two():
        conn = server.accept()
        judge_loop = JudgeLoop(provider, conn, clock, random.Random())
        judge_loop._cooldown_started_at = 1000.0  # simulate an active Cooldown
        handle_one_message(conn, judge_loop)  # voice_query: must not be blocked by it

    thread = threading.Thread(target=serve_two)
    thread.start()

    client_sock = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
    client_sock.connect(path)
    client = NDJSONConnection(client_sock)
    client.send(
        {
            "type": "voice_query",
            "transcript": "what should I do here?",
            "image_base64": base64.b64encode(b"\xde\xad\xbe\xef").decode(),
        }
    )
    # ticket #28: on_voice_query clears the pre-existing (simulated, above)
    # Cooldown *first* -- since it was active, that announces cooldown_ended
    # before anything else; then the advice outcome itself announces a
    # fresh cooldown_started after the speak message.
    cooldown_ended = client.receive()
    reply = client.receive()
    cooldown_started = client.receive()

    thread.join(timeout=2)
    assert cooldown_ended == {"type": "cooldown_ended"}
    assert reply == {"type": "speak", "outcome": "advice", "text": "try a two-pointer approach"}
    assert cooldown_started == {"type": "cooldown_started", "duration_seconds": 600.0}
    assert provider.respond_calls == 1


def test_a_check_in_request_flows_through_a_real_judge_loop_and_shows_the_filler():
    """Ticket #19: a `check_in_request` message really is handed to
    `JudgeLoop.on_check_in_request` (not `on_glance`/`on_voice_query`), and
    comes back as an `ambient_check_in` message, not `speak`.
    """
    path = _socket_path()
    server = BrainServer(path)
    provider = FakeProvider("acknowledgement", "still with you")

    def serve_one():
        conn = server.accept()
        judge_loop = JudgeLoop(provider, conn, FakeClock(now=1000.0), random.Random())
        handle_one_message(conn, judge_loop)

    thread = threading.Thread(target=serve_one)
    thread.start()

    client_sock = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
    client_sock.connect(path)
    client = NDJSONConnection(client_sock)
    client.send(
        {"type": "check_in_request", "image_base64": base64.b64encode(b"\xde\xad\xbe\xef").decode()}
    )
    reply = client.receive()

    thread.join(timeout=2)
    assert reply == {"type": "ambient_check_in", "text": "still with you"}
    assert provider.check_in_calls == 1


def test_cooldown_persists_across_multiple_glances_on_one_connection():
    """Catches the core of this ticket's seam 2: a single `JudgeLoop`
    instance, constructed once for the connection's lifetime (not
    reconstructed per message), carries its Cooldown state across multiple
    `glance` messages on the same connection — so a second glance arriving
    while still in Cooldown is dropped before it ever reaches the provider,
    and no second `speak` message is sent.
    """
    path = _socket_path()
    server = BrainServer(path)
    provider = FakeProvider("advice", "take a short break")
    clock = FakeClock(now=1000.0)

    def serve_two():
        conn = server.accept()
        judge_loop = JudgeLoop(provider, conn, clock, random.Random())
        handle_one_message(conn, judge_loop)  # glance #1: advice -> speaks, enters cooldown
        handle_one_message(conn, judge_loop)  # glance #2: same judge_loop -> dropped by cooldown

    thread = threading.Thread(target=serve_two)
    thread.start()

    client_sock = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
    client_sock.connect(path)
    client = NDJSONConnection(client_sock)
    client.send(_glance_message())
    first_reply = client.receive()
    # advice also announces cooldown_started (ticket #28) -- read it too,
    # before the trailing-data check below, or it would be mistaken for
    # an unexpected second reply.
    first_cooldown_message = client.receive()
    client.send(_glance_message())

    thread.join(timeout=2)

    assert first_reply == {"type": "speak", "outcome": "advice", "text": "take a short break"}
    assert first_cooldown_message == {"type": "cooldown_started", "duration_seconds": 600.0}
    # The provider was only ever consulted once: the second glance was
    # dropped by JudgeLoop.on_glance's cooldown check before calling
    # provider.judge at all -- proof the same stateful JudgeLoop handled
    # both messages, not a fresh one per message.
    assert provider.judge_calls == 1

    # No second `speak` message: either nothing more arrives within the
    # window (still-blocked read -> timeout) or the server thread's
    # connection object is torn down once `serve_two` returns, closing the
    # socket (-> an empty read, i.e. EOF). Either way, no data was sent.
    client_sock.settimeout(0.3)
    try:
        trailing_data = client_sock.recv(4096)
    except socket.timeout:
        trailing_data = b""
    assert trailing_data == b""


def test_user_reply_during_cooldown_clears_it_and_lets_the_next_glance_through(caplog):
    """Ticket #11: a `user_reply` received while in Cooldown clears it
    immediately (per kibitz-v0-spec.md's Cadence defaults), so the next
    `glance` on the same connection reaches the provider again instead of
    being dropped — unlike test_cooldown_persists_across_multiple_glances_
    on_one_connection above, where no reply arrives and the second glance
    stays dropped.
    """
    path = _socket_path()
    server = BrainServer(path)
    provider = FakeProvider("advice", "take a short break")
    clock = FakeClock(now=1000.0)

    def serve_three():
        conn = server.accept()
        judge_loop = JudgeLoop(provider, conn, clock, random.Random())
        handle_one_message(conn, judge_loop)  # glance #1: advice -> speaks, enters cooldown
        with caplog.at_level(logging.INFO):
            handle_one_message(conn, judge_loop)  # user_reply: clears cooldown
        handle_one_message(conn, judge_loop)  # glance #2: cooldown cleared -> reaches provider again

    thread = threading.Thread(target=serve_three)
    thread.start()

    client_sock = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
    client_sock.connect(path)
    client = NDJSONConnection(client_sock)
    client.send(_glance_message())
    first_reply = client.receive()
    first_cooldown_started = client.receive()  # ticket #28: advice also announces this
    client.send({"type": "user_reply", "transcript": "sure, let's try that"})
    cooldown_ended = client.receive()  # ticket #28: the reply clears an *active* Cooldown early
    client.send(_glance_message())
    second_reply = client.receive()
    second_cooldown_started = client.receive()

    thread.join(timeout=2)

    assert first_reply == {"type": "speak", "outcome": "advice", "text": "take a short break"}
    assert first_cooldown_started == {"type": "cooldown_started", "duration_seconds": 600.0}
    assert cooldown_ended == {"type": "cooldown_ended"}
    assert second_reply == {"type": "speak", "outcome": "advice", "text": "take a short break"}
    assert second_cooldown_started == {"type": "cooldown_started", "duration_seconds": 600.0}
    assert provider.judge_calls == 2
    assert any("user_reply" in record.message for record in caplog.records)


def test_settings_update_changes_cooldown_duration_on_the_live_judge_loop(caplog):
    """Ticket #13 seam 3: a `settings_update` message changes the already-
    constructed, stateful `JudgeLoop`'s cooldown duration for subsequent
    `on_glance` calls on the same connection -- not just at construction.

    Sequence: glance #1 speaks and enters Cooldown under the OLD (600s)
    duration; `settings_update` shortens it to 5s; the clock advances 10s
    (past the new duration, nowhere near the old one); glance #2 should
    reach the provider again because Cooldown has elapsed under the new,
    shorter duration.
    """
    path = _socket_path()
    server = BrainServer(path)
    provider = FakeProvider("advice", "take a short break")
    clock = FakeClock(now=1000.0)

    def serve_three():
        conn = server.accept()
        judge_loop = JudgeLoop(provider, conn, clock, random.Random())
        handle_one_message(conn, judge_loop)  # glance #1: advice -> speaks, enters cooldown (600s)
        with caplog.at_level(logging.INFO):
            handle_one_message(conn, judge_loop)  # settings_update: cooldown -> 5s
        handle_one_message(conn, judge_loop)  # glance #2: new duration already elapsed -> reaches provider

    thread = threading.Thread(target=serve_three)
    thread.start()

    client_sock = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
    client_sock.connect(path)
    client = NDJSONConnection(client_sock)
    client.send(_glance_message())
    first_reply = client.receive()
    first_cooldown_started = client.receive()  # ticket #28: advice also announces this, at the OLD duration
    client.send({"type": "settings_update", "cooldown_duration_seconds": 5.0})
    clock.advance(10.0)
    client.send(_glance_message())
    second_reply = client.receive()
    second_cooldown_started = client.receive()  # announced at the NEW (live) duration this time

    thread.join(timeout=2)

    assert first_reply == {"type": "speak", "outcome": "advice", "text": "take a short break"}
    assert first_cooldown_started == {"type": "cooldown_started", "duration_seconds": 600.0}
    assert second_reply == {"type": "speak", "outcome": "advice", "text": "take a short break"}
    assert second_cooldown_started == {"type": "cooldown_started", "duration_seconds": 5.0}
    assert provider.judge_calls == 2
    assert any("settings_update" in record.message for record in caplog.records)


def test_a_malformed_settings_update_is_dropped_rather_than_crashing_the_server(caplog):
    """Code-review finding: unlike the `glance` path's deliberate
    `MalformedGlance` catch, the `settings_update` handler's `float(...)`
    conversion was unguarded -- a non-numeric `cooldown_duration_seconds`
    raised out of `handle_one_message`, and since `main.serve_forever`'s
    accept loop only catches `ConnectionClosed`, that would kill the whole
    Brain process for every connected Shell, not just drop one bad
    message. Must behave like `MalformedGlance`: logged and dropped.
    """
    path = _socket_path()
    server = BrainServer(path)

    def serve_two():
        conn = server.accept()
        judge_loop = JudgeLoop(FakeProvider("silence"), conn, FakeClock(), random.Random())
        with caplog.at_level(logging.INFO):
            handle_one_message(conn, judge_loop)  # malformed settings_update: must not raise
        handle_one_message(conn, judge_loop)  # connection must still be usable afterward

    thread = threading.Thread(target=serve_two)
    thread.start()

    client_sock = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
    client_sock.connect(path)
    # A guard, not the thing under test: if the bug this test targets were
    # still present, the server thread would die on the first message and
    # never send a reply, which would otherwise hang this test forever on
    # a blocking read.
    client_sock.settimeout(2.0)
    client = NDJSONConnection(client_sock)
    client.send({"type": "settings_update", "cooldown_duration_seconds": "not-a-number"})
    client.send({"type": "ping"})
    reply = client.receive()

    thread.join(timeout=2)  # a crash in the server thread would leave this hanging/erroring

    assert reply == {"type": "pong"}
    assert any("settings_update" in record.message for record in caplog.records)


def test_user_reply_outside_cooldown_is_logged_and_does_not_crash(caplog):
    """Ticket #11: a `user_reply` with no pending question (Cooldown
    already inactive) must not crash or misbehave -- just get logged.
    """
    path = _socket_path()
    server = BrainServer(path)

    def serve_one():
        conn = server.accept()
        judge_loop = JudgeLoop(FakeProvider("silence"), conn, FakeClock(), random.Random())
        with caplog.at_level(logging.INFO):
            handle_one_message(conn, judge_loop)

    thread = threading.Thread(target=serve_one)
    thread.start()

    client_sock = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
    client_sock.connect(path)
    client = NDJSONConnection(client_sock)
    client.send({"type": "user_reply", "transcript": "hello?"})

    thread.join(timeout=2)  # no exception propagates out of the server thread

    assert any("user_reply" in record.message for record in caplog.records)
