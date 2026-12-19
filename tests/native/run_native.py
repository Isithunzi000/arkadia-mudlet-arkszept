#!/usr/bin/env python3
"""Jedna bramka F9A: dwa niezależne procesy prawdziwego Mudleta 5.1.x.

Buduje izolowane HOME, uruchamia syntetyczny Telnet/GMCP, instaluje
produkcyjną paczkę XML i wykonuje media, restart oraz degradację helpera.
"""
from __future__ import annotations

import argparse
import configparser
import json
import os
from pathlib import Path
import re
import shutil
import signal
import struct
import subprocess
import sys
import tempfile
import time
import wave
import xml.sax.saxutils
import zlib

ROOT = Path(__file__).resolve().parents[2]
NATIVE = ROOT / "tests" / "native"
PROFILES = ("F9A-Alice", "F9A-Bob")
HELPER_ID = "linux-x86_64"


def qstring(value: str) -> bytes:
    encoded = value.encode("utf-16-be")
    return struct.pack(">I", len(encoded)) + encoded


def profile_xml(script: str) -> str:
    return """<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE MudletPackage>
<MudletPackage version="1.001">
<ScriptPackage><Script isActive="yes" isFolder="no"><name>F9A native runner</name>
<eventHandlerList /><script>""" + xml.sax.saxutils.escape(script) + """</script></Script></ScriptPackage>
</MudletPackage>
"""


def make_png(path: Path) -> None:
    width, height = 24, 16
    rows = []
    for y in range(height):
        row = bytearray((0,))
        for x in range(width):
            row.extend(((x * 10) % 256, (y * 15) % 256, (x * y) % 256, 255))
        rows.append(bytes(row))
    def chunk(kind: bytes, data: bytes) -> bytes:
        return struct.pack(">I", len(data)) + kind + data + struct.pack(">I", zlib.crc32(kind + data))
    path.write_bytes(b"\x89PNG\r\n\x1a\n"
        + chunk(b"IHDR", struct.pack(">IIBBBBB", width, height, 8, 6, 0, 0, 0))
        + chunk(b"IDAT", zlib.compress(b"".join(rows)))
        + chunk(b"IEND", b""))


