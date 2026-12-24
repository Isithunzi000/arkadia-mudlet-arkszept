#!/usr/bin/env python3
"""Natywne E2E okna webview: dwa procesy prawdziwego Mudleta 5.1.1, paczka .mpackage,
natywne okna WebKitGTK, jeden serwer Telnet/GMCP i prawdziwy mostek HTTP/WS.

Uruchamianie wymaga zewnetrznego X serwera (xvfb-run) i opcji --mudlet. Okna
webview dzialaja na wspolnym DISPLAY, dzieki czemu xdotool sprawdza mapowanie,
zamykanie X (WM_DELETE_WINDOW -> ukrycie) oraz fizyczne klawisze PTT.
"""
from __future__ import annotations

import argparse
import configparser
import ctypes
import ctypes.util
import json
import os
from pathlib import Path
import re
import shutil
import signal
import struct
import subprocess
import sys
import time
import time as _time
import urllib.error
import urllib.request
import xml.sax.saxutils

ROOT = Path(__file__).resolve().parents[2]
NATIVE = ROOT / "tests" / "native"
PROFILES = ("F9A-Alice", "F9A-Bob")
IS_WINDOWS = sys.platform == "win32"
IS_MACOS = sys.platform == "darwin"
IS_LINUX = sys.platform.startswith("linux")


def default_helper_id() -> str:
    if IS_WINDOWS:
        return "windows-x86_64"
    if IS_MACOS:
        import platform as _platform
        mach = _platform.machine().lower()
        return "macos-arm64" if mach in ("arm64", "aarch64") else "macos-x86_64"
    return "linux-x86_64"


HELPER_ID = default_helper_id()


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


def helper_target(home: Path, profile: str) -> Path:
    return (home / "mudlet-data" / "profiles" / profile
            / "helper" / HELPER_ID)


def install_helpers(home: Path, source: Path | None = None, *,
                    plain: bool = False) -> None:
    source = source or ROOT / "helper-artifacts" / HELPER_ID
    for profile in PROFILES:
        target = helper_target(home, profile)
        target.parent.mkdir(parents=True, exist_ok=True)
        if target.exists():
            shutil.rmtree(target)
        shutil.copytree(source, target, dirs_exist_ok=True)
        if not plain and not IS_WINDOWS:
            (target / ("arkszept-audio.exe" if IS_WINDOWS else "arkszept-audio")).chmod(0o755)


def write_command_file(path: Path, content: str) -> None:
    """Atomowy zapis pliku polecenia z ponowieniami przy blokadzie pliku."""
    tmp = Path(str(path) + ".tmp")
    tmp.write_text(content, encoding="utf-8")
    for _ in range(40):
        try:
            os.replace(str(tmp), str(path))
            return
        except PermissionError:
            _time.sleep(0.05)
    os.replace(str(tmp), str(path))


def remove_helpers(home: Path) -> None:
    for profile in PROFILES:
        target = helper_target(home, profile)
        if target.exists():
            shutil.rmtree(target)


def pid_running(pid: int) -> bool:
    """True tylko gdy proces istnieje i nie jest zombie/zakonczony."""
    pid = int(pid)
    if IS_WINDOWS:
        import ctypes.wintypes as wt
        k32 = ctypes.windll.kernel32
        k32.OpenProcess.argtypes = [wt.DWORD, wt.BOOL, wt.DWORD]
        k32.OpenProcess.restype = wt.HANDLE
        k32.GetExitCodeProcess.argtypes = [wt.HANDLE, ctypes.POINTER(wt.DWORD)]
        k32.GetExitCodeProcess.restype = wt.BOOL
        k32.CloseHandle.argtypes = [wt.HANDLE]
        handle = k32.OpenProcess(0x1000, False, pid)  # PROCESS_QUERY_LIMITED_INFORMATION
        if not handle:
            return False
        try:
            code = wt.DWORD(0)
            if not k32.GetExitCodeProcess(handle, ctypes.byref(code)):
                return False
            return code.value == 259  # STILL_ACTIVE
        finally:
            k32.CloseHandle(handle)
    if IS_MACOS:
        proc = subprocess.run(["ps", "-o", "stat=", "-p", str(pid)],
                              text=True, stdout=subprocess.PIPE,
                              stderr=subprocess.DEVNULL, timeout=5)
        stat = proc.stdout.strip()
        return bool(stat) and not stat.startswith("Z")
    try:
        stat_text = Path(f"/proc/{pid}/stat").read_text("ascii")
    except OSError:
        return False
    end = stat_text.rfind(")")
    return end != -1 and stat_text[end + 2:end + 3] != "Z"


def process_alive(pid: int) -> bool:
    return pid_running(pid)


def win_child_pids(ppid: int) -> list[int]:
    import ctypes.wintypes as wt
    k32 = ctypes.windll.kernel32

    class PROCESSENTRY32W(ctypes.Structure):
        _fields_ = [("dwSize", wt.DWORD), ("cntUsage", wt.DWORD),
                    ("th32ProcessID", wt.DWORD), ("th32DefaultHeapID", ctypes.POINTER(ctypes.c_ulong)),
                    ("th32ModuleID", wt.DWORD), ("cntThreads", wt.DWORD),
                    ("th32ParentProcessID", wt.DWORD), ("pcPriClassBase", ctypes.c_long),
                    ("dwFlags", wt.DWORD), ("szExeFile", wt.WCHAR * 260)]

    k32.CreateToolhelp32Snapshot.argtypes = [wt.DWORD, wt.DWORD]
    k32.CreateToolhelp32Snapshot.restype = wt.HANDLE
    k32.Process32FirstW.argtypes = [wt.HANDLE, ctypes.POINTER(PROCESSENTRY32W)]
    k32.Process32NextW.argtypes = [wt.HANDLE, ctypes.POINTER(PROCESSENTRY32W)]
    k32.CloseHandle.argtypes = [wt.HANDLE]
    snap = k32.CreateToolhelp32Snapshot(2, 0)  # TH32CS_SNAPPROCESS
    if not snap or snap == wt.HANDLE(-1).value:
        return []
    out = []
    try:
        entry = PROCESSENTRY32W()
        entry.dwSize = ctypes.sizeof(PROCESSENTRY32W)
        ok = k32.Process32FirstW(snap, ctypes.byref(entry))
        while ok:
            if int(entry.th32ParentProcessID) == int(ppid):
                out.append(int(entry.th32ProcessID))
            ok = k32.Process32NextW(snap, ctypes.byref(entry))
    finally:
        k32.CloseHandle(snap)
    return out


def wait_file(path: Path, timeout: float = 90) -> None:
    deadline = time.monotonic() + timeout
    while time.monotonic() < deadline:
        if path.is_file() and path.stat().st_size:
            return
        time.sleep(0.1)
    raise TimeoutError(f"brak pliku {path} po {timeout:.0f}s")


def child_pids(pid: int) -> list[int]:
    if IS_WINDOWS:
        return win_child_pids(pid)
    if IS_MACOS:
        proc = subprocess.run(["pgrep", "-P", str(int(pid))], text=True,
                              stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, timeout=5)
        return [int(line) for line in proc.stdout.splitlines() if line.strip().isdigit()]
    try:
        text = Path(f"/proc/{int(pid)}/task/{int(pid)}/children").read_text("ascii")
    except OSError:
        return []
    return [int(part) for part in text.split() if part.isdigit()]



