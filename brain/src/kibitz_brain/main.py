import argparse
import logging
import os
import random
import time

from kibitz_brain.ipc import BrainServer, ConnectionClosed, handle_one_message
from kibitz_brain.orchestrator import JudgeLoop
from kibitz_brain.providers.gemini import GeminiFlashProvider

DEFAULT_SOCKET_PATH = os.path.expanduser("~/.kibitz/run/kibitz.sock")


class WallClock:
    """The real `clock` dependency `JudgeLoop` expects in production: a
    `.now()` returning wall-clock seconds. Tests use the fake clocks in
    brain/tests/test_orchestrator.py and brain/tests/test_brain_server.py
    instead, per this project's Testing Decisions (no real wall-clock wait
    in a test).
    """

    def now(self) -> float:
        return time.time()


def serve_forever(socket_path: str, provider_factory=GeminiFlashProvider) -> None:
    os.makedirs(os.path.dirname(socket_path), exist_ok=True)
    server = BrainServer(socket_path)
    # Constructed once at startup, not per connection: a missing
    # GEMINI_API_KEY (MissingAPIKeyError) then fails loudly immediately,
    # rather than only once the first Shell connects and sends a glance.
    provider = provider_factory()
    print(f"kibitz Brain listening on {socket_path}")
    while True:
        conn = server.accept()
        # One JudgeLoop per connection's lifetime (ticket #8): Cooldown
        # state must persist across every glance sent on this connection,
        # not be reconstructed per message. `conn` itself is passed as the
        # transport -- it already satisfies JudgeLoop's `transport.send(dict)`
        # port, and is also the Shell's own reply channel for a `speak`
        # message, so no separate wrapper object is needed.
        judge_loop = JudgeLoop(provider, conn, WallClock(), random.Random())
        try:
            while True:
                handle_one_message(conn, judge_loop)
        except ConnectionClosed:
            continue  # Shell disconnected/reconnected; keep serving.


def main() -> None:
    parser = argparse.ArgumentParser(description="kibitz Brain")
    parser.add_argument("--socket", default=DEFAULT_SOCKET_PATH)
    args = parser.parse_args()
    logging.basicConfig(level=logging.INFO, format="%(asctime)s %(name)s %(message)s")
    serve_forever(args.socket)


if __name__ == "__main__":
    main()