def make_wav(path: Path) -> None:
    import math
    rate = 8000
    with wave.open(str(path), "wb") as output:
        output.setnchannels(1)
        output.setsampwidth(2)
        output.setframerate(rate)
        samples = bytearray()
        for index in range(rate // 2):
            value = int(7000 * math.sin(2 * math.pi * 440 * index / rate))
            samples.extend(struct.pack("<h", value))
        output.writeframes(samples)


def helper_target(home: Path, profile: str) -> Path:
    return home / ".config" / "mudlet" / "profiles" / profile / "helper" / HELPER_ID


def install_helpers(home: Path, source: Path | None = None, *,
                    plain: bool = False) -> None:
    # plain=True odtwarza realna instalacje paczki .mpackage: Mudlet przy
    # ekstrakcji zrzuca bity wykonywalne POSIX, wiec binaria przychodzi
    # jako 0644 (defekt HELPER_PERMISSION zgloszony przez ownera). Normalny
    # przebieg nadal nadaje 0755 recznie; tryb plain weryfikuje naprawe
    # chmod w probe na drodze end-to-end.
    source = source or ROOT / "helper-artifacts" / HELPER_ID
    for profile in PROFILES:
        target = helper_target(home, profile)
        target.parent.mkdir(parents=True, exist_ok=True)
        if target.exists():
            shutil.rmtree(target)
        shutil.copytree(source, target, dirs_exist_ok=True)
        if not plain:
            (target / "arkszept-audio").chmod(0o755)


def remove_helpers(home: Path) -> None:
    for profile in PROFILES:
        target = helper_target(home, profile)
        if target.exists():
            shutil.rmtree(target)


def process_alive(pid: int) -> bool:
    try:
        os.kill(int(pid), 0)
        return True
    except ProcessLookupError:
        return False


def wait_file(path: Path, timeout: float = 90) -> None:
    deadline = time.monotonic() + timeout
    while time.monotonic() < deadline:
        if path.is_file() and path.stat().st_size:
            return
        time.sleep(0.1)
    raise TimeoutError(f"brak pliku {path} po {timeout:.0f}s")


class NativeRun:
    def __init__(self, mudlet: Path, work: Path, profiles: tuple[str, ...] = PROFILES,
                 package_name: str = "arkadia_mudlet_arkszept.xml",
                 direct_display: bool = False, helpers_source: Path | None = None,
                 helpers_plain: bool = False):
        self.mudlet = mudlet
        self.work = work
        self.home = work / "home"
        self.control = work / "control"
        self.control.mkdir(parents=True, exist_ok=True)
        self.server = None
        self.processes: dict[str, subprocess.Popen] = {}
        self.counter = 0
        self.phase = "initial"
        self.profiles = profiles
        self.roles = tuple(profile.removeprefix("F9A-") for profile in profiles)
        self.package_name = package_name
        self.direct_display = direct_display
        self.helpers_source = helpers_source
        self.helpers_plain = helpers_plain
        self.audio_environment: dict[str, str] = {}
        self.record_fault: str | None = None
        self.mudlet_version = self._probe_version(mudlet)

    @staticmethod
    def _probe_version(mudlet: Path) -> str:
        try:
            probe = subprocess.run([str(mudlet), "--version"], text=True,
                stdout=subprocess.PIPE, stderr=subprocess.STDOUT, timeout=30)
            match = re.search(r"mudlet\s+([0-9]+(?:\.[0-9]+)+)",
                probe.stdout or "", re.IGNORECASE)
            if match:
                return match.group(1)
        except (OSError, subprocess.SubprocessError):
            pass
        return "unknown"

    def start_server(self) -> int:
        port_file = self.work / "server.port"
        self.server = subprocess.Popen(
            [sys.executable, str(NATIVE / "fake_arkadia.py"),
             "--port-file", str(port_file), "--log", str(self.work / "server.jsonl")],
            stdout=(self.work / "server.out").open("wb"),
            stderr=subprocess.STDOUT,
        )
        wait_file(port_file, 20)
        return int(port_file.read_text("ascii"))

    def prepare_profiles(self, port: int) -> None:
        template = (NATIVE / "runner.lua").read_text("utf-8")
        script = template.replace("__ROOT__", str(self.control)).replace(
            "__PACKAGE__", str(ROOT / "dist" / self.package_name))
        for profile in self.profiles:
            current = self.home / ".config" / "mudlet" / "profiles" / profile / "current"
            current.mkdir(parents=True, exist_ok=True)
            (current / "2026-10-27#00-00-00.xml").write_text(profile_xml(script), "utf-8")
            base = current.parent
            (base / "url").write_bytes(qstring("127.0.0.1"))
            (base / "port").write_bytes(qstring(str(port)))
            (base / "autolog").touch()

        # Aktualizator Mudleta nie moze podmienic przypietej binarki przed restartem.
        settings_path = self.home / ".config" / "mudlet" / "Mudlet.ini"
        settings_path.parent.mkdir(parents=True, exist_ok=True)
        settings = configparser.RawConfigParser()
        settings.optionxform = str
        if settings_path.exists():
            with settings_path.open("r", encoding="utf-8") as source:
                settings.read_file(source)
        if not settings.has_section("DBLSQD"):
            settings.add_section("DBLSQD")
        settings.set("DBLSQD", "autoDownload", "false")
        with settings_path.open("w", encoding="utf-8") as target:
            settings.write(target)

    def start_mudlet(self) -> None:
        env = os.environ.copy()
        env.update({
            "HOME": str(self.home), "XDG_CONFIG_HOME": str(self.home / ".config"),
            "XDG_DATA_HOME": str(self.home / ".local" / "share"),
            "LIBGL_ALWAYS_SOFTWARE": "1", "QT_LOGGING_RULES": "*.debug=false",
        })
        env.update(self.audio_environment)
        for profile in self.profiles:
            role = profile.removeprefix("F9A-")
            log_path = self.work / f"mudlet-{self.phase}-{role}.log"
            args = [str(self.mudlet), "--mirror", "--profile", profile]
            if not self.direct_display:
                args = ["xvfb-run", "-a", *args]
            self.processes[role] = subprocess.Popen(args, cwd=self.work, env=env,
                stdout=log_path.open("wb"), stderr=subprocess.STDOUT,
                start_new_session=True)
            wait_file(self.control / f"{role}.ready", 240)
            process = self.processes[role]
            if process.poll() is not None:
                raise RuntimeError(f"Mudlet {role} zakończył się przy starcie, RC={process.returncode}")

    def issue(self, role: str, command: str) -> str:
        self.counter += 1
        command_id = f"{self.phase}-{self.counter:03d}"
        prefix = self.control / role
        Path(str(prefix) + ".command").write_text(f"{command_id} {command}\n", "utf-8")
        return command_id

    def wait_command(self, role: str, command: str, command_id: str,
                     timeout: float = 90) -> str:
        done = Path(str(self.control / role) + ".done")
        deadline = time.monotonic() + timeout
        while time.monotonic() < deadline:
            if done.exists():
                for line in done.read_text("utf-8", errors="replace").splitlines():
                    if line.startswith(command_id + " "):
                        if " OK " in line:
                            return line
                        raise RuntimeError(f"{role}/{command}: {line}")
            process = self.processes.get(role)
            if process and process.poll() is not None:
                raise RuntimeError(f"Mudlet {role} zakończył się podczas {command}, RC={process.returncode}")
            time.sleep(0.1)
        raise TimeoutError(f"timeout {role}/{command} po {timeout:.0f}s")

    def command(self, role: str, command: str, timeout: float = 90) -> str:
        command_id = self.issue(role, command)
        return self.wait_command(role, command, command_id, timeout)

    def both(self, command: str, timeout: float = 90) -> None:
        # Komendy niezależne są wydawane obu profilom przed oczekiwaniem.
        self.counter += 1
        command_id = f"{self.phase}-{self.counter:03d}"
        for role in self.roles:
            Path(str(self.control / role) + ".command").write_text(
                f"{command_id} {command}\n", "utf-8")
        for role in self.roles:
            done = Path(str(self.control / role) + ".done")
            deadline = time.monotonic() + timeout
            while time.monotonic() < deadline:
                lines = done.read_text("utf-8", errors="replace").splitlines() if done.exists() else []
                matching = [line for line in lines if line.startswith(command_id + " ")]
                if matching:
                    if " OK " not in matching[-1]:
                        raise RuntimeError(f"{role}/{command}: {matching[-1]}")
                    break
                process = self.processes.get(role)
                if process and process.poll() is not None:
                    raise RuntimeError(f"Mudlet {role} zakończył się podczas {command}, RC={process.returncode}")
                time.sleep(0.1)
            else:
                raise TimeoutError(f"timeout {role}/{command}")

    def close(self) -> None:
        for role in self.roles:
            process = self.processes[role]
            self.command(role, "close", 30)
            terminated_after_timeout = False
            try:
                process.wait(timeout=90)
            except subprocess.TimeoutExpired:
                os.killpg(process.pid, signal.SIGTERM)
                process.wait(timeout=20)
                terminated_after_timeout = True
            own_sigterm = terminated_after_timeout and process.returncode == -signal.SIGTERM
            if process.returncode != 0 and not own_sigterm:
                raise RuntimeError(f"Mudlet {role} close RC={process.returncode}")
            del self.processes[role]

    def reset_control(self) -> None:
        for role in self.roles:
            for suffix in (".ready", ".command", ".done"):
                path = Path(str(self.control / role) + suffix)
                if path.exists():
                    path.unlink()

    def stop(self) -> None:
        for role, process in list(self.processes.items()):
            if process.poll() is None:
                os.killpg(process.pid, signal.SIGTERM)
                try:
                    process.wait(timeout=15)
                except subprocess.TimeoutExpired:
                    os.killpg(process.pid, signal.SIGKILL)
                    process.wait(timeout=10)
            del self.processes[role]
        if self.server and self.server.poll() is None:
            self.server.terminate()
            try:
                self.server.wait(timeout=10)
            except subprocess.TimeoutExpired:
                self.server.kill()
                self.server.wait(timeout=10)

    def xdotool(self, *args: object) -> str:
        try:
            result = subprocess.run(["xdotool", *(str(arg) for arg in args)], text=True,
                stdout=subprocess.PIPE, stderr=subprocess.STDOUT, timeout=30, check=True)
        except subprocess.CalledProcessError as error:
            raise RuntimeError(f"xdotool {args}: {error.stdout.strip()}") from error
        return result.stdout.strip()

    def window_id(self, pattern: str, role: str | None = None) -> str:
        # Wyszukiwanie okna jest narazone na chwilowy BadWindow ze strony
        # X (enumeracja w trakcie tworzenia/niszczenia okna Mudleta pod
        # xvfb) — porazenie search/getwindowpid nie oznacza braku okna,
        # wiec krotko czekamy i probujemy ponownie.
        expected_pid = self.processes[role].pid if role is not None else None
        last_error: Exception | None = None
        for _attempt in range(5):
            try:
                windows = self.xdotool("search", "--name", pattern).splitlines()
                if expected_pid is not None:
                    windows = [window for window in windows
                               if self.xdotool("getwindowpid", window)
                               == str(expected_pid)]
                if len(windows) == 1:
                    return windows[0]
                last_error = RuntimeError(
                    f"oczekiwano jednego okna {pattern}, znaleziono: {windows}")
            except RuntimeError as error:
                last_error = error
            time.sleep(0.5)
        assert last_error is not None
        raise last_error

    def activate_window(self, window: str) -> None:
        try:
            self.xdotool("windowactivate", "--sync", window)
        except RuntimeError:
            # Xvfb bez menedzera okien nie obsluguje _NET_ACTIVE_WINDOW.
            self.xdotool("windowfocus", "--sync", window)

    def window_geometry(self, window: str) -> dict[str, int]:
        output = self.xdotool("getwindowgeometry", "--shell", window)
        values = dict(line.split("=", 1) for line in output.splitlines() if "=" in line)
        return {key: int(values[key]) for key in ("X", "Y", "WIDTH", "HEIGHT")}

    def screenshot(self, name: str) -> Path:
        path = self.work / name
        subprocess.run(["import", "-window", "root", str(path)], text=True,
            stdout=subprocess.PIPE, stderr=subprocess.STDOUT, timeout=30, check=True)
        return path

    def click(self, window: str, x: int, y: int) -> None:
        self.xdotool("mousemove", "--window", window, x, y, "click", 1)
        time.sleep(0.25)

    def click_abs(self, x: int, y: int) -> None:
        # Klik w bezwzglednych wspolrzednych ekranu. Zrzuty robione
        # ImageMagickiem z root window pokrywaja sie 1:1 z pikselami
        # ekranu, wiec punkt zmierzony na obrazku klikamy wprost —
        # bez pośrednictwa ramki okna, ktorej offset dla minikonsoli
        # okazal sie niezgodny z pomiarem pikselowym (klik relatywny
        # trafiał ~8-10 px na lewo od zamierzonego punktu; stary zielony
        # przebieg dzialal tylko dlatego, ze trafil prawym skrajnym
        # pikselem w obszar linku). Pozycja wskaznika trafia do logu
        # joba na okolicznosc dalszej kalibracji.
        self.xdotool("mousemove", x, y)
        pointer = self.xdotool("getmouselocation", "--shell").replace("\n", " ")
        print(f"click_abs target=({x},{y}) {pointer}", flush=True)
        self.xdotool("click", "1")
        time.sleep(0.25)

    def type_form_field(self, window: str, x: int, y: int, text: str) -> None:
        self.activate_window(window)
        self.click(window, x, y)
        self.xdotool("type", "--delay", 60, text)
        self.xdotool("key", "Return")
        time.sleep(0.25)

    def type_contact_fields(self, panel: str, name: str = "Native",
                            genitive: str = "Nativea", dative: str = "Nativeowi") -> None:
        # Współrzędne wynikają z produkcyjnego paintForm: pola co 44 px,
        # pierwsze pole na y=86; dekoracja okna ma w tym środowisku 26 px.
        for y, text in ((123, name), (167, genitive), (211, dative)):
            self.type_form_field(panel, 100, y, text)

    def run_ui_smoke(self) -> None:
        if not os.environ.get("DISPLAY"):
            raise RuntimeError("tryb UI wymaga wspólnego DISPLAY, np. przez xvfb-run")
        port = self.start_server()
        self.prepare_profiles(port)
        self.start_mudlet()
        self.screenshot("01-ready.png")

        main = self.window_id(r"^F9A-Alice - Mudlet 5[.]1[.]")
        geometry = self.window_geometry(main)
        self.xdotool("mousemove", "--window", main, 170, geometry["HEIGHT"] - 17,
            "click", 1)
        self.xdotool("type", "--delay", 60, "/arkszept")
        self.xdotool("key", "Return")
        self.command("Alice", "expect_panel", 30)
        self.screenshot("02-panel.png")

        panel = self.window_id(r"^arkszeptPanel$")
        geometry = self.window_geometry(panel)

        # Kontrolny klik w pustą listę: żadna warstwa nie może się otworzyć.
        self.click(panel, 30, 110)
        time.sleep(0.5)
        self.command("Alice", "expect_no_overlay", 30)
        self.screenshot("03-negative-click.png")

        self.xdotool("mousemove", "--window", panel, 100, geometry["HEIGHT"] - 14,
            "click", 1)
        self.command("Alice", "expect_add_form", 30)
        self.screenshot("03-after-click.png")

        # Najpierw wpisany formularz anulujemy. Ponowne otwarcie musi zaczynać
        # od pustych pól, a zapis ma nastąpić dopiero drugim kliknięciem Dodaj.
        self.type_contact_fields(panel)
        self.command("Alice", "expect_form_values", 30)
        self.screenshot("04-fields-entered.png")
        self.click(panel, 150, 244)
        self.command("Alice", "expect_add_cancelled", 30)

        self.click(panel, 100, geometry["HEIGHT"] - 14)
        self.command("Alice", "expect_add_form", 30)
        self.type_contact_fields(panel)
        self.command("Alice", "expect_form_values", 30)
        self.click(panel, 55, 244)
        self.command("Alice", "expect_contact_saved", 30)
        self.screenshot("05-contact-added.png")

        # Wracamy do listy przyciskiem produktu. Bez aktywnego kontaktu prawy
        # przycisk paska otwiera pomoc, a obok niego znajdują się ustawienia.
        self.click(panel, 16, 41)
        self.command("Alice", "expect_contact_list", 30)
        self.click(panel, geometry["WIDTH"] - 52, 41)
        self.command("Alice", "expect_settings", 30)
        self.screenshot("06-settings.png")
        self.click(panel, 16, 72)
        self.command("Alice", "expect_contact_list", 30)

        self.click(panel, geometry["WIDTH"] - 24, 41)
        self.command("Alice", "expect_help", 30)
        self.screenshot("07-help.png")
        self.click(panel, 16, 72)
        self.command("Alice", "expect_contact_list", 30)
        self.screenshot("08-returned.png")
        self.command("Alice", "save")
        self.close()

        screenshots = [
            "01-ready.png", "02-panel.png", "03-negative-click.png",
            "03-after-click.png", "04-fields-entered.png", "05-contact-added.png",
            "06-settings.png", "07-help.png", "08-returned.png",
        ]
        result = {
            "ok": True, "mudlet": self.mudlet_version, "profiles": list(self.profiles),
            "package": self.package_name,
            "realInput": [
                "keyboard:/arkszept", "mouse:negative-empty-list",
                "mouse:+ Dodaj kontakt", "keyboard:form-fields", "mouse:Anuluj",
                "mouse:Zapisz kontakt", "mouse:Ustawienia", "mouse:Pomoc",
                "mouse:Wróć",
            ],
            "states": [
                "panel-open", "negative-click-no-overlay", "add-contact-form",
                "form-fields-entered", "add-cancelled", "contact-saved",
                "settings-open", "help-open", "contact-list-returned",
            ],
            "screenshots": screenshots,
            "server": "synthetic Telnet/GMCP", "physicalMicrophone": False,
            "physicalPlayback": False,
        }
        (self.work / "native-ui-smoke-result.json").write_text(
            json.dumps(result, ensure_ascii=False, indent=2) + "\n", "utf-8")
        print(json.dumps(result, ensure_ascii=False))

    def open_ui_panel(self, role: str) -> str:
        main = self.window_id(rf"^F9A-{role} - Mudlet 5[.]1[.]", role)
        self.xdotool("windowsize", main, 1000, 760)
        time.sleep(0.5)
        self.activate_window(main)
        # Pierwszy profil Mudleta moze pokazac informacje o nowych ustawieniach.
        # Jej przycisk przechwytuje zdarzenia pola, wiec zamykamy go przez X11.
        self.click(main, 190, 190)
        geometry = self.window_geometry(main)
        self.click(main, 170, geometry["HEIGHT"] - 17)
        self.xdotool("key", "ctrl+a")
        self.xdotool("type", "--delay", 60, "/arkszept")
        self.xdotool("key", "Return")
        self.command(role, "expect_panel", 30)
        # Komunikat moze pojawic sie dopiero po otwarciu panelu. Ponowne
        # klikniecie jest bezpieczne takze wtedy, gdy komunikatu juz nie ma.
        self.activate_window(main)
        self.click(main, 190, 190)
        panel = self.window_id(r"^arkszeptPanel$", role)
        self.xdotool("windowmove", panel, 10 if role == "Alice" else 480, 50)
        return panel

    def add_ui_contact(self, role: str, panel: str, name: str,
                       genitive: str, dative: str) -> None:
        self.activate_window(panel)
        geometry = self.window_geometry(panel)
        self.click(panel, 100, geometry["HEIGHT"] - 14)
        self.command(role, "expect_add_form", 30)
        self.type_contact_fields(panel, name, genitive, dative)
        self.click(panel, 55, 244)
        self.command(role, f"expect_ui_contact {name}", 30)

    def send_ui_pair_offer(self, alice: str) -> None:
        geometry = self.window_geometry(alice)
        for attempt in range(2):
            self.activate_window(alice)
            # Srodek rzeczywistego przycisku: zrzut CI zmierzyl y=53..70
            # wzgledem okna. Dawne y=72 trafialo tuz pod kontrolke.
            self.click(alice, geometry["WIDTH"] - 42, 62)
            try:
                self.command("Bob", "expect_pair_offer", 30)
                return
            except TimeoutError:
                if attempt == 1:
                    raise
                # Pierwsze zdarzenie X11 moglo nie trafic w kontrolke. Jedna
                # ponowna aktywacja i klik nie zastepuja produkcyjnej operacji.

    def send_ui_text(self, role: str, panel: str, text: str) -> None:
        self.activate_window(panel)
        geometry = self.window_geometry(panel)
        width, height = geometry["WIDTH"], geometry["HEIGHT"]
        y = height - 39
        self.click(panel, width // 2 + 44, y)
        self.xdotool("key", "ctrl+a")
        self.xdotool("type", "--delay", 35, text)
        self.command(role, f"expect_composer_text {text}", 30)
        self.click(panel, width - 38, y)
        self.command(role, f"expect_ui_text out {text}", 30)

    def wheel(self, panel: str, button: int, count: int) -> None:
        self.activate_window(panel)
        geometry = self.window_geometry(panel)
        for _ in range(count):
            self.xdotool("mousemove", "--window", panel, geometry["WIDTH"] // 2,
                180, "click", button)
            time.sleep(0.12)

    def history_state(self, role: str) -> dict:
        line = self.command(role, "log_history_scroll", 30)
        value = line.split(" OK ", 1)[1].split()
        return {"top": int(value[0]), "max": int(value[1]),
            "bottom": value[2] == "true"}

    def wheel_buttons(self, role: str, panel: str) -> tuple[int, int]:
        # Wykrycie kierunku kólka na czystym stanie: po zakotwiczeniu na
        # dole tyk "w strone szczytu" zmniejsza top, tyk "w strone dolu"
        # zostawia je na max. Zdarzenie kólka ma zalezny od srodowiska
        # zwrot delta — dlatego probnik, nie zalozenie.
        self.command(role, "history_anchor_bottom", 30)
        st0 = self.history_state(role)
        self.wheel(panel, 4, 1)
        st1 = self.history_state(role)
        if st1["top"] < st0["top"]:
            return 4, 5  # przycisk 4 = w strone szczytu
        return 5, 4      # przycisk 4 = w strone dolu

    def scroll_history_to(self, role: str, panel: str, target: str,
                          buttons: tuple[int, int] | None = None) -> None:
        if target == "bottom":
            self.command(role, "history_anchor_bottom", 30)
            return
        to_top, to_bottom = buttons or self.wheel_buttons(role, panel)
        if target == "top":
            for _ in range(120):
                if self.history_state(role)["top"] == 0:
                    return
                self.wheel(panel, to_top, 1)
            raise RuntimeError("scroll top: brak konwergencji")
        if target == "mid":
            self.command(role, "history_anchor_bottom", 30)
            # cztery tyki w strone szczytu: pozycja posrednia (3 linie na
            # tyk; getScroll w Mudlecie 5.1.x to cursorY = dolny widoczny
            # wiersz, wiec dol to top == liczba linii — cztery tyki daja
            # wyrazny odjazd od dolu, daleko ponad prog 48 px)
            for _ in range(4):
                self.wheel(panel, to_top, 1)
            st = self.history_state(role)
            if not (0 < st["top"] and not st["bottom"]):
                raise RuntimeError(f"scroll mid: brak odjazdu od dolu {st}")
            return
        raise RuntimeError(f"nieznany cel scrollu: {target}")

    def run_ui_batch_multipart(self) -> None:
        if not os.environ.get("DISPLAY"):
            raise RuntimeError("tryb UI wymaga wspólnego DISPLAY, np. przez xvfb-run")
        # F1-1: wiadomość ponad CHUNK_SIZE na żywym drucie między dwoma
        # prawdziwymi klientami — odbiorca składa ramki w DOKŁADNIE jeden
        # wpis z pełną treścią (wiersz 07 macierzy klienta Dargotha).
        port = self.start_server()
        self.prepare_profiles(port)
        self.start_mudlet()
        self.both("phase_fallback")
        install_helpers(self.home, self.helpers_source, plain=self.helpers_plain)
        self.both("phase_helper")
        self.both("phase_pair_prepare")
        self.both("phase_pair")
        self.command("Alice", "phase_multipart", 90)
        self.command("Bob", "expect_multipart", 90)
        result = {
            "ok": True, "mudlet": self.mudlet_version,
            "profiles": list(self.profiles), "package": self.package_name,
            "states": ["paired-by-logic", "multipart-sent-over-wire",
                       "multipart-received-as-single-entry"],
            "server": "synthetic Telnet/GMCP", "physicalMicrophone": False,
            "physicalPlayback": False,
        }
        (self.work / "native-ui-batch-multipart-result.json").write_text(
            json.dumps(result, ensure_ascii=False, indent=2) + "\n", "utf-8")
        self.both("save")
        self.close()
        print(json.dumps(result, ensure_ascii=False))

    def run_ui_batch_plain(self) -> None:
        if not os.environ.get("DISPLAY"):
            raise RuntimeError("tryb UI wymaga wspólnego DISPLAY, np. przez xvfb-run")
        # F1-2: wiersze 09-10 macierzy klienta Dargotha — szepty jawne,
        # lustro w popupie, tarcza stanu 4 (lock-slashed), asymetria
        # ON/OFF. Dwa prawdziwe procesy Mudlet 5.1.1, syntetyczny
        # serwer Telnet/GMCP.
        SHIELD_OFF = "lock-slashed|Szyfrowanie wyłączone — wiadomości wychodzą jawnie"
        SHIELD_UNVERIFIED = (
            "shield-exclaim|Sparowano — zweryfikuj kod bezpieczeństwa")
        port = self.start_server()
        self.prepare_profiles(port)
        self.start_mudlet()
        self.both("phase_fallback")
        install_helpers(self.home, self.helpers_source, plain=self.helpers_plain)
        self.both("phase_helper")
        self.both("phase_pair_prepare")
        self.both("phase_pair")
        # Test 09: checkbox OFF u obu — jawne szepty + lustro + tarcza 4.
        self.both("phase_encrypt_off")
        self.both("check_shield " + SHIELD_OFF)
        self.command("Alice", "phase_plain_send jawny szept bez tunelu", 60)
        self.command("Bob", "expect_mirror jawny szept bez tunelu", 60)
        # Test 10: asymetria — B szyfruje z powrotem (tarcza 4 -> 2).
        self.command("Bob", "phase_encrypt_on", 30)
        self.command("Bob", "check_shield " + SHIELD_UNVERIFIED, 30)
        self.command("Alice", "phase_plain_send jawny do szyfrujacego", 60)
        self.command("Bob", "expect_no_mirror jawny do szyfrujacego", 60)
        self.command("Bob", "phase_text szyfrowany do jawnego", 60)
        self.command("Alice", "expect_text szyfrowany do jawnego", 90)
        self.command("Alice", "phase_encrypt_on", 30)
        self.command("Alice", "check_shield " + SHIELD_UNVERIFIED, 30)
        result = {
            "ok": True, "mudlet": self.mudlet_version,
            "profiles": list(self.profiles), "package": self.package_name,
            "states": ["paired-by-logic", "shield-off-both",
                       "plain-mirrored-when-off",
                       "no-mirror-when-recipient-encrypts",
                       "encrypted-decrypted-despite-sender-off",
                       "shield-restored-unverified"],
            "server": "synthetic Telnet/GMCP", "physicalMicrophone": False,
            "physicalPlayback": False,
        }
        (self.work / "native-ui-batch-plain-result.json").write_text(
            json.dumps(result, ensure_ascii=False, indent=2) + "\n", "utf-8")
        self.both("save")
        self.close()
        print(json.dumps(result, ensure_ascii=False))

    def run_ui_batch_foreign(self) -> None:
        if not os.environ.get("DISPLAY"):
            raise RuntimeError("tryb UI wymaga wspólnego DISPLAY, np. przez xvfb-run")
        # F1-3: wiersz 11 macierzy klienta Dargotha — pelny szyfrogram
        # od nieznanego nadawcy: sklada sie, nie daje sie sparsowac ->
        # re-print (widoczny); zdeformowany marker: znika bez sladu;
        # obce echo z markerem: zostaje widoczne. Wtrysk surowych linii
        # przez komende f9a-raw syntetycznego serwera; asercje w buforze
        # glownej konsoli Mudleta. Jedna para klientow wystarcza — scena
        # nie zalezy od sparowania (nadawca obcy), profil Boba robi
        # wyłącznie miejsce dla logowania i gotowości.
        port = self.start_server()
        self.prepare_profiles(port)
        self.start_mudlet()
        self.both("phase_fallback")
        install_helpers(self.home, self.helpers_source, plain=self.helpers_plain)
        self.both("phase_helper")
        self.both("phase_pair_prepare")
        self.both("phase_pair")
        for who in ("Alice", "Bob"):
            self.command(who, "phase_foreign_frame", 60)
            self.command(who, "phase_foreign_deformed", 30)
            self.command(who, "phase_foreign_echo", 60)
        result = {
            "ok": True, "mudlet": self.mudlet_version,
            "profiles": list(self.profiles), "package": self.package_name,
            "states": ["foreign-frame-reprinted",
                       "deformed-marker-vanished",
                       "foreign-echo-visible"],
            "server": "synthetic Telnet/GMCP", "physicalMicrophone": False,
            "physicalPlayback": False,
        }
        (self.work / "native-ui-batch-foreign-result.json").write_text(
            json.dumps(result, ensure_ascii=False, indent=2) + "\n", "utf-8")
        self.both("save")
        self.close()
        print(json.dumps(result, ensure_ascii=False))

    def run_ui_conversation(self) -> None:
        if not os.environ.get("DISPLAY"):
            raise RuntimeError("tryb UI wymaga wspólnego DISPLAY, np. przez xvfb-run")
        port = self.start_server()
        self.prepare_profiles(port)
        self.start_mudlet()
        panels = {role: self.open_ui_panel(role) for role in self.roles}

        self.add_ui_contact("Alice", panels["Alice"], "Bob", "Boba", "Bobowi")
        self.add_ui_contact("Bob", panels["Bob"], "Alice", "Alicji", "Alicji")

        # Parowanie zaczyna sie od przycisku wiersza kontaktu, a odbiorca
        # akceptuje oferte przyciskiem banera. Zadna ramka nie jest wstrzykiwana.
        alice = panels["Alice"]
        bob = panels["Bob"]
        self.activate_window(alice)
        self.click(alice, 16, 41)
        self.command("Alice", "expect_contact_list", 30)
        self.send_ui_pair_offer(alice)
        bob_geometry = self.window_geometry(bob)
        self.activate_window(bob)
        self.click(bob, bob_geometry["WIDTH"] - 160, 69)
        self.command("Alice", "expect_ui_paired", 30)
        self.command("Bob", "expect_ui_paired", 30)
        self.command("Alice", "expect_contact_names Bob", 30)
        self.command("Bob", "expect_contact_names Alice", 30)
        self.screenshot("conversation-01-paired.png")

        self.send_ui_text("Alice", alice, "native-ui-001")
        self.command("Bob", "expect_ui_text in native-ui-001", 30)
        self.screenshot("conversation-02-message.png")

        # Odbiorca otwiera palete przy pierwszej wiadomosci i wybiera emoji.
        # Geometria rzedow (UI-D14, od 1.9.0): kazdy wpis to rzad pomocniczy
        # + rzad wiadomosci; wiersz 19 px. Centrum glifu ☺ wpisu
        # "native-ui-001" mierzone pikselowo na conversation-02-message.png:
        # img (669,230). Klik relatywny do okna zawodzil (ukryty offset
        # ramki okna — wskaznik realnie ladowal ~8-10 px na lewo od punktu
        # wynikajacego z mapowania), wiec klik jest bezwzgledny: zrzuty
        # root window pokrywaja sie 1:1 z pikselami ekranu. Mikroskan
        # pionowy (0,+/-8 px) domyka ewentualne rozjechanie wysokosci
        # wiersza miedzy srodowiskami. Pozycja okna w xvfb jest stabilna
        # miedzy przebiegami (zweryfikowana: identyczne wspolrzedne rzedow
        # w artefaktach przebiegow 0cb60c99, bb7ee21c i 1653f33e).
        self.activate_window(bob)
        GLYPH_X, GLYPH_Y = 669, 230
        opened_dy = None
        for dy in (0, -8, 8):
            self.click_abs(GLYPH_X, GLYPH_Y + dy)
            try:
                self.command("Bob", "expect_reaction_picker native-ui-001", 4)
                opened_dy = dy
                break
            except TimeoutError:
                continue
        if opened_dy is None:
            # Pelny oczek z diagnostyka STAN_VOS i zrzutem bufora, zeby
            # ustalic, czy link w ogole nie odpala, czy stan sie gubi.
            try:
                self.command("Bob", "expect_reaction_picker native-ui-001", 30)
            except TimeoutError:
                pass
            raise RuntimeError(
                "paleta reakcji nie otworzyla sie w zadnym punkcie skanu pionowego")
        # Rzad pickera jest o jedna linie (19 px) ponizej rzedu wiadomosci;
        # pierwsze emoji pickera ~14 znakow (134 px) na lewo od ☺ (rzad
        # zaczyna sie od 4 spacji, ☺ stoi na 19. kolumnie). Szerokosc
        # glifu emoji zalezy od czcionki, wiec mikroskan x: klik w pusty
        # obszar rzedu pickera jest neutralny (tylko ☺ w rzedzie wpisu
        # przełącza picker), wiec chybione proby niczego nie zamykaja.
        picked = False
        for dx in (0, -10, 10, -20, 20):
            self.click_abs(GLYPH_X - 134 + dx, GLYPH_Y + opened_dy + 19)
            try:
                self.command("Alice", "expect_ui_reaction out native-ui-001", 4)
                picked = True
                break
            except TimeoutError:
                continue
        if not picked:
            self.command("Alice", "expect_ui_reaction out native-ui-001", 30)
        self.screenshot("conversation-03-reaction.png")

        # Kazdy wpis historii ponizej powstaje z osobnej wysylki przez UI.
        # MP-09: domyslny rozmiar okna 1:1 z norma W29 (360x560, F2 #5)
        # daje wyzszy viewport niz stary 45%/60% — 35 wpisow nie tworzy
        # juz pozycji posredniej (scroll znika). 60 wpisow daje zapas
        # ~20+ linii poza viewportem dla kazdej realnej wysokosci wiersza.
        for number in range(2, 61):
            text = f"native-ui-{number:03d}"
            self.send_ui_text("Alice", alice, text)
            self.command("Bob", f"expect_ui_text in {text}", 30)
        self.command("Bob", "expect_history_scroll_bottom", 30)

        # Pozycja posrednia zejsciem na dol i czterema tykami w gore.
        # Kierunek kólka wykrywany pomiarowo — znak zdarzenia zalezy od
        # srodowiska, nie od produktu. Ta sama liczba linii ma pozniej
        # przetrwac zmiane kontaktu i nowa wiadomosc.
        self.scroll_history_to("Bob", bob, "mid")
        self.command("Bob", "capture_history_scroll", 30)
        self.screenshot("conversation-04-scrolled.png")

        self.activate_window(bob)
        self.click(bob, 16, 41)
        self.command("Bob", "expect_contact_list", 30)
        self.add_ui_contact("Bob", bob, "Native", "Nativea", "Nativeowi")
        self.click(bob, 16, 41)
        self.command("Bob", "expect_contact_list", 30)
        time.sleep(0.5)
        self.click(bob, 55, 65)
        self.command("Bob", "expect_ui_contact Alice", 30)
        self.command("Bob", "expect_history_scroll_preserved", 30)
        self.screenshot("conversation-05-preserved.png")

        self.send_ui_text("Alice", alice, "native-ui-after-scroll")
        self.command("Bob", "expect_ui_text in native-ui-after-scroll", 30)
        self.command("Bob", "expect_history_scroll_preserved", 30)
        self.command("Bob", "expect_new_below", 30)
        self.screenshot("conversation-06-new-below.png")

        # Nadmiarowe zdarzenia udowadniaja obie granice. Chip produktu
        # konczy powrot na dol i zeruje licznik dopiero jawnym kliknieciem.
        self.scroll_history_to("Bob", bob, "top")
        self.command("Bob", "expect_history_scroll_top", 30)
        self.scroll_history_to("Bob", bob, "bottom")
        self.command("Bob", "expect_history_scroll_bottom", 30)
        bob_geometry = self.window_geometry(bob)
        self.click(bob, bob_geometry["WIDTH"] - 80, bob_geometry["HEIGHT"] - 73)
        self.command("Bob", "expect_read_at_bottom", 30)
        self.command("Alice", "expect_contact_names Bob", 30)
        self.command("Bob", "expect_contact_names Alice,Native", 30)
        self.screenshot("conversation-07-bottom.png")
        self.both("save")
        self.close()

        screenshots = [
            "conversation-01-paired.png", "conversation-02-message.png",
            "conversation-03-reaction.png", "conversation-04-scrolled.png",
            "conversation-05-preserved.png", "conversation-06-new-below.png",
            "conversation-07-bottom.png",
        ]
        result = {
            "ok": True, "mudlet": self.mudlet_version, "profiles": list(self.profiles),
            "package": self.package_name,
            "realInput": [
                "keyboard:/arkszept", "keyboard:form-fields", "mouse:sparuj",
                "mouse:Akceptuj", "keyboard:composer", "mouse:Wyślij",
                "mouse:reaction-toggle", "mouse:reaction-pick", "wheel:up",
                "wheel:down", "mouse:nowe poniżej",
            ],
            "states": [
                "contacts-added", "paired-by-controls", "composer-keyboard",
                "sent-by-button", "reaction-by-picker", "scroll-middle",
                "scroll-per-contact", "scroll-preserved-on-message",
                "scroll-top-boundary", "scroll-bottom-boundary", "read-at-bottom",
            ],
            "productiveTextMessages": 36,
            "screenshots": screenshots,
            "server": "synthetic Telnet/GMCP", "physicalMicrophone": False,
            "physicalPlayback": False,
        }
        (self.work / "native-ui-conversation-result.json").write_text(
            json.dumps(result, ensure_ascii=False, indent=2) + "\n", "utf-8")
        print(json.dumps(result, ensure_ascii=False))

    def crop_panel_rect(self, window: str, rel_x: int, rel_y: int,
                        width: int, height: int, path: Path) -> None:
        # Ciecie z roota po bezwzglednej geometrii okna panelu: dwa
        # procesy Mudleta daja DWA okna o identycznej nazwie
        # "arkszeptPanel", wiec import -window <nazwa> oraz sztywne
        # offsety z pelnego zrzutu moga trafic na panel drugiej roli
        # (weryfikacja green12-green18). Zakotwiczenie wzgledem
        # geometry(panel roli) jest deterministyczne.
        geometry = self.window_geometry(window)
        crop_x = geometry["X"] + rel_x
        crop_y = geometry["Y"] + rel_y
        subprocess.run(["import", "-window", "root", "-crop",
            f"{width}x{height}+{crop_x}+{crop_y}", str(path)], text=True,
            stdout=subprocess.PIPE, stderr=subprocess.STDOUT, timeout=30,
            check=True)

    def bright_ratio(self, path: Path) -> float:
        # Odsetek jasnych, NEUTRALNYCH pikseli (cyfry odliczania).
        # Selekcja na surowych wartosciach sRGB z convert txt: nasycenie
        # (r-b > 25) odcina pomaranczowy guzik "Wyslij" (r-b ~139),
        # jasnosc > 115 odcina ciemne tlo. Cyfry to szarosci r-b ~6-8
        # o jasnosci 139-215 (pomiar zielony/niebieski: ~2-3% przy cd,
        # ~0% przy przyciemnionej ikonie bez cooldownu). Bez PIL/fx:
        # ImageMagick + parsowanie tekstowe, dostepne w CI.
        result = subprocess.run(["convert", str(path), "txt:-"],
            text=True, capture_output=True, timeout=30, check=True)
        total, bright = 0, 0
        for match in re.finditer(r"\((\d+),(\d+),(\d+)\)",
                result.stdout):
            r, g, b = (int(match.group(i)) for i in (1, 2, 3))
            total += 1
            if r - b <= 25 and (r + g + b) / 3 > 115:
                bright += 1
        if total == 0:
            return 0.0
        return bright / total

    def crop_cd_button(self, window: str, path: Path) -> None:
        # Geometria przycisku img wzgledem panelu (stale host.lua:
        # STATUS_H=18, COMPOSER_H=32, VOS_BAR_H=30; przycisk 26x22
        # w rzedzie kompozytora, klaster prawy; przesuniecie ~18 px
        # dekoracji okna zmierzone natywnie): rect(WIDTH-92, HEIGHT-72,
        # 28x28). Stan scenariusza: brak overlayu/imgPath/vosPreview.
        geometry = self.window_geometry(window)
        width, height = geometry["WIDTH"], geometry["HEIGHT"]
        self.crop_panel_rect(window, width - 92, height - 72, 28, 28, path)

    def composer_cd_evidence(self, window: str, baseline: Path) -> dict:
        # Dowod wizualny wskaznika odliczania na przycisku obrazu.
        # Glowna bramka: piksele w ukladzie z probka bazowa z tej samej
        # roli PRZED wysylka (stan ikony): tresc musi sie roznic od
        # linii bazowej (ikona zastapiona tekstem), zawierac jasne
        # neutralne piksele (cyfry) i tykac miedzy probkami 2 s apart.
        # Porownanie stan-vs-baseline rozstrzyga ikona-vs-cyfry, czego
        # nie daje sam przelicznik jasnosci (przyciemniona ikona daje
        # ~7% jasnych neutralnych pikseli, podobnie jak cyfry ~4%).
        # OCR 10px czcionki po upscale jest wrazliwy na wersje
        # tesseract — whitelist 0123456789: tylko jako dowod uzupelniajacy.
        path1 = self.work / "cd-btn-1.png"
        path2 = self.work / "cd-btn-2.png"
        self.crop_cd_button(window, path1)
        time.sleep(2)
        self.crop_cd_button(window, path2)
        bright1, bright2 = self.bright_ratio(path1), self.bright_ratio(path2)
        same = path1.read_bytes() == path2.read_bytes()
        changed = path1.read_bytes() != baseline.read_bytes()
        # OCR uzupelniajacy na probce 1 (nie bramka).
        strip = self.work / "cd-btn-1-ocr.png"
        subprocess.run(["convert", str(path1), "-resize", "800%",
            "-colorspace", "Gray", "-normalize", "-sharpen", "0x2",
            str(strip)], text=True, stdout=subprocess.PIPE,
            stderr=subprocess.STDOUT, timeout=30, check=True)
        try:
            ocr = subprocess.run(["tesseract", str(strip), "stdout",
                "--psm", "7", "-c",
                "tessedit_char_whitelist=0123456789:"],
                text=True, capture_output=True, timeout=30).stdout.strip()
        except (FileNotFoundError, subprocess.SubprocessError):
            # OCR to dowod uzupelniajacy — bramka stoi na pikselach.
            ocr = ""
        return {"bright1": bright1, "bright2": bright2, "unchanged": same,
                "changedFromBaseline": changed, "ocr": ocr}

    def run_ui_batch_cd(self) -> None:
        if not os.environ.get("DISPLAY"):
            raise RuntimeError("tryb UI wymaga wspólnego DISPLAY, np. przez xvfb-run")
        port = self.start_server()
        self.prepare_profiles(port)
        make_png(self.work / "fixture.png")
        self.start_mudlet()
        install_helpers(self.home, self.helpers_source, plain=self.helpers_plain)
        self.both("phase_helper")
        panels = {role: self.open_ui_panel(role) for role in self.roles}

        self.add_ui_contact("Alice", panels["Alice"], "Bob", "Boba", "Bobowi")
        self.add_ui_contact("Bob", panels["Bob"], "Alice", "Alicji", "Alicji")

        alice = panels["Alice"]
        bob = panels["Bob"]
        self.activate_window(alice)
        self.click(alice, 16, 41)
        self.command("Alice", "expect_contact_list", 30)
        self.send_ui_pair_offer(alice)
        bob_geometry = self.window_geometry(bob)
        self.activate_window(bob)
        self.click(bob, bob_geometry["WIDTH"] - 160, 69)
        self.command("Alice", "expect_ui_paired", 30)
        self.command("Bob", "expect_ui_paired", 30)

        # Realna wysylka obrazu przez produkcyjna sciezke startuje
        # cooldown IoS (120 s) u nadawcy. Partia MP-PARITY-064..077
        # dowodzi wskaznika odliczania: format m:ss, tykanie, bramka.
        # Probka bazowa przycisku img PRZED wysylka (stan ikony) —
        # kotwica porownan wizualnych dowodu cd.
        baseline = self.work / "cd-btn-baseline.png"
        self.activate_window(alice)
        self.crop_cd_button(alice, baseline)
        self.command("Alice", f"phase_image {self.work / 'fixture.png'}", 180)
        self.command("Bob", "expect_image", 180)
        self.command("Alice", "expect_ios_cooldown", 60)
        # Zrzut i OCR NATYCHMIAST po starcie odliczania: cooldown trwa
        # 120 s, a dalsze bramki (tick do 45 s) zdazylyby go wyczerpac
        # przed dowodem wizualnym. Tykanie repainty ma 0,25 s, wiec 2 s
        # wystarcza na kilka przemalowan wskaznika.
        time.sleep(2)
        self.activate_window(alice)
        self.screenshot("batchcd-01-indicator.png")
        evidence = self.composer_cd_evidence(alice, baseline)
        # Bramka pikselowa: przycisk rozni sie od stanu ikony (przed
        # wysylka), ma jasny neutralny tekst w obu probkach i tyka.
        if evidence["bright1"] < 0.01 or evidence["bright2"] < 0.01:
            raise RuntimeError(
                "brak jasnego tekstu odliczania na przycisku obrazu: "
                f"{evidence!r}")
        if not evidence["changedFromBaseline"]:
            raise RuntimeError(
                "przycisk obrazu nie zmienil sie po wysylce "
                "(identyczny ze stanem ikony): " f"{evidence!r}")
        if evidence["unchanged"]:
            raise RuntimeError(
                "wskaznik odliczania nie tyka (identyczne probki 2 s apart): "
                f"{evidence!r}")
        match = re.search(r"\d\s*:\s*\d\d", evidence["ocr"])
        cd_ocr = match.group(0).replace(" ", "") if match else ""
        self.command("Alice", "check_ios_cd_vectors", 30)
        self.command("Alice", "check_ios_cd_indicator", 60)
        self.command("Alice", "check_ios_gate", 30)
        self.command("Alice", "expect_ios_cd_tick", 45)

        result = {
            "ok": True, "mudlet": self.mudlet_version, "profiles": list(self.profiles),
            "package": self.package_name,
            "requirements": ["MP-PARITY-064", "MP-PARITY-065", "MP-PARITY-066",
                "MP-PARITY-067", "MP-PARITY-068", "MP-PARITY-069",
                "MP-PARITY-070", "MP-PARITY-071", "MP-PARITY-072",
                "MP-PARITY-073", "MP-PARITY-074", "MP-PARITY-075",
                "MP-PARITY-076", "MP-PARITY-077"],
            "realInput": [
                "keyboard:/arkszept", "mouse:sparuj", "mouse:Akceptuj",
                "image-send-by-production-path",
            ],
            "states": [
                "paired-by-controls", "image-sent", "ios-cooldown-active",
                "cd-vectors-6/6", "cd-indicator-format-m:ss", "cd-tick",
                "cd-gate-blocks-preview",
            ],
            "ocrCountdown": cd_ocr,
            "cdEvidence": evidence,
            "screenshots": ["batchcd-01-indicator.png"],
            "server": "synthetic Telnet/GMCP", "physicalMicrophone": False,
            "physicalPlayback": False,
        }
        (self.work / "native-ui-batch-cd-result.json").write_text(
            json.dumps(result, ensure_ascii=False, indent=2) + "\n", "utf-8")
        self.both("save")
        self.close()
        print(json.dumps(result, ensure_ascii=False))

    def run_ui_batch_recstart(self) -> None:
        if not os.environ.get("DISPLAY"):
            raise RuntimeError("tryb UI wymaga wspólnego DISPLAY, np. przez xvfb-run")
        port = self.start_server()
        self.prepare_profiles(port)
        self.start_mudlet()
        install_helpers(self.home, self.helpers_source, plain=self.helpers_plain)
        self.both("phase_helper")
        panels = {role: self.open_ui_panel(role) for role in self.roles}
        self.add_ui_contact("Alice", panels["Alice"], "Bob", "Boba", "Bobowi")
        self.add_ui_contact("Bob", panels["Bob"], "Alice", "Alicji", "Alicji")
        alice, bob = panels["Alice"], panels["Bob"]
        self.activate_window(alice)
        self.click(alice, 16, 41)
        self.command("Alice", "expect_contact_list", 30)
        self.send_ui_pair_offer(alice)
        bob_geometry = self.window_geometry(bob)
        self.activate_window(bob)
        self.click(bob, bob_geometry["WIDTH"] - 160, 69)
        self.command("Alice", "expect_ui_paired", 30)
        self.command("Bob", "expect_ui_paired", 30)
        # MP-PARITY-098/099: pomyslny start nagrywania zamyka
        # ttl/settings/sas/help; klik i bind jedna sciezka UI.
        # Asercje przez produkcyjne API (ui.viewState) w zywym procesie.
        self.command("Alice", "check_recording_start_views", 60)
        result = {
            "ok": True, "mudlet": self.mudlet_version,
            "profiles": list(self.profiles), "package": self.package_name,
            "requirements": ["MP-PARITY-098", "MP-PARITY-099"],
            "realInput": ["mouse:sparuj", "mouse:Akceptuj"],
            "states": [
                "paired-by-controls", "recording-start-closes-ttl",
                "recording-start-closes-settings",
                "recording-start-closes-sas", "recording-start-closes-help",
                "click-and-bind-same-ui-path",
            ],
            "server": "synthetic Telnet/GMCP", "physicalMicrophone": False,
            "physicalPlayback": False,
        }
        (self.work / "native-ui-batch-recstart-result.json").write_text(
            json.dumps(result, ensure_ascii=False, indent=2) + "\n", "utf-8")
        self.both("save")
        self.close()
        print(json.dumps(result, ensure_ascii=False))

    def main_window(self, role: str) -> str:
        """Największe okno procesu Mudleta roli (okno główne)."""
        expected_pid = str(self.processes[role].pid)
        candidates = []
        for window in self.xdotool("search", "--pid", expected_pid).splitlines():
            geometry = self.window_geometry(window)
            candidates.append((geometry["WIDTH"] * geometry["HEIGHT"], window))
        if not candidates:
            raise RuntimeError(f"brak okien procesu {role}")
        candidates.sort()
        return candidates[-1][1]

    def run_ui_batch_emoji(self) -> None:
        if not os.environ.get("DISPLAY"):
            raise RuntimeError("tryb UI wymaga wspólnego DISPLAY, np. przez xvfb-run")
        port = self.start_server()
        self.prepare_profiles(port)
        self.start_mudlet()
        install_helpers(self.home, self.helpers_source, plain=self.helpers_plain)
        self.both("phase_helper")
        panels = {role: self.open_ui_panel(role) for role in self.roles}
        self.add_ui_contact("Alice", panels["Alice"], "Bob", "Boba", "Bobowi")
        self.add_ui_contact("Bob", panels["Bob"], "Alice", "Alicji", "Alicji")
        alice, bob = panels["Alice"], panels["Bob"]
        self.activate_window(alice)
        self.click(alice, 16, 41)
        self.command("Alice", "expect_contact_list", 30)
        self.send_ui_pair_offer(alice)
        bob_geometry = self.window_geometry(bob)
        self.activate_window(bob)
        self.click(bob, bob_geometry["WIDTH"] - 160, 69)
        self.command("Alice", "expect_ui_paired", 30)
        self.command("Bob", "expect_ui_paired", 30)
        # MP-PARITY-109..115: panel emoji w zywym procesie — guard
        # brudnej formy, closeOnOpen wszystkich warstw, wstawienie
        # przez produkcyjna sciezke, brak otwarcia bez kontaktu.
        self.command("Alice", "check_emoji_picker", 60)
        # MP-PARITY-114: resize okna glownego — picker zostaje otwarty
        # i zywy (repaint na sysWindowResizeEvent).
        main = self.main_window("Alice")
        self.xdotool("windowsize", main, "1100", "800")
        self.command("Alice", "expect_emoji_after_resize", 45)
        result = {
            "ok": True, "mudlet": self.mudlet_version,
            "profiles": list(self.profiles), "package": self.package_name,
            "requirements": ["MP-PARITY-109", "MP-PARITY-110",
                "MP-PARITY-111", "MP-PARITY-112", "MP-PARITY-113",
                "MP-PARITY-114", "MP-PARITY-115"],
            "realInput": ["mouse:sparuj", "mouse:Akceptuj",
                "window-resize:1100x800"],
            "states": [
                "paired-by-controls", "dirty-form-guard",
                "close-on-open-all-layers", "clean-inline-closed",
                "emoji-inserted-to-composer", "no-anchor-no-open",
                "picker-survives-resize",
            ],
            "server": "synthetic Telnet/GMCP", "physicalMicrophone": False,
            "physicalPlayback": False,
        }
        (self.work / "native-ui-batch-emoji-result.json").write_text(
            json.dumps(result, ensure_ascii=False, indent=2) + "\n", "utf-8")
        self.both("save")
        self.close()
        print(json.dumps(result, ensure_ascii=False))

    def run_ui_batch_outside(self) -> None:
        if not os.environ.get("DISPLAY"):
            raise RuntimeError("tryb UI wymaga wspólnego DISPLAY, np. przez xvfb-run")
        port = self.start_server()
        self.prepare_profiles(port)
        self.start_mudlet()
        install_helpers(self.home, self.helpers_source, plain=self.helpers_plain)
        self.both("phase_helper")
        panels = {role: self.open_ui_panel(role) for role in self.roles}
        self.add_ui_contact("Alice", panels["Alice"], "Bob", "Boba", "Bobowi")
        self.add_ui_contact("Bob", panels["Bob"], "Alice", "Alicji", "Alicji")
        alice, bob = panels["Alice"], panels["Bob"]
        self.activate_window(alice)
        self.click(alice, 16, 41)
        self.command("Alice", "expect_contact_list", 30)
        self.send_ui_pair_offer(alice)
        bob_geometry = self.window_geometry(bob)
        self.activate_window(bob)
        self.click(bob, bob_geometry["WIDTH"] - 160, 69)
        self.command("Alice", "expect_ui_paired", 30)
        self.command("Bob", "expect_ui_paired", 30)
        # MP-PARITY-121..123: klik w tlo (model onOutsideClick) w zywym
        # procesie — domkniecie warstw tranzytnych bez akcji, guard
        # zachowuje szkic formy, confirmDelete zachowuje kontakt,
        # pelne widoki nietknięte.
        self.command("Alice", "check_outside_click", 60)
        result = {
            "ok": True, "mudlet": self.mudlet_version,
            "profiles": list(self.profiles), "package": self.package_name,
            "requirements": ["MP-PARITY-121", "MP-PARITY-122",
                "MP-PARITY-123"],
            "realInput": ["mouse:sparuj", "mouse:Akceptuj"],
            "states": [
                "paired-by-controls", "transient-closed-no-action",
                "zoom-closed-via-model", "dirty-guard-preserve-draft",
                "confirm-delete-preserve-contact", "full-views-not-transient",
            ],
            "server": "synthetic Telnet/GMCP", "physicalMicrophone": False,
            "physicalPlayback": False,
        }
        (self.work / "native-ui-batch-outside-result.json").write_text(
            json.dumps(result, ensure_ascii=False, indent=2) + "\n", "utf-8")
        self.both("save")
        self.close()
        print(json.dumps(result, ensure_ascii=False))

    def run_ui_batch_zoom(self) -> None:
        if not os.environ.get("DISPLAY"):
            raise RuntimeError("tryb UI wymaga wspólnego DISPLAY, np. przez xvfb-run")
        port = self.start_server()
        self.prepare_profiles(port)
        self.start_mudlet()
        install_helpers(self.home, self.helpers_source, plain=self.helpers_plain)
        self.both("phase_helper")
        panels = {role: self.open_ui_panel(role) for role in self.roles}
        self.add_ui_contact("Alice", panels["Alice"], "Bob", "Boba", "Bobowi")
        self.add_ui_contact("Bob", panels["Bob"], "Alice", "Alicji", "Alicji")
        alice, bob = panels["Alice"], panels["Bob"]
        self.activate_window(alice)
        self.click(alice, 16, 41)
        self.command("Alice", "expect_contact_list", 30)
        self.send_ui_pair_offer(alice)
        bob_geometry = self.window_geometry(bob)
        self.activate_window(bob)
        self.click(bob, bob_geometry["WIDTH"] - 160, 69)
        self.command("Alice", "expect_ui_paired", 30)
        self.command("Bob", "expect_ui_paired", 30)
        # MP-PARITY-125..130: dostepnosc zoomu w zywym procesie —
        # deskryptor 1:1 z norma, osobne okno labeli z prawdziwym PNG,
        # blokada modalna, Escape jako wierzcholek stosu, linia komend
        # nietknieta cyklem otwarcia i zamkniecia.
        self.command("Alice", "check_zoom_accessibility", 60)
        result = {
            "ok": True, "mudlet": self.mudlet_version,
            "profiles": list(self.profiles), "package": self.package_name,
            "requirements": ["MP-PARITY-125", "MP-PARITY-126",
                "MP-PARITY-127", "MP-PARITY-128", "MP-PARITY-129",
                "MP-PARITY-130"],
            "realInput": ["mouse:sparuj", "mouse:Akceptuj"],
            "states": [
                "paired-by-controls", "descriptor-1to1-with-norm",
                "zoom-window-with-real-png", "modal-block-live",
                "escape-closes-zoom", "command-line-preserved",
            ],
            "server": "synthetic Telnet/GMCP", "physicalMicrophone": False,
            "physicalPlayback": False,
        }
        (self.work / "native-ui-batch-zoom-result.json").write_text(
            json.dumps(result, ensure_ascii=False, indent=2) + "\n", "utf-8")
        self.both("save")
        self.close()
        print(json.dumps(result, ensure_ascii=False))

    def run_ui_batch_guard(self) -> None:
        if not os.environ.get("DISPLAY"):
            raise RuntimeError("tryb UI wymaga wspólnego DISPLAY, np. przez xvfb-run")
        port = self.start_server()
        self.prepare_profiles(port)
        self.start_mudlet()
        install_helpers(self.home, self.helpers_source, plain=self.helpers_plain)
        self.both("phase_helper")
        panels = {role: self.open_ui_panel(role) for role in self.roles}
        self.add_ui_contact("Alice", panels["Alice"], "Bob", "Boba", "Bobowi")
        self.add_ui_contact("Bob", panels["Bob"], "Alice", "Alicji", "Alicji")
        alice, bob = panels["Alice"], panels["Bob"]
        self.activate_window(alice)
        self.click(alice, 16, 41)
        self.command("Alice", "expect_contact_list", 30)
        self.send_ui_pair_offer(alice)
        bob_geometry = self.window_geometry(bob)
        self.activate_window(bob)
        self.click(bob, bob_geometry["WIDTH"] - 160, 69)
        self.command("Alice", "expect_ui_paired", 30)
        self.command("Bob", "expect_ui_paired", 30)
        # MP-PARITY-131..132: dostepnosc guarda w zywym procesie —
        # deskryptor 1:1 z norma, blokada modalna, Escape jako Wroc,
        # szkic zachowany, linia komend nietknieta cyklem guarda.
        self.command("Alice", "check_guard_accessibility", 60)
        result = {
            "ok": True, "mudlet": self.mudlet_version,
            "profiles": list(self.profiles), "package": self.package_name,
            "requirements": ["MP-PARITY-131", "MP-PARITY-132"],
            "realInput": ["mouse:sparuj", "mouse:Akceptuj"],
            "states": [
                "paired-by-controls", "descriptor-1to1-with-norm",
                "guard-blocks-navigation", "escape-closes-guard",
                "draft-preserved", "command-line-preserved",
            ],
            "server": "synthetic Telnet/GMCP", "physicalMicrophone": False,
            "physicalPlayback": False,
        }
        (self.work / "native-ui-batch-guard-result.json").write_text(
            json.dumps(result, ensure_ascii=False, indent=2) + "\n", "utf-8")
        self.both("save")
        self.close()
        print(json.dumps(result, ensure_ascii=False))

    def run_ui_batch_visual(self) -> None:
        if not os.environ.get("DISPLAY"):
            raise RuntimeError("tryb UI wymaga wspólnego DISPLAY, np. przez xvfb-run")
        port = self.start_server()
        self.prepare_profiles(port)
        self.start_mudlet()
        install_helpers(self.home, self.helpers_source, plain=self.helpers_plain)
        self.both("phase_helper")
        panels = {role: self.open_ui_panel(role) for role in self.roles}
        self.add_ui_contact("Alice", panels["Alice"], "Bob", "Boba", "Bobowi")
        self.add_ui_contact("Bob", panels["Bob"], "Alice", "Alicji", "Alicji")
        alice, bob = panels["Alice"], panels["Bob"]
        self.activate_window(alice)
        self.click(alice, 16, 41)
        self.command("Alice", "expect_contact_list", 30)
        self.send_ui_pair_offer(alice)
        bob_geometry = self.window_geometry(bob)
        self.activate_window(bob)
        self.click(bob, bob_geometry["WIDTH"] - 160, 69)
        self.command("Alice", "expect_ui_paired", 30)
        self.command("Bob", "expect_ui_paired", 30)
        # MP-PARITY-133..135: kontrakt wizualny w zywym procesie —
        # paleta awatarow 1:1 z norma, cel letter, token hoveru
        # rozwiazany przez kanoniczny slownik tokenow.
        self.command("Alice", "check_visual_contract", 60)
        result = {
            "ok": True, "mudlet": self.mudlet_version,
            "profiles": list(self.profiles), "package": self.package_name,
            "requirements": ["MP-PARITY-133", "MP-PARITY-134",
                "MP-PARITY-135"],
            "realInput": ["mouse:sparuj", "mouse:Akceptuj"],
            "states": [
                "paired-by-controls", "descriptor-1to1-with-norm",
                "avatar-colors-canonical", "letter-target-live",
                "hover-token-resolved",
            ],
            "server": "synthetic Telnet/GMCP", "physicalMicrophone": False,
            "physicalPlayback": False,
        }
        (self.work / "native-ui-batch-visual-result.json").write_text(
            json.dumps(result, ensure_ascii=False, indent=2) + "\n", "utf-8")
        self.both("save")
        self.close()
        print(json.dumps(result, ensure_ascii=False))

    def run_ui_batch_canonical(self) -> None:
        if not os.environ.get("DISPLAY"):
            raise RuntimeError("tryb UI wymaga wspólnego DISPLAY, np. przez xvfb-run")
        port = self.start_server()
        self.prepare_profiles(port)
        self.start_mudlet()
        install_helpers(self.home, self.helpers_source, plain=self.helpers_plain)
        self.both("phase_helper")
        panels = {role: self.open_ui_panel(role) for role in self.roles}
        self.add_ui_contact("Alice", panels["Alice"], "Bob", "Boba", "Bobowi")
        self.add_ui_contact("Bob", panels["Bob"], "Alice", "Alicji", "Alicji")
        alice, bob = panels["Alice"], panels["Bob"]
        self.activate_window(alice)
        self.click(alice, 16, 41)
        self.command("Alice", "expect_contact_list", 30)
        self.send_ui_pair_offer(alice)
        bob_geometry = self.window_geometry(bob)
        self.activate_window(bob)
        self.click(bob, bob_geometry["WIDTH"] - 160, 69)
        self.command("Alice", "expect_ui_paired", 30)
        self.command("Bob", "expect_ui_paired", 30)
        # MP-PARITY-140..142: rejestr stringow kanonicznych w zywym
        # procesie — etykiety zoomu/guarda, token wygladu emoji.
        self.command("Alice", "check_canonical_strings", 60)
        result = {
            "ok": True, "mudlet": self.mudlet_version,
            "profiles": list(self.profiles), "package": self.package_name,
            "requirements": ["MP-PARITY-140", "MP-PARITY-141",
                "MP-PARITY-142"],
            "realInput": ["mouse:sparuj", "mouse:Akceptuj"],
            "states": [
                "paired-by-controls", "canonical-strings-1to1",
                "zoom-label-from-registry", "guard-label-from-registry",
                "emoji-appearance-token",
            ],
            "server": "synthetic Telnet/GMCP", "physicalMicrophone": False,
            "physicalPlayback": False,
        }
        (self.work / "native-ui-batch-canonical-result.json").write_text(
            json.dumps(result, ensure_ascii=False, indent=2) + "\n", "utf-8")
        self.both("save")
        self.close()
        print(json.dumps(result, ensure_ascii=False))

    def run_ui_batch_close(self) -> None:
        if not os.environ.get("DISPLAY"):
            raise RuntimeError("tryb UI wymaga wspólnego DISPLAY, np. przez xvfb-run")
        port = self.start_server()
        self.prepare_profiles(port)
        self.start_mudlet()
        install_helpers(self.home, self.helpers_source, plain=self.helpers_plain)
        self.both("phase_helper")
        panels = {role: self.open_ui_panel(role) for role in self.roles}
        self.add_ui_contact("Alice", panels["Alice"], "Bob", "Boba", "Bobowi")
        self.add_ui_contact("Bob", panels["Bob"], "Alice", "Alicji", "Alicji")
        alice, bob = panels["Alice"], panels["Bob"]
        self.activate_window(alice)
        self.click(alice, 16, 41)
        self.command("Alice", "expect_contact_list", 30)
        self.send_ui_pair_offer(alice)
        bob_geometry = self.window_geometry(bob)
        self.activate_window(bob)
        self.click(bob, bob_geometry["WIDTH"] - 160, 69)
        self.command("Alice", "expect_ui_paired", 30)
        self.command("Bob", "expect_ui_paired", 30)
        # MP-HOST-008: natywne zamknięcie okna na żywym procesie —
        # pending start przerywany cicho, aktywne nagrywanie domykane
        # do podglądu (prawdziwa ścieżka host.close -> windowCloseOrder
        # -> hideWindow, kontroler VoS instrumentowany przez model).
        self.command("Alice", "check_native_close", 60)
        result = {
            "ok": True, "mudlet": self.mudlet_version,
            "profiles": list(self.profiles), "package": self.package_name,
            "requirements": ["MP-HOST-008"],
            "realInput": ["mouse:sparuj", "mouse:Akceptuj"],
            "states": [
                "paired-by-controls", "window-closed-pending-start-aborted",
                "window-reopened", "window-closed-active-finished-to-preview",
            ],
            "server": "synthetic Telnet/GMCP", "physicalMicrophone": False,
            "physicalPlayback": False,
        }
        (self.work / "native-ui-batch-close-result.json").write_text(
            json.dumps(result, ensure_ascii=False, indent=2) + "\n", "utf-8")
        self.both("save")
        self.close()
        print(json.dumps(result, ensure_ascii=False))


    def record_states(self, role: str) -> list[dict]:
        directory = (self.home / ".config" / "mudlet" / "profiles"
                     / f"F9A-{role}" / "arkszept" / "vos")
        paths = sorted(directory.glob("record-*.state.json"),
                       key=lambda path: path.stat().st_mtime_ns)
        return [json.loads(path.read_text("utf-8")) for path in paths]

    def latest_record_state(self, role: str) -> dict:
        states = self.record_states(role)
        if not states:
            raise RuntimeError(f"brak stanu rekordera dla {role}")
        return states[-1]

    def ui_finish_reasons(self, role: str) -> list[str]:
        log = (self.control / f"native-{role}.log").read_text("utf-8", errors="replace")
        prefix = "OBS_VOS_FINISH "
        return [line[len(prefix):] for line in log.splitlines() if line.startswith(prefix)]

    def configure_ui_ptt(self, panel: str) -> None:
        geometry = self.window_geometry(panel)
        self.activate_window(panel)
        self.click(panel, geometry["WIDTH"] - 52, 41)
        self.command("Alice", "expect_settings", 30)
        # Pomiar rzeczywistego okna: bindset y=211..235, PTT y=244..268,
        # powrot y=82..103. Cele sa srodkami kontrolek, nie wartosciami Lua.
        self.click(panel, 56, 222)
        self.command("Alice", "expect_voice_bind_capture", 30)
        self.xdotool("key", "F5")
        self.command("Alice", "expect_voice_bind F5", 30)
        self.click(panel, geometry["WIDTH"] // 2, 256)
        self.command("Alice", "expect_voice_ptt on", 30)
        self.screenshot("ptt-01-settings.png")
        self.click(panel, 16, 92)
        self.command("Alice", "expect_ui_paired", 30)

    def wait_record_processes_exit(self, states: list[dict]) -> None:
        pids = {int(state["pid"]) for state in states}
        deadline = time.monotonic() + 5
        while time.monotonic() < deadline:
            remaining = sorted(pid for pid in pids if process_alive(pid))
            if not remaining:
                return
            time.sleep(0.03)
        raise RuntimeError(f"procesy rekordera nadal zyja: {remaining}")

    def hold_ui_ptt_until_recording(self) -> tuple[str, int]:
        command_id = self.issue("Alice", "expect_vos_recording F5")
        done = self.control / "Alice.done"
        deadline = time.monotonic() + 10
        presses = 0
        while time.monotonic() < deadline:
            self.xdotool("keydown", "F5")
            presses += 1
            time.sleep(0.15)
            lines = done.read_text("utf-8", errors="replace").splitlines() if done.exists() else []
            matching = [line for line in lines if line.startswith(command_id + " ")]
            if matching:
                if " OK " not in matching[-1]:
                    raise RuntimeError(f"Alice/expect_vos_recording: {matching[-1]}")
                return command_id, presses
            process = self.processes.get("Alice")
            if process and process.poll() is not None:
                raise RuntimeError(f"Mudlet Alice zakonczyl sie podczas PTT, RC={process.returncode}")
        raise TimeoutError("timeout Alice/expect_vos_recording podczas powtorzen F5")

    def run_ui_ptt(self) -> None:
        if not os.environ.get("DISPLAY"):
            raise RuntimeError("tryb UI wymaga wspólnego DISPLAY, np. przez xvfb-run")
        self.audio_environment = {"ARKSZEPT_TEST_CAPTURE": "tone"}
        if self.record_fault:
            self.audio_environment["ARKSZEPT_TEST_RECORD_FAULT"] = self.record_fault
        port = self.start_server()
        self.prepare_profiles(port)
        install_helpers(self.home, self.helpers_source, plain=self.helpers_plain)
        self.start_mudlet()
        self.both("phase_helper")
        panels = {role: self.open_ui_panel(role) for role in self.roles}
        self.add_ui_contact("Alice", panels["Alice"], "Bob", "Boba", "Bobowi")
        self.add_ui_contact("Bob", panels["Bob"], "Alice", "Alicji", "Alicji")
        alice, bob = panels["Alice"], panels["Bob"]
        self.activate_window(alice)
        self.click(alice, 16, 41)
        self.command("Alice", "expect_contact_list", 30)
        self.send_ui_pair_offer(alice)
        bob_geometry = self.window_geometry(bob)
        self.activate_window(bob)
        self.click(bob, bob_geometry["WIDTH"] - 160, 69)
        self.command("Alice", "expect_ui_paired", 30)
        self.command("Bob", "expect_ui_paired", 30)
        self.configure_ui_ptt(alice)

        if self.record_fault:
            self.activate_window(alice)
            self.xdotool("key", "F5")
            self.command("Alice", "expect_vos_record_fault brak uprawnien", 30)
            failed = self.latest_record_state("Alice")
            if failed.get("status") != "failed" or failed.get("errorCode") != "PERMISSION":
                raise RuntimeError(f"nieprawidlowa degradacja mikrofonu: {failed}")
            self.wait_record_processes_exit([failed])
            self.screenshot("ptt-record-fault.png")
            self.both("save")
            self.close()
            result = {
                "ok": True, "mudlet": self.mudlet_version, "profiles": list(self.profiles),
                "realInput": ["mouse:Ustaw bind", "keyboard:F5-capture",
                              "mouse:PTT", "key:F5"],
                "states": ["paired-by-controls", "ptt-configured",
                           "record-permission-denied", "idle-without-send"],
                "recordStatus": failed["status"], "recordError": failed["errorCode"],
                "recordProcessesExited": True,
                "screenshots": ["ptt-01-settings.png", "ptt-record-fault.png"],
                "server": "synthetic Telnet/GMCP", "syntheticCapture": True,
                "syntheticRecordFault": self.record_fault,
                "physicalMicrophone": False, "physicalPlayback": False,
            }
            (self.work / "native-ui-record-fault-result.json").write_text(
                json.dumps(result, ensure_ascii=False, indent=2) + "\n", "utf-8")
            print(json.dumps(result, ensure_ascii=False))
            return

        self.activate_window(alice)
        # Powtorzenia keydown podtrzymuja produkcyjny watchdog Mudleta i sa
        # konczone natychmiast po zaobserwowaniu nagrania. Nie ma bezposredniej
        # zmiany stanu produktu ani wstrzykiwania ramki.
        _, keydown_presses = self.hold_ui_ptt_until_recording()
        self.screenshot("ptt-02-keydown.png")
        self.xdotool("keyup", "F5")
        self.command("Alice", "expect_vos_preview", 90)
        finish_reasons = self.ui_finish_reasons("Alice")
        if finish_reasons != ["keyup"]:
            raise RuntimeError(f"nieprawidlowy powod zakonczenia PTT: {finish_reasons}")
        states = self.record_states("Alice")
        if len(states) != 1:
            raise RuntimeError(f"PTT uruchomil {len(states)} sesji zamiast jednej: {states}")
        released = states[0]
        if released.get("status") != "stopped" or released.get("reason") != "ptt-release":
            raise RuntimeError(f"nieprawidlowy koniec PTT: {released}")
        self.screenshot("ptt-03-release.png")
        geometry = self.window_geometry(alice)
        self.click(alice, 211, geometry["HEIGHT"] - 16)
        self.command("Alice", "expect_vos_idle", 30)

        self.activate_window(alice)
        _, focus_keydown_presses = self.hold_ui_ptt_until_recording()
        self.screenshot("ptt-04-focus-recording.png")
        bob_main = self.window_id(r"^F9A-Bob - Mudlet 5[.]1[.]", "Bob")
        self.activate_window(bob_main)
        self.command("Alice", "expect_vos_preview", 90)
        finish_reasons = self.ui_finish_reasons("Alice")
        if finish_reasons != ["keyup", "blur"]:
            raise RuntimeError(f"nieprawidlowy powod zakonczenia po utracie fokusu: {finish_reasons}")
        self.xdotool("keyup", "F5")
        states = self.record_states("Alice")
        if len(states) != 2:
            raise RuntimeError(f"oczekiwano dwoch sesji PTT i fokusu: {states}")
        focused = states[-1]
        if focused.get("status") != "stopped" or focused.get("reason") != "focus-lost":
            raise RuntimeError(f"nieprawidlowy koniec po utracie fokusu: {focused}")
        self.wait_record_processes_exit(states)
        self.screenshot("ptt-05-focus-preview.png")
        self.activate_window(alice)
        geometry = self.window_geometry(alice)
        self.click(alice, 211, geometry["HEIGHT"] - 16)
        self.command("Alice", "expect_vos_idle", 30)
        self.both("save")
        self.close()

        result = {
            "ok": True, "mudlet": self.mudlet_version, "profiles": list(self.profiles),
            "package": self.package_name,
            "realInput": ["mouse:Ustaw bind", "keyboard:F5-capture",
                          "mouse:PTT", "keydown:F5", "keyup:F5", "mouse:Anuluj VoS",
                          "keydown:F5", "window-focus:Alice->Bob", "keyup:F5",
                          "mouse:Anuluj VoS"],
            "states": ["paired-by-controls", "ptt-configured", "keydown-recording",
                       "keyup-preview", "preview-cancelled", "focus-recording",
                       "focus-lost-preview", "focus-preview-cancelled"],
            "recordReason": released["reason"], "keydownPresses": keydown_presses,
            "uiFinishReasons": finish_reasons,
            "focusRecordReason": focused["reason"],
            "focusKeydownPresses": focus_keydown_presses,
            "recordSessions": len(states), "recordProcessesExited": True,
            "screenshots": ["ptt-01-settings.png", "ptt-02-keydown.png", "ptt-03-release.png",
                            "ptt-04-focus-recording.png", "ptt-05-focus-preview.png"],
            "server": "synthetic Telnet/GMCP", "syntheticCapture": True,
            "physicalMicrophone": False, "physicalPlayback": False,
        }
        (self.work / "native-ui-ptt-result.json").write_text(
            json.dumps(result, ensure_ascii=False, indent=2) + "\n", "utf-8")
        print(json.dumps(result, ensure_ascii=False))

    def run(self) -> None:
        port = self.start_server()
        self.prepare_profiles(port)
        make_png(self.work / "fixture.png")
        make_wav(self.work / "fixture.wav")
        self.start_mudlet()

        self.both("phase_fallback")
        install_helpers(self.home, self.helpers_source, plain=self.helpers_plain)
        self.both("phase_helper")
        self.both("phase_pair_prepare")
        self.both("phase_pair")
        self.command("Alice", "phase_text native-basic")
        self.command("Bob", "expect_text native-basic")
        self.command("Alice", f"phase_image {self.work / 'fixture.png'}", 180)
        self.command("Bob", "expect_image", 180)
        self.command("Alice", f"phase_voice {self.work / 'fixture.wav'}", 180)
        self.command("Bob", "expect_voice", 180)
        self.command("Bob", "phase_reaction")
        self.command("Alice", "expect_reaction")
        self.command("Bob", "expect_queue", 90)
        self.command("Alice", "phase_ttl", 60)
        self.command("Bob", "expect_ttl", 60)
        self.both("restart_prepare")
        self.both("save")
        self.close()

        self.phase = "restart"
        self.reset_control()
        (self.control / "expect-restart").write_text("1", "ascii")
        self.start_mudlet()
        self.both("phase_restart")
        self.command("Alice", "post_restart_text native-after-restart")
        self.command("Bob", "expect_text native-after-restart")
        wipe_waiter = self.issue("Bob", "expect_wipe")
        self.command("Alice", "phase_wipe")
        self.wait_command("Bob", "expect_wipe", wipe_waiter, 90)
        self.both("stop_helper")
        remove_helpers(self.home)
        self.both("phase_fallback")
        install_helpers(self.home, self.helpers_source, plain=self.helpers_plain)
        self.both("phase_helper")
        self.both("save")
        self.close()

        result = {
            "ok": True, "mudlet": self.mudlet_version, "profiles": list(PROFILES),
            "phases": ["pair", "text", "image", "voice", "reaction", "ttl",
                       "restart", "post-restart-text", "queue", "wipe",
                       "fallback", "recovery"],
            "server": "synthetic Telnet/GMCP", "physicalMicrophone": False,
            "physicalPlayback": False,
        }
        (self.work / "native-result.json").write_text(
            json.dumps(result, ensure_ascii=False, indent=2) + "\n", "utf-8")
        print(json.dumps(result, ensure_ascii=False))


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--mudlet", type=Path, required=True)
    parser.add_argument("--work-dir", type=Path)
    parser.add_argument("--ui-smoke", action="store_true")
    parser.add_argument("--ui-conversation", action="store_true")
    parser.add_argument("--ui-ptt", action="store_true")
    parser.add_argument("--ui-batch-cd", action="store_true")
    parser.add_argument("--ui-batch-recstart", action="store_true")
    parser.add_argument("--ui-batch-emoji", action="store_true")
    parser.add_argument("--ui-batch-outside", action="store_true")
    parser.add_argument("--ui-batch-zoom", action="store_true")
    parser.add_argument("--ui-batch-guard", action="store_true")
    parser.add_argument("--ui-batch-visual", action="store_true")
    parser.add_argument("--ui-batch-canonical", action="store_true")
    parser.add_argument("--ui-batch-close", action="store_true")
    parser.add_argument("--ui-batch-multipart", action="store_true")
    parser.add_argument("--ui-batch-plain", action="store_true")
    parser.add_argument("--ui-batch-foreign", action="store_true")
    parser.add_argument("--helpers-dir", type=Path)
    parser.add_argument("--helpers-plain", action="store_true",
        help="instaluj helper bez bitu wykonywalnego (symulacja realnej "
             "instalacji paczki; weryfikacja naprawy chmod w probe)")
    parser.add_argument("--record-fault", choices=("permission",))
    args = parser.parse_args()
    if args.record_fault and not args.ui_ptt:
        parser.error("--record-fault wymaga --ui-ptt")
    if sum((args.ui_smoke, args.ui_conversation, args.ui_ptt,
            args.ui_batch_cd, args.ui_batch_recstart,
            args.ui_batch_emoji, args.ui_batch_outside,
            args.ui_batch_zoom, args.ui_batch_guard,
            args.ui_batch_visual, args.ui_batch_canonical,
            args.ui_batch_close, args.ui_batch_multipart,
            args.ui_batch_plain, args.ui_batch_foreign)) > 1:
        parser.error("wybierz tylko jeden tryb UI")
    work = args.work_dir or Path(tempfile.mkdtemp(prefix="arkszept-f9a-native-"))
    work.mkdir(parents=True, exist_ok=True)
    native_ui = (args.ui_smoke or args.ui_conversation or args.ui_ptt
        or args.ui_batch_cd or args.ui_batch_recstart
        or args.ui_batch_emoji or args.ui_batch_outside
        or args.ui_batch_zoom or args.ui_batch_guard
        or args.ui_batch_visual or args.ui_batch_canonical
        or args.ui_batch_close or args.ui_batch_multipart
        or args.ui_batch_plain or args.ui_batch_foreign)
    runner = NativeRun(args.mudlet.resolve(), work.resolve(),
        profiles=("F9A-Alice",) if args.ui_smoke else PROFILES,
        package_name="arkadia_mudlet_arkszept.mpackage" if native_ui
            else "arkadia_mudlet_arkszept.xml",
        direct_display=native_ui, helpers_source=args.helpers_dir,
        helpers_plain=args.helpers_plain)
    runner.record_fault = args.record_fault
    try:
        version = subprocess.run(["xvfb-run", "-a", str(args.mudlet), "--version"], text=True,
            stdout=subprocess.PIPE, stderr=subprocess.STDOUT, timeout=30, check=True).stdout
        if "Mudlet" not in version or "5.1" not in version:
            raise RuntimeError(f"wymagany Mudlet 5.1.x, otrzymano: {version.strip()}")
        if args.ui_smoke:
            runner.run_ui_smoke()
        elif args.ui_conversation:
            runner.run_ui_conversation()
        elif args.ui_ptt:
            runner.run_ui_ptt()
        elif args.ui_batch_cd:
            runner.run_ui_batch_cd()
        elif args.ui_batch_recstart:
            runner.run_ui_batch_recstart()
        elif args.ui_batch_emoji:
            runner.run_ui_batch_emoji()
        elif args.ui_batch_outside:
            runner.run_ui_batch_outside()
        elif args.ui_batch_zoom:
            runner.run_ui_batch_zoom()
        elif args.ui_batch_guard:
            runner.run_ui_batch_guard()
        elif args.ui_batch_visual:
            runner.run_ui_batch_visual()
        elif args.ui_batch_canonical:
            runner.run_ui_batch_canonical()
        elif args.ui_batch_close:
            runner.run_ui_batch_close()
        elif args.ui_batch_multipart:
            runner.run_ui_batch_multipart()
        elif args.ui_batch_plain:
            runner.run_ui_batch_plain()
        elif args.ui_batch_foreign:
            runner.run_ui_batch_foreign()
        else:
            runner.run()
        return 0
    except Exception as error:
        print(f"NATIVE_E2E_FAIL: {error}", file=sys.stderr)
        if os.environ.get("DISPLAY"):
            failure = work / "native-failure.png"
            subprocess.run(["import", "-window", "root", str(failure)],
                stdout=subprocess.PIPE, stderr=subprocess.STDOUT, timeout=30)
        for path in sorted(work.glob("*.log")) + sorted((work / "control").glob("*.log")):
            print(f"--- {path} ---", file=sys.stderr)
            try:
                print("\n".join(path.read_text("utf-8", errors="replace").splitlines()[-80:]), file=sys.stderr)
            except OSError:
                pass
        return 1
    finally:
        runner.stop()


if __name__ == "__main__":
    raise SystemExit(main())
