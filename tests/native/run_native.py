#!/usr/bin/env python3
"""Jedna bramka F9A: dwa niezależne procesy prawdziwego Mudleta 5.1.x.

Buduje izolowane HOME, uruchamia syntetyczny Telnet/GMCP, instaluje
produkcyjną paczkę XML i wykonuje media, restart oraz degradację helpera.
"""
from __future__ import annotations

import argparse
import json
import os
from pathlib import Path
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


def install_helpers(home: Path) -> None:
    source = ROOT / "helper-artifacts" / HELPER_ID
    for profile in PROFILES:
        target = helper_target(home, profile)
        target.parent.mkdir(parents=True, exist_ok=True)
        if target.exists():
            shutil.rmtree(target)
        shutil.copytree(source, target, dirs_exist_ok=True)
        (target / "arkszept-audio").chmod(0o755)


def remove_helpers(home: Path) -> None:
    for profile in PROFILES:
        target = helper_target(home, profile)
        if target.exists():
            shutil.rmtree(target)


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
                 direct_display: bool = False):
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

    def start_mudlet(self) -> None:
        env = os.environ.copy()
        env.update({
            "HOME": str(self.home), "XDG_CONFIG_HOME": str(self.home / ".config"),
            "XDG_DATA_HOME": str(self.home / ".local" / "share"),
            "LIBGL_ALWAYS_SOFTWARE": "1", "QT_LOGGING_RULES": "*.debug=false",
        })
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
            try:
                process.wait(timeout=90)
            except subprocess.TimeoutExpired:
                os.killpg(process.pid, signal.SIGTERM)
                process.wait(timeout=20)
            if process.returncode != 0:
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
        result = subprocess.run(["xdotool", *(str(arg) for arg in args)], text=True,
            stdout=subprocess.PIPE, stderr=subprocess.STDOUT, timeout=30, check=True)
        return result.stdout.strip()

    def window_id(self, pattern: str) -> str:
        windows = self.xdotool("search", "--name", pattern).splitlines()
        if len(windows) != 1:
            raise RuntimeError(f"oczekiwano jednego okna {pattern}, znaleziono: {windows}")
        return windows[0]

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

    def type_form_field(self, window: str, x: int, y: int, text: str) -> None:
        self.click(window, x, y)
        self.xdotool("type", "--delay", 60, text)
        self.xdotool("key", "Return")
        time.sleep(0.25)

    def type_contact_fields(self, panel: str) -> None:
        # Współrzędne wynikają z produkcyjnego paintForm: pola co 44 px,
        # pierwsze pole na y=86; dekoracja okna ma w tym środowisku 26 px.
        for y, text in ((123, "Native"), (167, "Nativea"), (211, "Nativeowi")):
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
            "ok": True, "mudlet": "5.1.1", "profiles": list(self.profiles),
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

    def run(self) -> None:
        port = self.start_server()
        self.prepare_profiles(port)
        make_png(self.work / "fixture.png")
        make_wav(self.work / "fixture.wav")
        self.start_mudlet()

        self.both("phase_fallback")
        install_helpers(self.home)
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
        install_helpers(self.home)
        self.both("phase_helper")
        self.both("save")
        self.close()

        result = {
            "ok": True, "mudlet": "5.1.1", "profiles": list(PROFILES),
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
    args = parser.parse_args()
    work = args.work_dir or Path(tempfile.mkdtemp(prefix="arkszept-f9a-native-"))
    work.mkdir(parents=True, exist_ok=True)
    runner = NativeRun(args.mudlet.resolve(), work.resolve(),
        profiles=("F9A-Alice",) if args.ui_smoke else PROFILES,
        package_name="arkadia_mudlet_arkszept.mpackage" if args.ui_smoke
            else "arkadia_mudlet_arkszept.xml",
        direct_display=args.ui_smoke)
    try:
        version = subprocess.run(["xvfb-run", "-a", str(args.mudlet), "--version"], text=True,
            stdout=subprocess.PIPE, stderr=subprocess.STDOUT, timeout=30, check=True).stdout
        if "Mudlet" not in version or "5.1" not in version:
            raise RuntimeError(f"wymagany Mudlet 5.1.x, otrzymano: {version.strip()}")
        if args.ui_smoke:
            runner.run_ui_smoke()
        else:
            runner.run()
        return 0
    except Exception as error:
        print(f"NATIVE_E2E_FAIL: {error}", file=sys.stderr)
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
