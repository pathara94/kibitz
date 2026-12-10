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


def decode_glance_image(message: dict) -> bytes:
    """Decodes a `glance` message's base64-encoded `image_base64` field into
    raw image bytes, ready to hand to `JudgeLoop.on_glance` (ticket #8).
    Raises `MalformedGlance` if the field isn't valid base64, so one bad
    message from the Shell can't take down the whole Brain process.
    """
    try:
        return base64.b64decode(message.get("image_base64", ""), validate=True)
    except binascii.Error as exc:
        raise MalformedGlance(str(exc)) from exc


def summarize_glance(message: dict) -> dict:
    """Pure extraction for a `glance` message: identity plus the decoded
    image's byte length. `handle_one_message` no longer calls this directly
    (it logs identity/length from its own single `decode_glance_image` call
    instead, to avoid decoding the image twice) — kept as its own tested,
    standalone utility for anything else that wants a cheap summary of a
    `glance` message without the full decoded bytes.
    """
    identity = message.get("identity", {})
    image_bytes = decode_glance_image(message)
    return {"identity": identity, "image_bytes": len(image_bytes)}


def handle_one_message(conn: NDJSONConnection, judge_loop) -> None:
    """Receives and dispatches exactly one NDJSON message from `conn`.

    `judge_loop` is one `JudgeLoop` (see orchestrator.py) constructed once
    per accepted Shell connection — not once per message — by the caller
    (`main.serve_forever`, or a test harness), so Cooldown state persists
    correctly across every glance taken on this connection (ticket #8).
    """
    message = conn.receive()
    message_type = message.get("type")
    if message_type == "ping":
        conn.send({"type": "pong"})
    elif message_type == "glance":
        try:
            image_bytes = decode_glance_image(message)
        except MalformedGlance as exc:
            logger.warning("dropped malformed glance message: %s", exc)
            return
        # Decoded once above (not via summarize_glance, which would decode
        # a second time) -- `image_bytes` doubles as the length logged below
        # and the bytes `judge_loop.on_glance` judges.
        logger.info(
            "received glance: identity=%s image_bytes=%d",
            message.get("identity", {}),
            len(image_bytes),
        )
        # on_glance internally sends `speak` over `conn` for a non-silence
        # outcome and manages Cooldown; nothing further to do here.
        judge_loop.on_glance(image_bytes)
    elif message_type == "settings_update":
        # Shell -> Brain (ticket #13): applied to this connection's live,
        # already-constructed `JudgeLoop` immediately via
        # `set_cooldown_duration_seconds`, per
        # docs/design/kibitz-v0-spec.md's Cadence defaults bullet
        # ("Settings-UI changes ... are sent Shell->Brain as a
        # `settings_update` NDJSON message ..., applied on receipt").
        # `kibitz-glance-loop` is the Shell process that sends this (it
        # already owns the live Brain connection); other fields may be
        # added by later tickets without changing this dispatch shape.
        cooldown_duration_seconds = message.get("cooldown_duration_seconds")
        if cooldown_duration_seconds is not None:
            try:
                parsed_cooldown_duration_seconds = float(cooldown_duration_seconds)
            except (TypeError, ValueError):
                # Code-review finding: unlike the `glance` path's deliberate
                # `MalformedGlance` catch, this conversion used to be
                # unguarded -- a non-numeric value raised out of this
                # function, and since `main.serve_forever`'s accept loop
                # only catches `ConnectionClosed`, that would have killed
                # the whole Brain process (every connected Shell), not
                # just dropped one bad message. Drop and log instead.
                logger.warning(
                    "dropped malformed settings_update: cooldown_duration_seconds=%r",
                    cooldown_duration_seconds,
                )
                return
            judge_loop.set_cooldown_duration_seconds(parsed_cooldown_duration_seconds)
        logger.info(
            "received settings_update: cooldown_duration_seconds=%s",
            cooldown_duration_seconds,
        )
    elif message_type == "check_in_request":
        # Ticket #19: an on-demand check-in (double-tap/long-press Fn with
        # no speech captured). Reuses `decode_glance_image` as-is, same as
        # `voice_query` above -- generic on the `image_base64` field.
        try:
            image_bytes = decode_glance_image(message)
        except MalformedGlance as exc:
            logger.warning("dropped malformed check_in_request message: %s", exc)
            return
        logger.info("received check_in_request: image_bytes=%d", len(image_bytes))
        judge_loop.on_check_in_request(image_bytes)
    elif message_type == "voice_query":
        # Ticket #26: a deliberate voice reply (double-tap/long-press Fn)
        # that expects a real response. Reuses `decode_glance_image` as-is
        # -- despite its name, it's generic on the `image_base64` field,
        # not specific to `glance` messages -- so one bad message here
        # can't take down the whole Brain process either.
        try:
            image_bytes = decode_glance_image(message)
        except MalformedGlance as exc:
            logger.warning("dropped malformed voice_query message: %s", exc)
            return
        transcript = message.get("transcript", "")
        # Never logs the transcript text itself -- same privacy precedent
        # as `user_reply` below (STT stays on-device; this log must not
        # become a second, durable copy of what the user said).
        logger.info(
            "received voice_query: transcript_length=%d image_bytes=%d",
            len(transcript),
            len(image_bytes),
        )
        judge_loop.on_voice_query(image_bytes, transcript)
    elif message_type == "user_reply":
        was_in_cooldown = judge_loop.in_cooldown()
        # Clears Cooldown immediately (per kibitz-v0-spec.md's Cadence
        # defaults); harmless no-op if no Cooldown is active.
        judge_loop.on_reply()
        # Logs receipt only -- never the transcript text itself. STT already
        # keeps audio on-device (requiresOnDeviceRecognition, per
        # kibitz-v0-spec.md's Voice I/O decision) specifically to avoid
        # persisting what the user said; writing the transcript into an
        # application log would reintroduce exactly that durable copy.
        logger.info(
            "received user_reply: transcript_length=%d cooldown_cleared=%s",
            len(message.get("transcript", "")),
            was_in_cooldown,
        )
