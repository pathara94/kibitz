import argparse
import logging
import os

from kibitz_brain.ipc import BrainServer, ConnectionClosed, handle_one_message

DEFAULT_SOCKET_PATH = os.path.expanduser("~/.kibitz/run/kibitz.sock")


def serve_forever(socket_path: str) -> None:
    os.makedirs(os.path.dirname(socket_path), exist_ok=True)
    server = BrainServer(socket_path)
    print(f"kibitz Brain listening on {socket_path}")
    while True:
        conn = server.accept()
        try:
            while True:
                handle_one_message(conn)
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
