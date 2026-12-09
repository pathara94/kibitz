import json
import os
import socket


class ConnectionClosed(Exception):
    """Raised when the peer has closed the connection."""


class NDJSONConnection:
    """One newline-delimited-JSON message per line, over a connected socket."""

    def __init__(self, sock: socket.socket):
        self._sock = sock
        self._reader = sock.makefile("rb")

    def send(self, obj: dict) -> None:
        line = json.dumps(obj) + "\n"
        self._sock.sendall(line.encode())

    def receive(self) -> dict:
        line = self._reader.readline()
        if line == b"":
            raise ConnectionClosed()
        return json.loads(line.decode())


class BrainServer:
    """Listens on a Unix domain socket and accepts one client at a time."""

    def __init__(self, path: str):
        if os.path.exists(path):
            os.remove(path)
        self._listener = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
        self._listener.bind(path)
        self._listener.listen(1)

    def accept(self) -> NDJSONConnection:
        client_sock, _ = self._listener.accept()
        return NDJSONConnection(client_sock)


def handle_one_message(conn: NDJSONConnection) -> None:
    message = conn.receive()
    if message.get("type") == "ping":
        conn.send({"type": "pong"})