def send_wm_delete_message(wid: int) -> None:
    """Wysyla WM_DELETE_WINDOW jako ClientMessage (protokol ICCCM jak X/Alt+F4).

    Bez menedzera okien (gole Xvfb) `xdotool windowclose` niszczy okno X po stronie
    serwera, zamiast dac szanse aplikacji na obsluge delete-event i ukrycie okna.
    """
    x11 = ctypes.CDLL(ctypes.util.find_library("X11"))
    x11.XOpenDisplay.argtypes = [ctypes.c_char_p]
    x11.XOpenDisplay.restype = ctypes.c_void_p
    x11.XCloseDisplay.argtypes = [ctypes.c_void_p]
    x11.XInternAtom.argtypes = [ctypes.c_void_p, ctypes.c_char_p, ctypes.c_int]
    x11.XInternAtom.restype = ctypes.c_ulong
    x11.XSendEvent.argtypes = [ctypes.c_void_p, ctypes.c_ulong, ctypes.c_int,
                               ctypes.c_long, ctypes.c_void_p]
    x11.XSendEvent.restype = ctypes.c_int
    x11.XFlush.argtypes = [ctypes.c_void_p]

    class XClientMessageData(ctypes.Union):
        _fields_ = [("b", ctypes.c_char * 20), ("s", ctypes.c_short * 10),
                    ("l", ctypes.c_long * 5)]

    class XClientMessageEvent(ctypes.Structure):
        _fields_ = [("type", ctypes.c_int), ("serial", ctypes.c_ulong),
                    ("send_event", ctypes.c_int), ("display", ctypes.c_void_p),
                    ("window", ctypes.c_ulong), ("message_type", ctypes.c_ulong),
                    ("format", ctypes.c_int), ("data", XClientMessageData)]

    class XEvent(ctypes.Union):
        _fields_ = [("type", ctypes.c_int), ("xclient", XClientMessageEvent),
                    ("pad", ctypes.c_long * 24)]

    display = x11.XOpenDisplay(None)
    if not display:
        raise RuntimeError("brak DISPLAY dla WM_DELETE_WINDOW")
    try:
        wm_protocols = x11.XInternAtom(display, b"WM_PROTOCOLS", 0)
        wm_delete = x11.XInternAtom(display, b"WM_DELETE_WINDOW", 0)
        ev = XEvent()
        ev.xclient.type = 33  # ClientMessage
        ev.xclient.display = display
        ev.xclient.window = int(wid)
        ev.xclient.message_type = wm_protocols
        ev.xclient.format = 32
        ev.xclient.data.l[0] = wm_delete
        ev.xclient.data.l[1] = 0  # CurrentTime
        if x11.XSendEvent(display, int(wid), 0, 0, ctypes.byref(ev)) == 0:
            raise RuntimeError("XSendEvent WM_DELETE_WINDOW odrzucone")
        x11.XFlush(display)
    finally:
        x11.XCloseDisplay(display)

def win_top_windows(pid: int, visible_only: bool) -> list[int]:
    import ctypes.wintypes as wt
    user32 = ctypes.windll.user32
    user32.GetWindowThreadProcessId.argtypes = [wt.HWND, ctypes.POINTER(wt.DWORD)]
    user32.IsWindowVisible.argtypes = [wt.HWND]
    user32.GetParent.argtypes = [wt.HWND]
    user32.GetParent.restype = wt.HWND
    found = []
    enum_proc_type = ctypes.WINFUNCTYPE(ctypes.c_bool, wt.HWND, wt.LPARAM)

    def callback(hwnd, lparam):
        wpid = wt.DWORD(0)
        user32.GetWindowThreadProcessId(hwnd, ctypes.byref(wpid))
        if int(wpid.value) == int(pid):
            if not visible_only or user32.IsWindowVisible(hwnd):
                if not user32.GetParent(hwnd):
                    found.append(int(hwnd))
        return True

    cb = enum_proc_type(callback)
    user32.EnumWindows.argtypes = [enum_proc_type, wt.LPARAM]
    user32.EnumWindows(cb, 0)
    return found


def win_post_close(hwnd: int) -> None:
    import ctypes.wintypes as wt
    user32 = ctypes.windll.user32
    user32.PostMessageW.argtypes = [wt.HWND, wt.UINT, wt.WPARAM, wt.LPARAM]
    user32.PostMessageW.restype = wt.BOOL
    if not user32.PostMessageW(int(hwnd), 0x0010, 0, 0):  # WM_CLOSE
        raise RuntimeError(f"PostMessageW WM_CLOSE nie powiodl sie dla {hwnd}")


def win_key_f5(down: bool) -> None:
    user32 = ctypes.windll.user32
    # F5 VK=0x74, scan code 0x3F, KEYEVENTF_KEYUP=0x0002
    user32.keybd_event(0x74, 0x3F, 0 if down else 0x0002, 0)


def _mac_quartz():
    cg = ctypes.CDLL("/System/Library/Frameworks/CoreGraphics.framework/CoreGraphics")
    cf = ctypes.CDLL("/System/Library/Frameworks/CoreFoundation.framework/CoreFoundation")
    return cg, cf


_CF_STRING_UTF8 = 0x08000100
_CF_NUMBER_DOUBLE = 13


def _cfstr(cf, text: bytes) -> int:
    cf.CFStringCreateWithCString.argtypes = [ctypes.c_void_p, ctypes.c_char_p, ctypes.c_uint32]
    cf.CFStringCreateWithCString.restype = ctypes.c_void_p
    return cf.CFStringCreateWithCString(None, text, _CF_STRING_UTF8)


def _mac_windows_info(onscreen_only: bool = False) -> list[dict]:
    cg, cf = _mac_quartz()
    cf.CFArrayGetCount.argtypes = [ctypes.c_void_p]
    cf.CFArrayGetCount.restype = ctypes.c_long
    cf.CFArrayGetValueAtIndex.argtypes = [ctypes.c_void_p, ctypes.c_long]
    cf.CFArrayGetValueAtIndex.restype = ctypes.c_void_p
    cf.CFDictionaryGetValue.argtypes = [ctypes.c_void_p, ctypes.c_void_p]
    cf.CFDictionaryGetValue.restype = ctypes.c_void_p
    cf.CFNumberGetValue.argtypes = [ctypes.c_void_p, ctypes.c_int, ctypes.c_void_p]
    cf.CFNumberGetValue.restype = ctypes.c_bool
    cf.CFBooleanGetValue.argtypes = [ctypes.c_void_p]
    cf.CFBooleanGetValue.restype = ctypes.c_bool
    cf.CFRelease.argtypes = [ctypes.c_void_p]

    keys = {}
    for name in (b"kCGWindowOwnerPID", b"kCGWindowLayer", b"kCGWindowNumber",
                 b"kCGWindowBounds", b"kCGWindowIsOnscreen", b"kCGWindowAlpha"):
        keys[name] = _cfstr(cf, name)
    bkeys = {}
    for name in (b"X", b"Y", b"Width", b"Height"):
        bkeys[name] = _cfstr(cf, name)

    def num(d, key, default=None):
        val = cf.CFDictionaryGetValue(d, key)
        if not val:
            return default
        out = ctypes.c_double(0)
        if not cf.CFNumberGetValue(val, _CF_NUMBER_DOUBLE, ctypes.byref(out)):
            return default
        return out.value

    cg.CGWindowListCopyWindowInfo.argtypes = [ctypes.c_uint32, ctypes.c_uint32]
    cg.CGWindowListCopyWindowInfo.restype = ctypes.c_void_p
    arr = cg.CGWindowListCopyWindowInfo(1 if onscreen_only else 0, 0)  # OnScreenOnly=1 lub All=0
    items = []
    try:
        count = cf.CFArrayGetCount(arr)
        for i in range(count):
            d = cf.CFArrayGetValueAtIndex(arr, i)
            onscreen = cf.CFDictionaryGetValue(d, keys[b"kCGWindowIsOnscreen"])
            is_on = bool(cf.CFBooleanGetValue(onscreen)) if onscreen else False
            bdict = cf.CFDictionaryGetValue(d, keys[b"kCGWindowBounds"])
            bounds = {k.decode(): num(bdict, bk, 0.0) for k, bk in bkeys.items()} if bdict else {}
            items.append({
                "pid": int(num(d, keys[b"kCGWindowOwnerPID"], 0) or 0),
                "layer": int(num(d, keys[b"kCGWindowLayer"], 1) or 0),
                "id": int(num(d, keys[b"kCGWindowNumber"], 0) or 0),
                "onscreen": is_on,
                "bounds": bounds,
            })
    finally:
        cf.CFRelease(arr)
        for k in list(keys.values()) + list(bkeys.values()):
            cf.CFRelease(k)
    return items


