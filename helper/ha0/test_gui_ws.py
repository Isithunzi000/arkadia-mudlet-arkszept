#!/usr/bin/env python3
"""Integracyjne bramki WebSocket i statycznych assetow trybu `gui serve`.

Wymaga zbudowanego helpera. Domyslna sciezka: helper/ha0/build/arkszept-audio;
mozna ja zmienic przez ARKSZEPT_HA0_BIN. Test nie uzywa CI jako dowodu RED.
Kontrakt: docs/GUI-MOSTEK.md (Fala B).
"""
import base64
import hashlib
import http.client
import json
import os
from pathlib import Path
import socket
import struct
import tempfile
import time
import unittest

from test_gui_server import BIN, Serve, free_port  # noqa: F401  (BIN, reuse)

WS_GUID = "258EAFA5-E914-47DA-95CA-C5AB0DC85B11"


def ws_accept(key: str) -> str:
    digest = hashlib.sha1((key + WS_GUID).encode()).digest()
    return base64.b64encode(digest).decode()


class HandshakeError(Exception):
    def __init__(self, status, body):
        super().__init__(f"handshake odpowiedz {status}: {body!r}")
        self.status = status
        self.body = body


class WSClient:
    """Minimalny klient WS (RFC 6455): ramki tekstowe, maskowane wysylki."""

    def __init__(self, port, token, key="MDEyMzQ1Njc4OWFiY2RlZg==",
                 path="/ws"):
        self.sock = socket.create_connection(("127.0.0.1", port), timeout=10)
        self.buffer = b""
        request = (
            f"GET {path}?token={token} HTTP/1.1\r\n"
            "Host: 127.0.0.1\r\n"
            "Upgrade: websocket\r\n"
            "Connection: Upgrade\r\n"
            f"Sec-WebSocket-Key: {key}\r\n"
            "Sec-WebSocket-Version: 13\r\n"
            "\r\n")
        self.sock.sendall(request.encode())
        headers = self._read_http_headers()
        status = int(headers["__status__"])
        if status != 101:
            length = int(headers.get("content-length", "0"))
            body = self._read_exact(length) if length else b""
            raise HandshakeError(status, body)
        if headers.get("sec-websocket-accept") != ws_accept(key):
            raise HandshakeError(status, b"zly Sec-WebSocket-Accept")

    def _read_http_headers(self):
        while b"\r\n\r\n" not in self.buffer:
            chunk = self.sock.recv(4096)
            if not chunk:
                raise ConnectionError("gniazdo zamkniete w trakcie naglowkow")
            self.buffer += chunk
        raw, self.buffer = self.buffer.split(b"\r\n\r\n", 1)
        lines = raw.decode().split("\r\n")
        headers = {"__status__": int(lines[0].split()[1])}
        for line in lines[1:]:
            name, _, value = line.partition(":")
            headers[name.strip().lower()] = value.strip()
        return headers

    def _read_exact(self, count):
        while len(self.buffer) < count:
            chunk = self.sock.recv(65536)
            if not chunk:
                raise ConnectionError("gniazdo zamkniete")
            self.buffer += chunk
        data, self.buffer = self.buffer[:count], self.buffer[count:]
        return data

    def _send_frame(self, opcode, payload, masked=True, fin=True):
        first = (0x80 if fin else 0x00) | opcode
        mask_bit = 0x80 if masked else 0x00
        length = len(payload)
        if length < 126:
            header = struct.pack("!BB", first, mask_bit | length)
        elif length < 65536:
            header = struct.pack("!BBH", first, mask_bit | 126, length)
        else:
            header = struct.pack("!BBQ", first, mask_bit | 127, length)
        if masked:
            mask = b"\x01\x02\x03\x04"
            payload = bytes(b ^ mask[i % 4] for i, b in enumerate(payload))
            self.sock.sendall(header + mask + payload)
        else:
            self.sock.sendall(header + payload)

    def send_text(self, text, **kwargs):
        self._send_frame(0x1, text.encode(), **kwargs)

    def send_binary(self, payload, **kwargs):
        self._send_frame(0x2, payload, **kwargs)

    def ping(self, payload=b""):
        self._send_frame(0x9, payload)

    def close(self, code=1000):
        try:
            self._send_frame(0x8, struct.pack("!H", code))
            self.sock.shutdown(socket.SHUT_WR)
        except OSError:
            pass

    def recv_frame(self):
        header = self._read_exact(2)
        first, second = header[0], header[1]
        fin = bool(first & 0x80)
        opcode = first & 0x0F
        masked = bool(second & 0x80)
        length = second & 0x7F
        if length == 126:
            length = struct.unpack("!H", self._read_exact(2))[0]
        elif length == 127:
            length = struct.unpack("!Q", self._read_exact(8))[0]
        mask = self._read_exact(4) if masked else b""
        payload = self._read_exact(length) if length else b""
        if masked:
            payload = bytes(b ^ mask[i % 4] for i, b in enumerate(payload))
        return fin, opcode, payload


