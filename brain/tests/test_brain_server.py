import json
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