class CGPoint(ctypes.Structure):
    _fields_ = [("x", ctypes.c_double), ("y", ctypes.c_double)]


def mac_click_point(x: float, y: float) -> None:
    cg, cf = _mac_quartz()
    cg.CGEventCreateMouseEvent.argtypes = [ctypes.c_void_p, ctypes.c_uint32, CGPoint, ctypes.c_uint32]
    cg.CGEventCreateMouseEvent.restype = ctypes.c_void_p
    cg.CGEventPost.argtypes = [ctypes.c_uint32, ctypes.c_void_p]
    cf.CFRelease.argtypes = [ctypes.c_void_p]
    pt = CGPoint(float(x), float(y))
    move = cg.CGEventCreateMouseEvent(None, 5, pt, 0)  # kCGEventMouseMoved
    down = cg.CGEventCreateMouseEvent(None, 1, pt, 0)  # kCGEventLeftMouseDown
    up = cg.CGEventCreateMouseEvent(None, 2, pt, 0)    # kCGEventLeftMouseUp
    try:
        cg.CGEventPost(0, move)  # kCGHIDEventTap
        time.sleep(0.05)
        cg.CGEventPost(0, down)
        time.sleep(0.06)
        cg.CGEventPost(0, up)
    finally:
        for ev in (move, down, up):
            if ev:
                cf.CFRelease(ev)


_MAC_F5_SOURCE = None


def mac_key_f5(down: bool) -> None:
    global _MAC_F5_SOURCE
    cg, cf = _mac_quartz()
    cg.CGEventSourceCreate.argtypes = [ctypes.c_int]
    cg.CGEventSourceCreate.restype = ctypes.c_void_p
    cg.CGEventCreateKeyboardEvent.argtypes = [ctypes.c_void_p, ctypes.c_uint16, ctypes.c_bool]
    cg.CGEventCreateKeyboardEvent.restype = ctypes.c_void_p
    cg.CGEventPost.argtypes = [ctypes.c_uint32, ctypes.c_void_p]
    cf.CFRelease.argtypes = [ctypes.c_void_p]
    if not _MAC_F5_SOURCE:
        _MAC_F5_SOURCE = cg.CGEventSourceCreate(1)  # kCGEventSourceStateHIDSystemState
    ev = cg.CGEventCreateKeyboardEvent(_MAC_F5_SOURCE, 96, bool(down))  # macOS kVK_F5 = 96
    try:
        if not ev:
            raise RuntimeError("CGEventCreateKeyboardEvent zwrocil NULL")
        cg.CGEventPost(0, ev)
    finally:
        if ev:
            cf.CFRelease(ev)


def mac_close_button_point(win_id: int):
    for item in _mac_windows_info():
        if item["id"] == int(win_id):
            b = item["bounds"]
            if b.get("Width", 0) > 40 and b.get("Height", 0) > 20:
                return b["X"], b["Y"], b["Width"], b["Height"]
    return None


def terminate_process_tree(process: subprocess.Popen) -> None:
    if IS_WINDOWS:
        subprocess.run(["taskkill", "/PID", str(process.pid), "/T", "/F"],
                       stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, timeout=15)
        return
    try:
        os.killpg(process.pid, signal.SIGTERM)
    except ProcessLookupError:
        pass


class JsEvalError(RuntimeError):
    pass