class TestGuiWS(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        if not BIN.is_file():
            raise AssertionError("brak natywnego helpera HA0: " + str(BIN))

    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory(prefix="arkszept-gui-ws-")
        self.dir = Path(self.tmp.name)

    def tearDown(self):
        self.tmp.cleanup()

    def connect(self, serve, **kwargs):
        return WSClient(serve.info["port"], serve.token, **kwargs)

    def test_handshake_i_hello(self):
        serve = Serve(self.dir)
        try:
            client = self.connect(serve)
            fin, opcode, payload = client.recv_frame()
            self.assertTrue(fin)
            self.assertEqual(opcode, 0x1, "ramka tekstowa")
            envelope = json.loads(payload)
            self.assertEqual(envelope["type"], "hello")
            self.assertEqual(envelope["seq"], 1)
            client.close()
        finally:
            serve.shutdown()

    def test_handshake_wymaga_tokenu(self):
        serve = Serve(self.dir)
        try:
            with self.assertRaises(HandshakeError) as ctx:
                WSClient(serve.info["port"], "zly-token")
            self.assertEqual(ctx.exception.status, 403)
            with self.assertRaises(HandshakeError) as ctx2:
                WSClient(serve.info["port"], "")
            self.assertIn(ctx2.exception.status, (403, 400))
        finally:
            serve.shutdown()

    def test_drugi_klient_dostaje_409(self):
        serve = Serve(self.dir)
        try:
            first = self.connect(serve)
            first.recv_frame()  # hello
            with self.assertRaises(HandshakeError) as ctx:
                self.connect(serve)
            self.assertEqual(ctx.exception.status, 409)
            first.ping(b"x")
            fin, opcode, _ = first.recv_frame()
            self.assertEqual(opcode, 0xA, "pierwszy klient zywy")
            first.close()
        finally:
            serve.shutdown()

    def test_ramka_tekstowa_laduje_w_inbox(self):
        serve = Serve(self.dir)
        try:
            client = self.connect(serve)
            client.recv_frame()  # hello
            client.send_text(json.dumps(
                {"v": 1, "type": "send", "payload": {"cmd": "look"}}))
            status, data = serve.request(
                "GET", "/poll?after=1&inboxAfter=0")
            self.assertEqual(status, 200)
            body = json.loads(data)
            self.assertEqual(body["inbox"][0]["type"], "send")
            self.assertEqual(body["inbox"][0]["payload"]["cmd"], "look")
            self.assertEqual(body["inboxNext"], body["inbox"][0]["seq"])
            client.close()
        finally:
            serve.shutdown()

    def test_inbox_zbiera_wiele_i_inbox_after(self):
        serve = Serve(self.dir)
        try:
            client = self.connect(serve)
            client.recv_frame()  # hello
            # Sekwencyjnie: poll N jest kauzalnie PO ramce N (ramka wyslana
            # przed otwarciem polaczenia HTTP), wiec deterministyczny.
            client.send_text(json.dumps({"v": 1, "type": "print",
                                         "payload": {"text": "a"}}))
            body = json.loads(serve.request(
                "GET", "/poll?after=1&inboxAfter=0")[1])
            self.assertEqual([e["type"] for e in body["inbox"]], ["print"])
            first = body["inbox"][0]["seq"]
            client.send_text(json.dumps({"v": 1, "type": "storage-set",
                                         "payload": {"k": "x", "v": "1"}}))
            body2 = json.loads(serve.request(
                "GET", "/poll?after=1&inboxAfter=" + str(first))[1])
            self.assertEqual([e["type"] for e in body2["inbox"]],
                             ["storage-set"], "inboxAfter spozyty")
            self.assertEqual(body2["inboxNext"], body2["inbox"][0]["seq"])
            # Zuzyte inbox = pusty; poll ze zdarzeniem shim zwroci inbox [].
            serve.post_event({"v": 1, "type": "line", "payload": {}})
            body3 = json.loads(serve.request(
                "GET", "/poll?after=1&inboxAfter="
                + str(body2["inboxNext"]))[1])
            self.assertEqual(body3["inbox"], [], "inbox po odebraniu pusty")
            self.assertEqual(body3["events"][0]["type"], "line")
            client.close()
        finally:
            serve.shutdown()

    def test_event_z_shim_pychany_ramka_ws(self):
        serve = Serve(self.dir)
        try:
            client = self.connect(serve)
            client.recv_frame()  # hello
            status, _ = serve.post_event(
                {"v": 1, "type": "line", "payload": {"text": "szept"}})
            self.assertEqual(status, 200)
            fin, opcode, payload = client.recv_frame()
            self.assertEqual(opcode, 0x1)
            envelope = json.loads(payload)
            self.assertEqual(envelope["type"], "line")
            self.assertGreater(envelope["seq"], 1)
            client.close()
        finally:
            serve.shutdown()

    def test_nienamaskowana_ramka_zamyka_1002(self):
        serve = Serve(self.dir)
        try:
            client = self.connect(serve)
            client.recv_frame()  # hello
            client.send_text('{"v":1,"type":"send","payload":{}}',
                             masked=False)
            fin, opcode, payload = client.recv_frame()
            self.assertEqual(opcode, 0x8, "ramka zamykajaca")
            self.assertEqual(struct.unpack("!H", payload[:2])[0], 1002)
            client.sock.close()
        finally:
            serve.shutdown()

    def test_ramka_binarna_zamyka_1003(self):
        serve = Serve(self.dir)
        try:
            client = self.connect(serve)
            client.recv_frame()  # hello
            client.send_binary(b"\x00\x01")
            _, opcode, payload = client.recv_frame()
            self.assertEqual(opcode, 0x8)
            self.assertEqual(struct.unpack("!H", payload[:2])[0], 1003)
            client.sock.close()
        finally:
            serve.shutdown()

    def test_fragmentacja_zamyka_1003(self):
        serve = Serve(self.dir)
        try:
            client = self.connect(serve)
            client.recv_frame()  # hello
            client.send_text('{"v":1,"type":"send","payload":{}}', fin=False)
            _, opcode, payload = client.recv_frame()
            self.assertEqual(opcode, 0x8)
            self.assertEqual(struct.unpack("!H", payload[:2])[0], 1003)
            client.sock.close()
        finally:
            serve.shutdown()

    def test_zly_json_w_ramce_zamyka_1003(self):
        serve = Serve(self.dir)
        try:
            client = self.connect(serve)
            client.recv_frame()  # hello
            client.send_text("nie-json")
            _, opcode, payload = client.recv_frame()
            self.assertEqual(opcode, 0x8)
            self.assertEqual(struct.unpack("!H", payload[:2])[0], 1003)
            client.sock.close()
        finally:
            serve.shutdown()

    def test_ping_pong(self):
        serve = Serve(self.dir)
        try:
            client = self.connect(serve)
            client.recv_frame()  # hello
            client.ping(b"ab")
            fin, opcode, payload = client.recv_frame()
            self.assertEqual(opcode, 0xA, "pong")
            self.assertEqual(payload, b"ab")
            client.close()
        finally:
            serve.shutdown()

    def test_close_handshake_i_helper_zyje(self):
        serve = Serve(self.dir)
        try:
            client = self.connect(serve)
            client.recv_frame()  # hello
            client.close()
            fin, opcode, payload = client.recv_frame()
            self.assertEqual(opcode, 0x8, "echo close")
            status, _ = serve.request("POST", "/ping", "{}")
            self.assertEqual(status, 200, "helper dziala po zamknieciu WS")
            reconnect = self.connect(serve)
            reconnect.recv_frame()
            reconnect.close()
        finally:
            serve.shutdown()

    def test_ramka_ponad_64kb_zamyka_1009(self):
        serve = Serve(self.dir)
        try:
            client = self.connect(serve)
            client.recv_frame()  # hello
            big = json.dumps({"v": 1, "type": "print",
                              "payload": {"text": "x" * 70000}})
            client.send_text(big)
            _, opcode, payload = client.recv_frame()
            self.assertEqual(opcode, 0x8)
            self.assertEqual(struct.unpack("!H", payload[:2])[0], 1009)
            client.sock.close()
        finally:
            serve.shutdown()

    def test_hello_czeka_na_kolejnego_klienta_po_reconnect(self):
        serve = Serve(self.dir)
        try:
            client = self.connect(serve)
            client.recv_frame()  # hello
            client.close()
            _, _, _ = client.recv_frame()  # echo close
            later = self.connect(serve)
            fin, opcode, payload = later.recv_frame()
            self.assertEqual(json.loads(payload)["type"], "hello")
            later.close()
        finally:
            serve.shutdown()


class TestGuiStatic(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        if not BIN.is_file():
            raise AssertionError("brak natywnego helpera HA0: " + str(BIN))

    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory(prefix="arkszept-gui-ui-")
        self.dir = Path(self.tmp.name)
        self.ui = self.dir / "uiroot"
        self.ui.mkdir()
        (self.ui / "index.html").write_text(
            "<html><body><!--TOKEN--></body></html>")
        # Uklad 1:1 z paczka: --ui wskazuje katalog gui/, a moduly panelu
        # i assety leza w jego podkatalogu ui/ (serwowane pod /ui/...).
        subui = self.ui / "ui"
        subui.mkdir()
        (subui / "app.js").write_text("console.log(1);")
        (subui / "mod.wasm").write_bytes(b"\x00asm\x01\x00\x00\x00")
        sub = subui / "sub"
        sub.mkdir()
        (sub / "style.css").write_text("body{}")

    def tearDown(self):
        self.tmp.cleanup()

    def request_headers(self, serve, method, path):
        conn = http.client.HTTPConnection("127.0.0.1", serve.info["port"],
                                          timeout=10)
        conn.request(method, path, headers={
            "Authorization": "Bearer " + serve.token})
        response = conn.getresponse()
        data = response.read()
        headers = dict(response.getheaders())
        conn.close()
        return response.status, headers, data

    def test_index_z_podstawionym_tokenem(self):
        serve = Serve(self.dir, ui_dir=self.ui)
        try:
            status, headers, data = self.request_headers(serve, "GET", "/")
            self.assertEqual(status, 200)
            self.assertIn("text/html", headers.get("Content-Type", ""))
            text = data.decode()
            self.assertIn(serve.token, text, "token podstawiony")
            self.assertNotIn("<!--TOKEN-->", text, "znacznik zastapiony")
        finally:
            serve.shutdown()

    def test_typy_mime_i_pliki(self):
        serve = Serve(self.dir, ui_dir=self.ui)
        try:
            status, headers, _ = self.request_headers(serve, "GET",
                                                      "/ui/app.js")
            self.assertEqual(status, 200)
            self.assertIn("javascript", headers.get("Content-Type", ""))
            status, headers, _ = self.request_headers(serve, "GET",
                                                      "/ui/mod.wasm")
            self.assertEqual(status, 200)
            self.assertEqual(headers.get("Content-Type"),
                             "application/wasm")
            status, headers, _ = self.request_headers(serve, "GET",
                                                      "/ui/sub/style.css")
            self.assertEqual(status, 200)
            self.assertIn("text/css", headers.get("Content-Type", ""))
        finally:
            serve.shutdown()

    def test_travelsal_i_braki(self):
        serve = Serve(self.dir, ui_dir=self.ui)
        try:
            status, _, _ = self.request_headers(serve, "GET", "/ui/../secret")
            self.assertEqual(status, 400, "sciezka z .. odrzucona")
            status, _, _ = self.request_headers(serve, "GET", "/ui/brak.js")
            self.assertEqual(status, 404)
            status, _, _ = self.request_headers(serve, "POST", "/ui/app.js")
            self.assertEqual(status, 404, "tylko GET serwuje assety")
        finally:
            serve.shutdown()

    def test_root_poza_ui_niedostepny(self):
        serve = Serve(self.dir, ui_dir=self.ui)
        try:
            status, _, _ = self.request_headers(serve, "GET", "/secret")
            self.assertEqual(status, 404)
        finally:
            serve.shutdown()

    def test_bez_ui_dir_assety_nieistnieja(self):
        serve = Serve(self.dir)
        try:
            status, _, _ = self.request_headers(serve, "GET", "/")
            self.assertEqual(status, 404)
            status, _, _ = self.request_headers(serve, "GET", "/ui/app.js")
            self.assertEqual(status, 404)
        finally:
            serve.shutdown()


if __name__ == "__main__":
    unittest.main()
