import base64
import binascii
import json
import logging
import os
import socket

logger = logging.getLogger(__name__)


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


class MalformedGlance(Exception):
    """Raised when a `glance` message's `image_base64` field isn't valid
    base64. Caught by the message loop so one bad message from the Shell
    can't take down the whole Brain process.
    """


def summarize_glance(message: dict) -> dict:
    """Pure extraction for a `glance` message: identity plus the decoded
    image's byte length (not the image bytes themselves — the Brain only
    logs receipt for now, per ticket #5; judging the image comes later).
    """
    identity = message.get("identity", {})
    try:
        image_bytes = base64.b64decode(message.get("image_base64", ""), validate=True)
    except binascii.Error as exc:
        raise MalformedGlance(str(exc)) from exc
    return {"identity": identity, "image_bytes": len(image_bytes)}


def handle_one_message(conn: NDJSONConnection) -> None:
    message = conn.receive()
    if message.get("type") == "ping":
        conn.send({"type": "pong"})
    elif message.get("type") == "glance":
        try:
            summary = summarize_glance(message)
        except MalformedGlance as exc:
            logger.warning("dropped malformed glance message: %s", exc)
            return
        logger.info(
            "received glance: identity=%s image_bytes=%d",
            summary["identity"],
            summary["image_bytes"],
        )
