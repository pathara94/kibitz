import json
import socket

import pytest

from kibitz_brain.ipc import ConnectionClosed, NDJSONConnection


def test_send_writes_a_single_newline_delimited_json_frame():
    sock_a, sock_b = socket.socketpair()
    conn = NDJSONConnection(sock_a)

    conn.send({"type": "ping"})

    raw = sock_b.recv(4096).decode()
    assert raw.endswith("\n")
    assert raw.count("\n") == 1
    assert json.loads(raw) == {"type": "ping"}


def test_receive_parses_one_ndjson_frame_into_a_dict():
    sock_a, sock_b = socket.socketpair()
    conn = NDJSONConnection(sock_a)

    sock_b.sendall(b'{"type": "pong"}\n')

    assert conn.receive() == {"type": "pong"}


def test_receive_raises_connection_closed_when_peer_closes():
    sock_a, sock_b = socket.socketpair()
    conn = NDJSONConnection(sock_a)

    sock_b.close()

    with pytest.raises(ConnectionClosed):
        conn.receive()
