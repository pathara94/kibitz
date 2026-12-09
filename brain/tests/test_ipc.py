import base64
import json
import socket

import pytest

from kibitz_brain.ipc import ConnectionClosed, MalformedGlance, NDJSONConnection, summarize_glance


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


def test_summarize_glance_reports_app_identity_and_decoded_image_byte_length():
    image_bytes = b"\xde\xad\xbe\xef\x00"
    message = {
        "type": "glance",
        "identity": {"kind": "app", "bundle_id": "com.microsoft.VSCode"},
        "image_base64": base64.b64encode(image_bytes).decode(),
    }

    summary = summarize_glance(message)

    assert summary["identity"] == {"kind": "app", "bundle_id": "com.microsoft.VSCode"}
    assert summary["image_bytes"] == len(image_bytes)


def test_summarize_glance_raises_malformed_glance_on_invalid_base64():
    message = {
        "type": "glance",
        "identity": {"kind": "app", "bundle_id": "com.microsoft.VSCode"},
        "image_base64": "not valid base64!!",
    }

    with pytest.raises(MalformedGlance):
        summarize_glance(message)


def test_summarize_glance_reports_site_identity_and_decoded_image_byte_length():
    image_bytes = b"\x01\x02\x03\x04\x05\x06\x07"
    message = {
        "type": "glance",
        "identity": {"kind": "site", "browser": "chrome", "url": "https://leetcode.com/problems/two-sum/"},
        "image_base64": base64.b64encode(image_bytes).decode(),
    }

    summary = summarize_glance(message)

    assert summary["identity"] == {
        "kind": "site",
        "browser": "chrome",
        "url": "https://leetcode.com/problems/two-sum/",
    }
    assert summary["image_bytes"] == len(image_bytes)
