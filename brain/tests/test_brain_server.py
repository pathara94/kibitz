import base64
import json
import logging
import socket
import tempfile
import threading
from pathlib import Path

from kibitz_brain.ipc import BrainServer, NDJSONConnection, handle_one_message


def _socket_path() -> str:
    return str(Path(tempfile.mkdtemp()) / "kibitz.sock")


def test_server_accepts_a_client_and_handles_one_ping_pong():
    path = _socket_path()
    server = BrainServer(path)

    def serve_one():
        conn = server.accept()
        handle_one_message(conn)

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
        handle_one_message(conn)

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
        handle_one_message(conn)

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
        handle_one_message(conn)

    thread = threading.Thread(target=serve_one)
    thread.start()

    client_sock = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
    client_sock.connect(path)
    client = NDJSONConnection(client_sock)
    client.send({"type": "ping"})
    reply = client.receive()

    thread.join(timeout=2)
    assert reply == {"type": "pong"}
