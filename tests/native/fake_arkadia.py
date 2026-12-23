#!/usr/bin/env python3
"""Minimalny, lokalny serwer Telnet/GMCP dla natywnego E2E Mudleta.

Symulowane są wyłącznie granice gry: negocjacja GMCP, imię postaci,
komendy szeptu/telepatii, echo nadawcy i dostarczenie do drugiego profilu.
"""
from __future__ import annotations

import argparse
import json
import socket
import socketserver
import threading
import time
from pathlib import Path

IAC, WILL, SB, SE, GMCP = 255, 251, 250, 240, 201


class State:
    def __init__(self, log_path: Path):
        self.log_path = log_path
        self.lock = threading.Lock()
        self.clients: dict[socket.socket, str] = {}
        self.sockets: dict[str, socket.socket] = {}

    def log(self, event: str, **data: object) -> None:
        row = {"ts": time.time(), "event": event, **data}
        with self.lock:
            with self.log_path.open("a", encoding="utf-8") as handle:
                handle.write(json.dumps(row, ensure_ascii=False) + "\n")

    def send_line(self, sock: socket.socket, text: str) -> None:
        sock.sendall(text.encode("utf-8") + b"\r\n")

    def send_gmcp_name(self, sock: socket.socket, name: str) -> None:
        payload = f'Char.Info {{"name":"{name}"}}'.encode("ascii")
        sock.sendall(bytes((IAC, SB, GMCP)) + payload + bytes((IAC, SE)))
        self.log("gmcp_name", name=name)

    def assign(self, sock: socket.socket, name: str) -> None:
        with self.lock:
            old = self.clients.get(sock)
            if old:
                self.sockets.pop(old, None)
            self.clients[sock] = name
            self.sockets[name] = sock
        self.log("login", name=name)
        self.send_gmcp_name(sock, name)

    def remove(self, sock: socket.socket) -> None:
        with self.lock:
            name = self.clients.pop(sock, None)
            if name and self.sockets.get(name) is sock:
                self.sockets.pop(name, None)
        self.log("disconnect", name=name)

    def command(self, sock: socket.socket, line: str) -> None:
        sender = self.clients.get(sock)
        if line.startswith("f9a-login "):
            self.assign(sock, line.split(" ", 1)[1].strip())
            return
        if not sender:
            self.log("command_before_login", line=line)
            return
        self.log("command", sender=sender, line=line)
        if line.startswith("f9a-raw "):
            # Wtrys surowej linii gry do wybranego klienta (wiersz 11
            # macierzy: szyfrogram obcy / zdeformowany marker / obce
            # echo). Nadawca komendy to klient sterujacy, cel podany
            # wprost — serwer tylko dostarcza linie jak z gry.
            rest = line[len("f9a-raw "):]
            target_name, _, raw_text = rest.partition(" ")
            with self.lock:
                target_sock = self.sockets.get(target_name)
            if target_sock is None:
                self.log("raw_target_missing", sender=sender,
                         target=target_name)
                return
            self.send_line(target_sock, raw_text)
            self.log("raw_injected", sender=sender, target=target_name,
                     line=raw_text)
            return
        target = None
        medium = "szept"
        if line.startswith("szepnij "):
            rest = line[len("szepnij "):]
            target_form, payload = rest.split(" ", 1)
            target = {"bobowi": "Bob", "alicji": "Alice"}.get(
                target_form.lower(), target_form)
            echo_target = {"Bob": "Bobowi", "Alice": "Alicji"}.get(target, target_form)
            self.send_line(sock, f"Szepczesz do {echo_target}: {payload}")
        elif line.startswith("pomysl do "):
            rest = line[len("pomysl do "):]
            target_form, payload = rest.split(" ", 1)
            target = {"Boba": "Bob", "Alicji": "Alice"}.get(target_form, target_form)
            medium = "telepatia"
            self.send_line(sock, f"Myslisz do {target_form}: {payload}")
        else:
            return
        with self.lock:
            recipient = self.sockets.get(target or "")
        if recipient is None:
            self.send_line(sock, "Wydaje sie, ze nikt cie nie uslyszal.")
            return
        try:
            if medium == "telepatia":
                self.send_line(recipient, f"W twoim umysle rozbrzmiewa glos {sender}: {payload}")
            else:
                self.send_line(recipient, f"{sender} szepcze do ciebie: {payload}")
            self.log("delivered", sender=sender, recipient=target, medium=medium)
        except OSError as error:
            self.log("delivery_error", error=str(error))


def telnet_text(buffer: bytes) -> tuple[bytes, bytes]:
    """Usuwa ramki IAC/GMCP także wtedy, gdy dzielą pakiet TCP."""
    output = bytearray()
    index = 0
    while index < len(buffer):
        marker = buffer.find(bytes((IAC,)), index)
        if marker < 0:
            output.extend(buffer[index:])
            index = len(buffer)
            break
        output.extend(buffer[index:marker])
        if marker + 1 >= len(buffer):
            index = marker
            break
        command = buffer[marker + 1]
        if command == IAC:
            output.append(IAC)
            index = marker + 2
        elif command == SB:
            end = buffer.find(bytes((IAC, SE)), marker + 2)
            if end < 0:
                index = marker
                break
            index = end + 2
        elif command in (251, 252, 253, 254):
            if marker + 2 >= len(buffer):
                index = marker
                break
            index = marker + 3
        else:
            index = marker + 2
    return bytes(output), buffer[index:]


class Handler(socketserver.BaseRequestHandler):
    def handle(self) -> None:
        sock = self.request
        state: State = self.server.state  # type: ignore[attr-defined]
        sock.settimeout(1.0)
        sock.sendall(bytes((IAC, WILL, GMCP)))
        network_buffer, text_buffer = b"", b""
        try:
            while not self.server.stop_event.is_set():  # type: ignore[attr-defined]
                try:
                    chunk = sock.recv(65536)
                except socket.timeout:
                    continue
                except OSError:
                    break
                if not chunk:
                    break
                network_buffer += chunk
                plain, network_buffer = telnet_text(network_buffer)
                text_buffer += plain
                while b"\n" in text_buffer:
                    raw, text_buffer = text_buffer.split(b"\n", 1)
                    line = raw.rstrip(b"\r").decode("utf-8", "replace")
                    if line:
                        state.command(sock, line)
        finally:
            state.remove(sock)


class Server(socketserver.ThreadingTCPServer):
    allow_reuse_address = True
    daemon_threads = True


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--port-file", type=Path, required=True)
    parser.add_argument("--log", type=Path, required=True)
    args = parser.parse_args()
    args.port_file.parent.mkdir(parents=True, exist_ok=True)
    args.log.parent.mkdir(parents=True, exist_ok=True)
    server = Server(("127.0.0.1", 0), Handler)
    server.state = State(args.log)
    server.stop_event = threading.Event()
    args.port_file.write_text(str(server.server_address[1]), encoding="ascii")
    thread = threading.Thread(target=server.serve_forever, daemon=True)
    thread.start()
    try:
        while True:
            time.sleep(0.2)
    except KeyboardInterrupt:
        pass
    finally:
        server.stop_event.set()
        server.shutdown()
        server.server_close()
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