class NativeRun:
    def __init__(self, mudlet: Path, work: Path, profiles: tuple[str, ...] = PROFILES,
                 package_name: str = "arkadia_mudlet_arkszept.mpackage",
                 direct_display: bool = True, helpers_source: Path | None = None,
                 helpers_plain: bool = False):
        self.mudlet = mudlet
        self.work = work
        self.home = work / "home"
        self.control = work / "control"
        self.control.mkdir(parents=True, exist_ok=True)
        self.server = None
        self.processes: dict[str, subprocess.Popen] = {}
        self.counter = 0
        self.eval_seq = 0
        self.phase = "initial"
        self.profiles = profiles
        self.roles = tuple(profile.removeprefix("F9A-") for profile in profiles)
        self.package_name = package_name
        self.direct_display = direct_display
        self.helpers_source = helpers_source
        self.helpers_plain = helpers_plain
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
        script = template.replace("__ROOT__", str(self.control).replace("\\", "/")).replace(
            "__PACKAGE__", str(ROOT / "dist" / self.package_name).replace("\\", "/"))
        legacy_cfg = self.home / ".config" / "mudlet"
        legacy_cfg.mkdir(parents=True, exist_ok=True)
        if IS_MACOS:
            # Na macOS QDir::homePath moze pochodzic z getpwuid; portable.txt w
            # legacyConfigDir gwarantuje izolowany katalog danych (MudletApp::resolveConfigRoot).
            config_root = self.home / "mudlet-data"
            config_root.mkdir(parents=True, exist_ok=True)
            (legacy_cfg / "portable.txt").write_text(
                str(config_root).replace("\\", "/") + "\n", encoding="utf-8")
        else:
            # Linux (XDG_CONFIG_HOME=<home>/.config) i Windows uzywaja domyslnie <home>/.config/mudlet.
            config_root = legacy_cfg
            (legacy_cfg / "portable.txt").unlink(missing_ok=True)
        for profile in self.profiles:
            current = config_root / "profiles" / profile / "current"
            current.mkdir(parents=True, exist_ok=True)
            (current / "2026-10-27#00-00-00.xml").write_text(profile_xml(script), "utf-8")
            base = current.parent
            (base / "url").write_bytes(qstring("127.0.0.1"))
            (base / "port").write_bytes(qstring(str(port)))
            (base / "autolog").touch()

        settings = configparser.RawConfigParser()
        settings.optionxform = str
        legacy_ini = legacy_cfg / "Mudlet.ini"
        if legacy_ini.exists():
            with legacy_ini.open("r", encoding="utf-8") as source:
                settings.read_file(source)
        if not settings.has_section("DBLSQD"):
            settings.add_section("DBLSQD")
        settings.set("DBLSQD", "autoDownload", "false")
        for ini_path in (legacy_ini, config_root / "Mudlet.ini"):
            with ini_path.open("w", encoding="utf-8", newline="\n") as target:
                settings.write(target)

    def start_mudlet(self) -> None:
        env = os.environ.copy()
        env.update({
            "HOME": str(self.home), "USERPROFILE": str(self.home),
            "XDG_CONFIG_HOME": str(self.home / ".config"),
            "XDG_DATA_HOME": str(self.home / ".local" / "share"),
            "LIBGL_ALWAYS_SOFTWARE": "1", "QT_LOGGING_RULES": "*.debug=false",
            "ARKSZEPT_WINDOW_EVAL": "1",
        })
        for profile in self.profiles:
            role = profile.removeprefix("F9A-")
            log_path = self.work / f"mudlet-{self.phase}-{role}.log"
            args = [str(self.mudlet), "--mirror", "--profile", profile]
            if IS_WINDOWS or IS_MACOS:
                args = [str(self.mudlet), "--profile", profile]
            if not self.direct_display:
                args = ["xvfb-run", "-a", *args]
            log_fh = log_path.open("wb")
            try:
                proc = subprocess.Popen(args, cwd=self.work, env=env,
                    stdout=log_fh, stderr=subprocess.STDOUT,
                    start_new_session=True)
            finally:
                log_fh.close()
            self.processes[role] = proc
            wait_file(self.control / f"{role}.ready", 240)
            process = self.processes[role]
            if process.poll() is not None:
                raise RuntimeError(f"Mudlet {role} zakonczyl sie przy starcie, RC={process.returncode}")

    def issue(self, role: str, command: str) -> str:
        self.counter += 1
        command_id = f"{self.phase}-{self.counter:03d}"
        prefix = self.control / role
        write_command_file(Path(str(prefix) + ".command"), f"{command_id} {command}\n")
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
                raise RuntimeError(f"Mudlet {role} zakonczyl sie podczas {command}, RC={process.returncode}")
            time.sleep(0.1)
        raise TimeoutError(f"timeout {role}/{command} po {timeout:.0f}s")

    def command(self, role: str, command: str, timeout: float = 90) -> str:
        command_id = self.issue(role, command)
        return self.wait_command(role, command, command_id, timeout)

    def both(self, command: str, timeout: float = 90) -> None:
        self.counter += 1
        command_id = f"{self.phase}-{self.counter:03d}"
        for role in self.roles:
            write_command_file(Path(str(self.control / role) + ".command"),
                               f"{command_id} {command}\n")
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
                    raise RuntimeError(f"Mudlet {role} zakonczyl sie podczas {command}, RC={process.returncode}")
                time.sleep(0.1)
            else:
                raise TimeoutError(f"timeout {role}/{command}")

    def close(self) -> None:
        for role in self.roles:
            if role not in self.processes:
                continue
            process = self.processes[role]
            try:
                self.command(role, "close", 30)
            except RuntimeError:
                if process.poll() is None:
                    raise
                if process.returncode not in (0, -signal.SIGTERM):
                    raise
            terminated_after_timeout = False
            try:
                process.wait(timeout=90)
            except subprocess.TimeoutExpired:
                terminate_process_tree(process)
                process.wait(timeout=20)
                terminated_after_timeout = True
            own_sigterm = terminated_after_timeout and (
                IS_WINDOWS or process.returncode == -signal.SIGTERM)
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
                terminate_process_tree(process)
                try:
                    process.wait(timeout=15)
                except subprocess.TimeoutExpired:
                    process.kill()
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

    # --- procesy helpera i okna natywnego ---
    def find_helper_pid(self, token: str, proc_root: Path | None = None) -> int | None:
        if proc_root is None and IS_WINDOWS:
            ps = (
                "Get-CimInstance Win32_Process -Filter \"Name='arkszept-audio.exe'\" | "
                "Select-Object ProcessId,CommandLine | ConvertTo-Json -Compress"
            )
            out = subprocess.run(["powershell", "-NoProfile", "-Command", ps], text=True,
                                 stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, timeout=20)
            txt = (out.stdout or "").strip()
            rows = []
            if txt:
                try:
                    parsed = json.loads(txt)
                    rows = parsed if isinstance(parsed, list) else [parsed]
                except ValueError:
                    rows = []
            rx = re.compile(r"(?:^|\s)--token\s+" + re.escape(token) + r"(?:\s|$)")
            for row in rows:
                cmd = str(row.get("CommandLine") or "")
                if "gui" in cmd and "serve" in cmd and rx.search(cmd):
                    return int(row["ProcessId"])
            return None
        if proc_root is None and IS_MACOS:
            out = subprocess.run(["ps", "-axww", "-o", "pid=,args="], text=True,
                                 stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, timeout=10)
            rx = re.compile(r"(?:^|\s)--token\s+" + re.escape(token) + r"(?:\s|$)")
            for line in (out.stdout or "").splitlines():
                line = line.strip()
                if not line:
                    continue
                head, _, args = line.partition(" ")
                if head.isdigit() and "gui" in args and "serve" in args and rx.search(args):
                    pid = int(head)
                    if pid_running(pid):
                        return pid
            return None
        scan_root = Path(proc_root) if proc_root is not None else Path("/proc")
        for entry in scan_root.iterdir():
            if not entry.name.isdigit():
                continue
            try:
                parts = [p.decode("utf-8", "replace") for p in (entry / "cmdline").read_bytes().split(b"\0") if p]
            except OSError:
                continue
            if len(parts) < 3 or parts[1:3] != ["gui", "serve"]:
                continue
            for i, part in enumerate(parts[:-1]):
                if part == "--token" and parts[i + 1] == token:
                    return int(entry.name)
        return None

    def window_process(self, role: str, timeout: float = 30) -> tuple[int, int]:
        token = self.bridge_info(role)["token"]
        deadline = time.monotonic() + timeout
        while time.monotonic() < deadline:
            hpid = self.find_helper_pid(token)
            if hpid:
                kids = [k for k in child_pids(hpid) if pid_running(k)]
                if IS_WINDOWS:
                    for k in kids:
                        if win_top_windows(k, False):
                            return hpid, k
                    time.sleep(0.2)
                    continue
                if kids:
                    return hpid, kids[0]
            time.sleep(0.2)
        raise TimeoutError(f"brak procesu okna webview dla roli {role}")

    def visible_xids(self, pid: int) -> list[int]:
        if IS_WINDOWS:
            return win_top_windows(pid, visible_only=True)
        if IS_MACOS:
            return [w["id"] for w in _mac_windows_info(onscreen_only=True)
                    if w["pid"] == int(pid)
                    and w["bounds"].get("Width", 0) >= 100
                    and w["bounds"].get("Height", 0) >= 100]
        proc = subprocess.run(["xdotool", "search", "--onlyvisible", "--pid", str(pid)],
                              text=True, stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, timeout=15)
        return [int(line) for line in proc.stdout.splitlines() if line.strip().isdigit()]

    def any_xids(self, pid: int) -> list[int]:
        if IS_WINDOWS:
            return win_top_windows(pid, visible_only=False)
        if IS_MACOS:
            return [w["id"] for w in _mac_windows_info()
                    if w["pid"] == int(pid)
                    and w["bounds"].get("Width", 0) >= 100
                    and w["bounds"].get("Height", 0) >= 100]
        proc = subprocess.run(["xdotool", "search", "--pid", str(pid)],
                              text=True, stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, timeout=15)
        return [int(line) for line in proc.stdout.splitlines() if line.strip().isdigit()]

    def close_window_button(self, wid: int) -> None:
        """Rownowaznosc klikniecia systemowego przycisku X / Alt+F4 per platforma."""
        if IS_LINUX:
            send_wm_delete_message(wid)
        elif IS_WINDOWS:
            win_post_close(wid)
        else:
            box = mac_close_button_point(wid)
            if box is None:
                raise RuntimeError(f"brak okna macOS o identyfikatorze {wid}")
            # Przycisk zamykania lewy gorny rog belki tytulu AppKit (przyblizony srodek).
            mac_click_point(box[0] + 14.0, box[1] + 14.0)

    def wait_until(self, fn, label: str, timeout: float = 30):
        deadline = time.monotonic() + timeout
        last = None
        while time.monotonic() < deadline:
            last = fn()
            if last:
                return last
            time.sleep(0.25)
        raise TimeoutError(f"timeout: {label} (ostatni stan: {last!r})")

    # --- HTTP do mostka i /window/eval ---
    def bridge_info(self, role: str) -> dict:
        return json.loads(Path(str(self.control / role) + ".bridge.json").read_text("utf-8"))

    def http_json(self, role: str, method: str, path: str,
                  body: dict | None = None, timeout: float = 15) -> dict:
        info = self.bridge_info(role)
        url = f"http://127.0.0.1:{int(info['port'])}{path}"
        data = None if body is None else json.dumps(body).encode("utf-8")
        req = urllib.request.Request(url, data=data, method=method, headers={
            "Authorization": "Bearer " + info["token"],
            "Content-Type": "application/json",
        })
        opener = urllib.request.build_opener(urllib.request.ProxyHandler({}))
        with opener.open(req, timeout=timeout) as resp:
            return json.loads(resp.read().decode("utf-8"))

    @staticmethod
    def _decode_eval(raw):
        if isinstance(raw, str):
            try:
                return json.loads(raw)
            except ValueError:
                return raw
        return raw

    def eval_sync(self, role: str, js: str, timeout: float = 30):
        deadline = time.monotonic() + timeout
        last_err = None
        while time.monotonic() < deadline:
            self.eval_seq += 1
            eid = f"ev{self.eval_seq}"
            try:
                sub = self.http_json(role, "POST", "/window/eval", {"id": eid, "js": js}, timeout=10)
                if not sub.get("ok"):
                    raise RuntimeError(str(sub))
                while time.monotonic() < deadline:
                    poll = self.http_json(role, "POST", "/window/eval", {"id": eid}, timeout=10)
                    if poll.get("status") == "done":
                        value = self._decode_eval(poll.get("result"))
                        if isinstance(value, dict) and "__error" in value:
                            raise JsEvalError(f"JS w oknie {role}: {value['__error']}")
                        return value
                    time.sleep(0.1)
            except JsEvalError:
                raise
            except (OSError, ValueError, RuntimeError, urllib.error.URLError) as exc:
                last_err = exc
            time.sleep(0.2)
        raise TimeoutError(f"eval_sync timeout {role}: {last_err}")

    def eval_async(self, role: str, expr: str, timeout: float = 45):
        key = f"r{self.eval_seq}"
        self.eval_seq += 1
        start_js = (
            '(function(){window.__e2e=window.__e2e||{};'
            f'window.__e2e["{key}"]={{done:false}};'
            f'Promise.resolve().then(function(){{return ({expr});}}).then('
            f'function(v){{window.__e2e["{key}"]={{done:true,ok:true,val:v===undefined?null:v}};}},'
            f'function(e){{window.__e2e["{key}"]={{done:true,ok:false,err:String(e&&e.stack||e)}};}});'
            'return true;})()'
        )
        self.eval_sync(role, start_js, timeout=15)
        poll_js = f'(window.__e2e && window.__e2e["{key}"]) ? window.__e2e["{key}"] : null'
        deadline = time.monotonic() + timeout
        while time.monotonic() < deadline:
            value = self.eval_sync(role, poll_js, timeout=10)
            if isinstance(value, str):
                value = self._decode_eval(value)
            if isinstance(value, dict) and value.get("done"):
                if value.get("ok"):
                    return value.get("val")
                raise RuntimeError(f"wyjatek JS w {role}: {value.get('err')}")
            time.sleep(0.2)
        raise TimeoutError(f"eval_async timeout {role} dla: {expr[:120]}")

    def wait_js(self, role: str, expr: str, label: str, timeout: float = 45):
        deadline = time.monotonic() + timeout
        last = None
        last_err = ""
        while time.monotonic() < deadline:
            try:
                last = self.eval_sync(role, expr, timeout=10)
                last_err = ""
            except Exception as exc:
                last_err = f"{type(exc).__name__}: {str(exc)[:200]}"
            if last:
                return last
            time.sleep(0.25)
        raise TimeoutError(f"timeout: {label} (ostatni stan: {last!r}, ostatni blad: {last_err})")

    # --- fazy scenariusza ---
    def wait_window_init(self, role: str) -> None:
        self.wait_js(role, "!!(window.__arkszeptMudlet && window.__arkszeptMudlet.isInitialized())",
                     f"{role}: silnik JS zainicjalizowany", timeout=90)
        self.wait_js(role, f"localStorage.getItem('currentCharacter') === '{role}'",
                     f"{role}: currentCharacter z GMCP", timeout=45)

    def run_window_lifecycle(self) -> None:
        role = "Alice"
        hpid, wpid = self.window_process(role)
        self.wait_until(lambda: bool(self.any_xids(wpid)), "okno X istnieje", 30)
        time.sleep(0.5)
        if self.visible_xids(wpid):
            raise RuntimeError("okno webview po starcie autostart powinno byc ukryte")

        self.command(role, "alias /arkszept")
        self.wait_until(lambda: bool(self.visible_xids(wpid)), "alias /arkszept pokazuje okno")
        wids = self.visible_xids(wpid)

        self.command(role, "alias /arkszept")
        time.sleep(0.5)
        if wpid not in child_pids(hpid) or not pid_running(wpid):
            raise RuntimeError("drugi /arkszept zabral lub zmienil proces okna")

        display = self.eval_sync(role,
            "getComputedStyle(window.__arkszeptMudlet.panel._root.querySelector('button[title=\"Zamknij\"]')).display")
        if display != "none":
            raise RuntimeError(f"przycisk X panelu powinien byc ukryty, display={display!r}")

        # Zamkniecie okna przez X (WM_DELETE_WINDOW) ukrywa, nie zabija silnika.
        wids = self.visible_xids(wpid)
        if not wids:
            raise RuntimeError("brak widocznego okna przed WM_DELETE_WINDOW")
        self.close_window_button(wids[0])
        self.wait_until(lambda: not self.visible_xids(wpid), "zamkniecie X ukrywa okno")
        if not pid_running(wpid) or wpid not in child_pids(hpid):
            raise RuntimeError("zamkniecie X zabito proces okna")
        alive = self.eval_sync(role, "window.__arkszeptMudlet.isInitialized() === true")
        if alive is not True:
            raise RuntimeError("silnik okna nie zyje po ukryciu przez X")

        self.command(role, "alias /arkszept")
        self.wait_until(lambda: bool(self.visible_xids(wpid)), "ponowny /arkszept przywraca okno")
        if wpid not in child_pids(hpid):
            raise RuntimeError("po ponownym pokazaniu okna PID dziecka sie zmienil")
        self._lifecycle_pids = (hpid, wpid)
        self._print_metric("window-lifecycle", "ok PID=" + str(wpid))

    def press_f5(self, down: bool) -> None:
        if IS_LINUX:
            if down:
                self.xdotool("keydown", "F5")
            else:
                self.xdotool("keyup", "F5")
        elif IS_WINDOWS:
            win_key_f5(down)
        else:
            mac_key_f5(down)

    def run_ptt_chain(self) -> None:
        role = "Bob"
        _, wpid = self.window_process(role)
        if self.visible_xids(wpid):
            raise RuntimeError("okno B obowiazuje w tej fazie ukryte/nie majace fokusu")
        rec_ok = self.eval_sync(role,
            "(function(){window.__pttLog=[];"
            "window.__pttRec=function(e){if(e.code==='F5'){window.__pttLog.push(e.type+':'+e.code);}};"
            "document.addEventListener('keydown',window.__pttRec,true);"
            "document.addEventListener('keyup',window.__pttRec,true);return true;})()")
        if rec_ok is not True:
            raise RuntimeError(f"instalacja nasluchu PTT nie zwrocila true: {rec_ok!r}")
        ok_set = self.eval_async(role,
            "(async function(){"
            "var l=window.__arkszeptMudlet.logic;"
            "var a=await l.setVoiceBind({code:'F5',ctrl:false,alt:false,shift:false});"
            "var b=await l.setVoicePtt(true);"
            "return a===true && b===true;})()")
        if ok_set is not True:
            raise RuntimeError(f"setVoiceBind/setVoicePtt zwrocily {ok_set!r}")
        time.sleep(0.5)
        self.press_f5(True)
        try:
            time.sleep(1.2)
        finally:
            self.press_f5(False)
        try:
            self.wait_until(
                lambda: len(self.eval_sync(role, "window.__pttLog.slice()", timeout=10) or []) >= 2,
                "keydown i keyup PTT w oknie", timeout=20)
        except TimeoutError as exc:
            seen_log = self.eval_sync(role, "window.__pttLog.slice()", timeout=10)
            raise TimeoutError(f"{exc}; __pttLog={seen_log!r}") from exc
        log_events = self.eval_sync(role, "window.__pttLog.slice()")
        if log_events != ["keydown:F5", "keyup:F5"]:
            raise RuntimeError(f"nieoczekiwane zdarzenia PTT: {log_events!r}")

        off = self.eval_async(role, "window.__arkszeptMudlet.logic.setVoicePtt(false)")
        if off is not True:
            raise RuntimeError("wylaczenie PTT nie zapisalo sie")
        self.eval_sync(role, "(function(){window.__pttLog=[];return true;})()")
        self.press_f5(True)
        try:
            time.sleep(0.3)
        finally:
            self.press_f5(False)
        time.sleep(0.6)
        after_off = self.eval_sync(role, "window.__pttLog.slice()")
        if after_off != []:
            raise RuntimeError(f"po wylaczeniu PTT przyszly zdarzenia: {after_off!r}")
        self._print_metric("ptt-keyboard", "keydown/up bez powtorzen i wylaczenie OK")

    def run_pair_and_crypto(self) -> None:
        add_a = self.eval_async("Alice", "(async function(){var r=await window.__arkszeptMudlet.logic.addContact('Bob','Boba','Bobowi');return {ok:!!r.ok,reason:r.reason||''};})()")
        add_b = self.eval_async("Bob", "(async function(){var r=await window.__arkszeptMudlet.logic.addContact('Alice','Alicji','Alicji');return {ok:!!r.ok,reason:r.reason||''};})()")
        if not add_a.get("ok") or not add_b.get("ok"):
            raise RuntimeError(f"addContact blad: {add_a} {add_b}")

        pair_a = self.eval_async("Alice", "(async function(){var r=await window.__arkszeptMudlet.logic.pair('Bob');return {ok:!!r.ok,reason:r.reason||''};})()")
        if not pair_a.get("ok"):
            raise RuntimeError(f"pair Alice blad: {pair_a}")
        self.wait_js("Bob",
            "!!(window.__arkszeptMudlet.logic.getContact('Alice') && window.__arkszeptMudlet.logic.getContact('Alice').machine.incoming)",
            "oferta parowania dotarla do Bob", timeout=60)
        acc_b = self.eval_async("Bob", "(async function(){var r=await window.__arkszeptMudlet.logic.accept('Alice');return {ok:!!r.ok,reason:r.reason||''};})()")
        if not acc_b.get("ok"):
            raise RuntimeError(f"accept Bob blad: {acc_b}")

        for role, peer in (("Alice", "Bob"), ("Bob", "Alice")):
            self.wait_js(role,
                f"!!(window.__arkszeptMudlet.logic.getContact('{peer}') && window.__arkszeptMudlet.logic.getContact('{peer}').machine.session.active)",
                f"{role}: aktywna sesja z {peer}", timeout=60)

        fp_a = self.eval_sync("Alice", "Array.from(window.__arkszeptMudlet.logic.getContact('Bob').machine.fp8 || [])")
        fp_b = self.eval_sync("Bob", "Array.from(window.__arkszeptMudlet.logic.getContact('Alice').machine.fp8 || [])")
        if not fp_a or fp_a != fp_b:
            raise RuntimeError(f"fp8 sie roznia: {fp_a} vs {fp_b}")

        # Szyfrogram zniknal z konsoli obu profili i zostal jadalny lokalnie.
        for role in self.roles:
            self.command(role, "wait_deleted 123ABD")
            self.command(role, "expect_console_lacks 123ABD")

        msg1 = "K9SecretPlainAlpha"
        sent = self.eval_async("Alice", f"(async function(){{var r=await window.__arkszeptMudlet.logic.sendText('Bob','{msg1}');return {{ok:!!r.ok,reason:r.reason||''}};}})()")
        if not sent.get("ok"):
            raise RuntimeError(f"sendText blad: {sent}")
        self.wait_js("Bob",
            f"window.__arkszeptMudlet.logic.getContact('Alice').history.some(function(e){{return e.dir==='in' && e.text==='{msg1}';}})",
            "Bob odszyfrowal wiadomosc w historii", timeout=45)
        self.wait_js("Alice",
            f"window.__arkszeptMudlet.logic.getContact('Bob').history.some(function(e){{return e.dir==='out' && e.text==='{msg1}';}})",
            "Alice ma wpis wysylki w historii", timeout=30)

        server_log = (self.work / "server.jsonl").read_text("utf-8", errors="replace")
        if msg1 in server_log:
            raise RuntimeError("jawny tekst wiadomosci trafil do logu serwera gry")
        if "123ABD" not in server_log:
            raise RuntimeError("serwer gry nie zobaczyl ramek szyfru")

        # Jawny szept od gracza bez markera zostaje w konsoli; zdeformowana
        # czesciowa ramka jest usuwana z triggera, a rdzen (1:1 jak w pozostalych
        # klientach) zatrzymuje ja w buforze reassemblacji do limitu 120 s.
        self.command("Alice", "send_raw szepnij bobowi JawnyPlainTokenK9")
        self.command("Bob", "wait_console_has JawnyPlainTokenK9")
        self.command("Bob", "expect_not_deleted JawnyPlainTokenK9")
        self.command("Bob", "send_raw f9a-raw Bob Alice szepcze do ciebie: 123ABDMalformedK9")
        self.command("Bob", "wait_deleted 123ABDMalformedK9")
        time.sleep(0.3)
        self.command("Bob", "expect_console_lacks 123ABDMalformedK9")
        self._print_metric("crypto-gag", "fp8 zgodne, ramka usunieta z triggera i w buforze reassemblacji, jawny tekst widoczny")

    def run_panel_dom_flow(self) -> None:
        role = "Alice"
        self.wait_js(role,
            "!!(window.__arkszeptMudlet && window.__arkszeptMudlet.panel && window.__arkszeptMudlet.panel._root)",
            "panel dostepny dla scenariusza DOM", 30)

        self.eval_sync(role,
            "(function(){var r=window.__arkszeptMudlet.panel._root;"
            "var rows=r.querySelectorAll('.crow');"
            "for(var i=0;i<rows.length;i++){if(rows[i].textContent.indexOf('Bob')!==-1){"
            "rows[i].dispatchEvent(new MouseEvent('pointerdown',{bubbles:true,cancelable:true}));"
            "rows[i].click();return true;}}"
            "throw new Error('brak wiersza Bob w liscie .crow');})()", timeout=15)
        self.wait_js(role,
            "!!window.__arkszeptMudlet.panel._root.querySelector('.composer textarea')",
            "kompozytor rozmowy z Bobem w DOM", 20)

        def switch_bearer(target: str) -> None:
            open_js = (
                "(function(){var r=window.__arkszeptMudlet.panel._root;"
                "var items=r.querySelectorAll('.menu-item');var found=false;"
                "for(var i=0;i<items.length;i++){if(items[i].textContent==='" + target + "')found=true;}"
                "if(!found){var chip=r.querySelector('.bearer-chip');"
                "if(!chip)throw new Error('brak .bearer-chip');chip.click();}"
                "return true;})()"
            )
            click_js = (
                "(function(){var r=window.__arkszeptMudlet.panel._root;"
                "var items=r.querySelectorAll('.menu-item');"
                "for(var i=0;i<items.length;i++){if(items[i].textContent==='" + target + "'){"
                "items[i].click();return true;}}"
                "throw new Error('brak pozycji menu " + target + "');})()"
            )
            self.eval_sync(role, open_js, timeout=15)
            self.eval_sync(role, click_js, timeout=15)

        switch_bearer("Telepatia")
        overcap_js = (
            "(function(){var r=window.__arkszeptMudlet.panel._root;"
            "var ta=r.querySelector('.composer textarea');var btn=r.querySelector('.send-btn');"
            "var draft='telepatia-draft-'+'x'.repeat(6000);"
            "ta.value=draft;ta.dispatchEvent(new Event('input',{bubbles:true}));"
            "var lc=r.querySelector('.lines-counter');"
            "if(!btn.disabled)throw new Error('send-btn nie zablokowany przy telepatii overcap');"
            "if(!lc||lc.className.indexOf('danger')===-1)throw new Error('brak klasy danger na liczniku');"
            "btn.click();"
            "if(ta.value!==draft)throw new Error('szkic zniknal po probie zablokowanej wysylki');"
            "window.__domFlowDraft=draft;return true;})()"
        )
        self.eval_sync(role, overcap_js, timeout=15)
        switch_bearer("Szept")
        preserved_js = (
            "(function(){var r=window.__arkszeptMudlet.panel._root;"
            "var ta=r.querySelector('.composer textarea');"
            "if(!ta||ta.value!==window.__domFlowDraft)throw new Error('szkic nie zostal zachowany po zmianie nosnika');"
            "ta.value='';ta.dispatchEvent(new Event('input',{bubbles:true}));return true;})()"
        )
        self.eval_sync(role, preserved_js, timeout=15)

        send_js = (
            "(function(){if(window.__domFlowSentDone)return true;"
            "var r=window.__arkszeptMudlet.panel._root;"
            "var ta=r.querySelector('.composer textarea');var btn=r.querySelector('.send-btn');"
            "ta.value='DomPanelPlainOmega';ta.dispatchEvent(new Event('input',{bubbles:true}));"
            "if(btn.disabled)throw new Error('send-btn nadal disabled po poprawnym tekscie');"
            "window.__domFlowSentDone=true;btn.click();return true;})()"
        )
        self.eval_sync(role, send_js, timeout=15)
        self.wait_js(role,
            "(function(){var ta=window.__arkszeptMudlet.panel._root.querySelector('.composer textarea');"
            "return !!ta && ta.value==='';})()",
            "szkic kompozytora wyczyszczony po wysylce z DOM", 20)
        self.wait_js("Bob",
            "window.__arkszeptMudlet.logic.getContact('Alice').history.some(function(e){return e.dir==='in' && e.text==='DomPanelPlainOmega';})",
            "Bob odszyfrowal wiadomosc wyslana przez DOM panelu Alice", 45)

        self.eval_sync(role,
            "(function(){var r=window.__arkszeptMudlet.panel._root;"
            "if(r.querySelector('.bind-label'))return true;"
            "var g=r.querySelector('.gear-btn');if(!g)throw new Error('brak .gear-btn');"
            "if(g.disabled)throw new Error('gear-btn disabled poza nagrywaniem');"
            "g.click();return true;})()", timeout=15)
        self.wait_js(role,
            "(function(){var b=window.__arkszeptMudlet.panel._root.querySelector('.bind-label');"
            "return !!b && b.textContent.indexOf('Aktualny:')!==-1;})()",
            "ustawienia DOM pokazuja etykiete aktualnego bindu", 20)
        self.eval_sync(role,
            "(function(){if(!window.__arkszeptMudlet.panel._root.querySelector('.bind-label'))return true;"
            "document.dispatchEvent(new KeyboardEvent('keydown',{key:'Escape',code:'Escape',bubbles:true,cancelable:true}));"
            "return true;})()", timeout=15)
        self.wait_js(role,
            "!window.__arkszeptMudlet.panel._root.querySelector('.bind-label')",
            "Escape zamknel widok ustawien", 20)
        self._print_metric("panel-dom-flow", "klik wiersza, telepatia overcap, szkic, wysylka i Esc przez DOM")

    def run_dziennik_sentlog(self) -> None:
        role = "Alice"
        entries = self.eval_sync(role, "window.__arkszeptMudlet.logic.sentLogEntries()", timeout=10)
        if not isinstance(entries, list) or not entries:
            raise RuntimeError(f"dziennik ramek powinien miec wpisy po parowaniu i kryptografii: {entries!r}")
        msg_frames = [e for e in entries if isinstance(e, dict) and e.get("frameType") == "msg"]
        if not msg_frames or not any(
            isinstance(e.get("lines"), list) and any("123ABD" in str(line) for line in e["lines"])
            for e in msg_frames
        ):
            raise RuntimeError(f"dziennik bez ramki msg z linia szyfru 123ABD: {entries!r}")
        for e in entries:
            for line in (e.get("lines") or []) if isinstance(e, dict) else []:
                if "JawnyPlainTokenK9" in str(line) or "K9SecretPlainAlpha" in str(line):
                    raise RuntimeError(f"dziennik zawiera jawny tekst zamiast wylacznie linii drutu: {line!r}")

        self.command(role, "alias /arkszept")
        self.wait_until(lambda: bool(self.visible_xids(self.window_process(role)[1])),
                        "okno A pokazane do testu dziennika", 20)
        opened = self.eval_sync(role,
            "(function(){var r=window.__arkszeptMudlet.panel._root;"
            "var chip=r.querySelector('.log-chip');if(!chip)return 'no-chip';"
            "chip.click();var ov=r.querySelector('.log-overlay');"
            "return !!(ov && ov.parentElement && ov.parentElement.classList.contains('wrap') && ov.querySelector('.log-panel'));"
            "})()")
        if opened is not True:
            raise RuntimeError(f"klik chipu dziennika nie otworzył widoku w .wrap: {opened!r}")

        rendered = self.eval_sync(role,
            "(function(){var r=window.__arkszeptMudlet.panel._root;"
            "return r.querySelectorAll('.log-overlay .log-entry').length > 0;"
            "})()")
        if rendered is not True:
            raise RuntimeError("widok dziennika nie pokazuje wpisow po otwarciu")

        cleared = self.eval_sync(role,
            "(function(){var r=window.__arkszeptMudlet.panel._root;"
            "var b=[].slice.call(r.querySelectorAll('.log-panel button')).find(function(x){return x.textContent==='Wyczy'+String.fromCharCode(347,263)+' dziennik';});"
            "if(!b)return 'no-clear-btn';b.click();"
            "return window.__arkszeptMudlet.logic.sentLogEntries().length===0 && !!r.querySelector('.log-overlay .log-empty');"
            "})()")
        if cleared is not True:
            raise RuntimeError(f"czyszczenie dziennika w widoku nie zadzialalo: {cleared!r}")

        closed = self.eval_sync(role,
            "(function(){var r=window.__arkszeptMudlet.panel._root;"
            "document.dispatchEvent(new KeyboardEvent('keydown',{key:'Escape',code:'Escape',bubbles:true,cancelable:true}));"
            "return r.querySelector('.log-overlay')===null;"
            "})()")
        if closed is not True:
            raise RuntimeError("Escape nie zamknal widoku dziennika")
        self._print_metric("dziennik-sentlog", f"{len(msg_frames)} ramek msg w buforze, widok DOM, czyszczenie i Esc OK")

    def run_restart_persistence(self) -> None:
        old_hpids = []
        old_wpids = []
        for role in self.roles:
            hpid = self.find_helper_pid(self.bridge_info(role)["token"])
            if hpid:
                old_hpids.append(hpid)
                old_wpids.extend(k for k in child_pids(hpid) if pid_running(k))

        fp_before = {
            "Alice": self.eval_sync("Alice", "Array.from(window.__arkszeptMudlet.logic.getContact('Bob').machine.fp8 || [])"),
            "Bob": self.eval_sync("Bob", "Array.from(window.__arkszeptMudlet.logic.getContact('Alice').machine.fp8 || [])"),
        }
        self.phase = "restart"
        self.close()
        self.reset_control()
        marker = self.control / "expect-restart"
        marker.write_text("restart\n", encoding="utf-8")
        for pid in old_hpids + old_wpids:
            try:
                self.wait_until(lambda p=pid: not pid_running(p), f"proces {pid} zakonczony", 20)
            except TimeoutError as exc:
                raise RuntimeError(f"proces {pid} zostal po close Mudleta") from exc

        try:
            self.start_mudlet()
        finally:
            if marker.exists():
                marker.unlink()

        for role, peer in (("Alice", "Bob"), ("Bob", "Alice")):
            self.wait_window_init(role)
            self.wait_js(role,
                f"window.__arkszeptMudlet.logic.listContacts().indexOf('{peer}') >= 0",
                f"{role}: kontakt {peer} po restarcie", timeout=45)
            expected_fp = json.dumps(fp_before[role], separators=(",", ":"))
            self.wait_js(role,
                f"(function(){{var a=Array.from(window.__arkszeptMudlet.logic.getContact('{peer}').machine.fp8 || []);return a.length > 0 && JSON.stringify(a) === {json.dumps(expected_fp)};}})()",
                f"{role}: odcisk klucza po restarcie zgodny", timeout=30)
        bind_code = self.eval_sync("Bob", "(window.__arkszeptMudlet.logic.getVoiceBind() || {}).code || ''")
        ptt_flag = self.eval_sync("Bob", "window.__arkszeptMudlet.logic.voicePtt()")
        if bind_code != "F5" or ptt_flag is not False:
            raise RuntimeError(f"ustawienia PTT nie przetrwaly restartu: code={bind_code!r} ptt={ptt_flag!r}")

        active_a = self.eval_sync("Alice", "window.__arkszeptMudlet.logic.getContact('Bob').machine.session.active === true")
        active_b = self.eval_sync("Bob", "window.__arkszeptMudlet.logic.getContact('Alice').machine.session.active === true")
        if active_a is not True or active_b is not True:
            raise RuntimeError(f"sesja szyfrujaca nie przetrwala restartu: A={active_a} B={active_b}")

        msg2 = "K9PostRestartBeta"
        sent2 = self.eval_async("Alice", f"(async function(){{var r=await window.__arkszeptMudlet.logic.sendText('Bob','{msg2}');return {{ok:!!r.ok,reason:r.reason||''}};}})()")
        if not sent2.get("ok"):
            raise RuntimeError(f"sendText po restarcie blad: {sent2}")
        self.wait_js("Bob",
            f"window.__arkszeptMudlet.logic.getContact('Alice').history.some(function(e){{return e.dir==='in' && e.text==='{msg2}';}})",
            "odszyfrowanie wiadomosci po restarcie", timeout=45)
        server_log = (self.work / "server.jsonl").read_text("utf-8", errors="replace")
        if msg2 in server_log:
            raise RuntimeError("jawny tekst po restarcie trafil do logu serwera")
        self._print_metric("restart", "kontakty, KV i sesja szyfrujaca trwale")

    @staticmethod
    def _print_metric(name: str, value: str) -> None:
        print(f"NATIVE-WEBVIEW {name}: {value}", flush=True)

    def run(self) -> None:
        if not self.direct_display:
            raise RuntimeError("scenariusz okna wymaga trybu bezposredniego GUI")
        if IS_LINUX and not os.environ.get("DISPLAY"):
            raise RuntimeError("scenariusz okna na Linuksie wymaga zewnetrznego DISPLAY (xvfb-run)")
        package = ROOT / "dist" / self.package_name
        if not package.is_file():
            raise RuntimeError(f"brak paczki {package}; zbuduj build_mpackage.py")
        shutil.rmtree(self.home, ignore_errors=True)
        shutil.rmtree(self.control, ignore_errors=True)
        self.control.mkdir(parents=True, exist_ok=True)
        # Brak starych plikow serwera/portu z wczesniejszych przebiegow w tym work-dir.
        for stale in self.work.glob("server.port*"):
            stale.unlink(missing_ok=True)
        for stale in self.work.glob("server.jsonl"):
            stale.unlink(missing_ok=True)
        for stale in self.work.glob("mudlet-*.log"):
            stale.unlink(missing_ok=True)
        try:
            port = self.start_server()
            self.prepare_profiles(port)
            self.start_mudlet()
            for role in self.roles:
                self.wait_window_init(role)
            self._print_metric("boot", f"Mudlet {self.mudlet_version} dwa profile i okna gotowe")
            self.run_window_lifecycle()
            self.run_ptt_chain()
            self.run_pair_and_crypto()
            self.run_panel_dom_flow()
            self.run_dziennik_sentlog()
            self.run_restart_persistence()
            self.close()
        finally:
            self.stop()


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--mudlet", required=True, type=Path)
    parser.add_argument("--work-dir", type=Path, default=Path("/tmp/arkszept-f9a-native-webview"))
    parser.add_argument("--package-name", default="arkadia_mudlet_arkszept.mpackage")
    args = parser.parse_args()
    run = NativeRun(args.mudlet, args.work_dir, package_name=args.package_name,
                    direct_display=True)
    run.run()
    print("NATIVE WEBVIEW E2E OK")
    return 0


if __name__ == "__main__":
    sys.exit(main())
