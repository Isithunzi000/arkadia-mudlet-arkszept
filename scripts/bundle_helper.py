#!/usr/bin/env python3
"""Tworzy przenosny katalog helpera Linux/macOS (F4C1).

Kopiuje zaleznosci przechodnie poza bibliotekami systemowymi. Linux uzywa
$ORIGIN/lib, macOS @loader_path/lib i @rpath. Nie zmienia pinow zaleznosci.
"""
import argparse
import os
from pathlib import Path
import shutil
import subprocess

LINUX_SYSTEM = {
    "libc.so.6", "libm.so.6", "libdl.so.2", "libpthread.so.0",
    "librt.so.1", "libutil.so.1", "ld-linux-x86-64.so.2", "linux-vdso.so.1",
}


def run_output(args):
    result = subprocess.run(args, check=True, text=True, capture_output=True)
    return result.stdout


def parse_ldd(text):
    dependencies = {}
    for raw in text.splitlines():
        line = raw.strip()
        if not line or "=>" not in line and not line.startswith("/"):
            continue
        if "=>" in line:
            name, target = line.split("=>", 1)
            name = name.strip()
            target = target.strip().split(" ", 1)[0]
            dependencies[name] = None if target == "not" and "not found" in line else target
        else:
            if "(0x" not in line:
                continue  # diagnostyka wersji glibc, nie wpis ladownika
            target = line.split(" ", 1)[0]
            dependencies[Path(target).name] = target
    return dependencies


def parse_otool(text):
    dependencies = []
    for raw in text.splitlines()[1:]:
        line = raw.strip()
        if line:
            dependencies.append(line.split(" ", 1)[0])
    return dependencies


def linux_system_library(name, path):
    return name in LINUX_SYSTEM or name.startswith("ld-linux")


def macos_system_library(path):
    return path.startswith("/usr/lib/") or path.startswith("/System/Library/")


def inspect_linux(path):
    return parse_ldd(run_output(["ldd", str(path)]))


def inspect_macos(path):
    return parse_otool(run_output(["otool", "-L", str(path)]))


def parse_rpaths(text):
    paths = []
    in_rpath = False
    for raw in text.splitlines():
        line = raw.strip()
        if line == "cmd LC_RPATH":
            in_rpath = True
        elif in_rpath and line.startswith("path "):
            paths.append(line[5:].split(" (offset", 1)[0])
            in_rpath = False
        elif line.startswith("cmd "):
            in_rpath = False
    return paths


def resolve_macos_dependency(dependency, parent):
    if not dependency.startswith("@rpath/"):
        return Path(dependency)
    name = dependency[len("@rpath/"):]
    parent = Path(parent).resolve()
    candidates = []
    for entry in parse_rpaths(run_output(["otool", "-l", str(parent)])):
        entry = entry.replace("@loader_path", str(parent.parent))
        entry = entry.replace("@executable_path", str(parent.parent))
        candidates.append(Path(entry) / name)
    candidates.extend([parent.parent / name, Path("/opt/homebrew/lib") / name,
                       Path("/usr/local/lib") / name])
    for candidate in candidates:
        if candidate.is_file():
            return candidate.resolve()
    raise RuntimeError("zaleznosc not found: %s (rodzic %s)" % (dependency, parent))


def patch_linux(path, rpath):
    if rpath is None:
        subprocess.run(["patchelf", "--remove-rpath", str(path)], check=True)
    else:
        subprocess.run(["patchelf", "--set-rpath", rpath, str(path)], check=True)


def edit_macos(path, dependencies, rpath, ident):
    original = inspect_macos(path)
    for dependency in original:
        if not macos_system_library(dependency):
            subprocess.run(["install_name_tool", "-change", dependency,
                            "@rpath/" + Path(dependency).name, str(path)], check=True)
    if ident:
        subprocess.run(["install_name_tool", "-id", ident, str(path)], check=True)
    subprocess.run(["install_name_tool", "-add_rpath", rpath, str(path)], check=True)


def sign_macos(path):
    subprocess.run(["codesign", "--force", "-s", "-", str(path)], check=True)


def copy_binary(binary, output):
    output.mkdir(parents=True, exist_ok=True)
    target = output / binary.name
    shutil.copy2(binary, target)
    return target


def bundle_linux(binary, output, inspect=inspect_linux, patch=patch_linux):
    binary = Path(binary).resolve(); output = Path(output).resolve()
    executable = copy_binary(binary, output)
    library_dir = output / "lib"; library_dir.mkdir(exist_ok=True)
    queue = [executable]; seen = set(); copied = {}
    while queue:
        current = queue.pop(0)
        if current in seen:
            continue
        seen.add(current)
        for name, source in sorted(inspect(current).items()):
            if linux_system_library(name, source):
                continue
            if source is None:
                raise RuntimeError("zaleznosc not found: %s w %s" % (name, current))
            origin = Path(source).resolve()
            if not origin.is_file():
                raise RuntimeError("zaleznosc not found: %s" % origin)
            target = library_dir / name
            previous = copied.get(name)
            if previous is not None and previous != origin:
                raise RuntimeError("konflikt nazw bibliotek: " + name)
            if previous is None:
                if target.exists() and target.read_bytes() != origin.read_bytes():
                    raise RuntimeError("niezgodna istniejaca biblioteka: " + str(target))
                shutil.copy2(origin, target)
                copied[name] = origin
                queue.append(target)
    webview_lib = Path(binary).resolve().parent / "lib" / "libarkszept_webview.so"
    if webview_lib.is_file() and not webview_lib.is_symlink():
        target_webview = library_dir / "libarkszept_webview.so"
        if target_webview.exists() and target_webview.read_bytes() != webview_lib.read_bytes():
            raise RuntimeError("niezgodna istniejaca biblioteka okna")
        shutil.copy2(webview_lib, target_webview)
        copied["libarkszept_webview.so"] = webview_lib.resolve()
    launcher_bin = Path(binary).resolve().parent / "arkszept-webview-window"
    if launcher_bin.is_file() and not launcher_bin.is_symlink():
        target_launcher = output / "arkszept-webview-window"
        shutil.copy2(launcher_bin, target_launcher)
        os.chmod(target_launcher, 0o755)
        # Proces okna i biblioteka WebKitGTK laduja biblioteki systemowe z hosta.
        # RPATH do lib/ zmuszal loader do wybrania starszej libstdc++.so.6 z paczki
        # audio, a systemowa ICU na nowszych dystrybucjach wymaga nowszego CXXABI.
        patch(target_launcher, None)
    patch(executable, "$ORIGIN/lib")
    for name in sorted(copied):
        if name == "libarkszept_webview.so":
            patch(library_dir / name, None)
        else:
            patch(library_dir / name, "$ORIGIN")
    return sorted("lib/" + name for name in copied)


def bundle_macos(binary, output, inspect=inspect_macos, resolve=resolve_macos_dependency,
                 edit=edit_macos, sign=sign_macos):
    binary = Path(binary).resolve(); output = Path(output).resolve()
    executable = copy_binary(binary, output)
    library_dir = output / "lib"; library_dir.mkdir(exist_ok=True)
    queue = [executable]; seen = set(); copied = {}
    while queue:
        current = queue.pop(0)
        if current in seen:
            continue
        seen.add(current)
        for source in sorted(inspect(current)):
            if macos_system_library(source):
                continue
            origin = Path(resolve(source, current)).resolve()
            if not origin.is_file():
                raise RuntimeError("zaleznosc not found: %s" % origin)
            # Nazwa wymagana przez Mach-O (SONAME), nie nazwa celu symlinku.
            name = Path(source).name
            target = library_dir / name
            previous = copied.get(name)
            if previous is not None and previous != origin:
                raise RuntimeError("konflikt nazw bibliotek: " + name)
            if previous is None:
                if target.exists() and target.read_bytes() != origin.read_bytes():
                    raise RuntimeError("niezgodna istniejaca biblioteka: " + str(target))
                shutil.copy2(origin, target)
                copied[name] = origin
                queue.append(target)
    edit(executable, ["@rpath/" + name for name in sorted(copied)],
         "@loader_path/lib", None)
    for name in sorted(copied):
        path = library_dir / name
        own = [item for item in copied if item != name]
        edit(path, ["@rpath/" + item for item in own], "@loader_path", "@rpath/" + name)
    sign(executable)
    for name in sorted(copied):
        sign(library_dir / name)
    return sorted("lib/" + name for name in copied)


def verify_linux(output):
    executable = output / "arkszept-audio"
    dependencies = inspect_linux(executable)
    for name, source in dependencies.items():
        if source is None:
            raise RuntimeError("po bundlingu not found: " + name)
        if not linux_system_library(name, source) and Path(source).resolve().parent != (output / "lib"):
            raise RuntimeError("zaleznosc poza paczka: %s => %s" % (name, source))


def verify_macos(output):
    for path in [output / "arkszept-audio", *sorted((output / "lib").glob("*"))]:
        for dependency in inspect_macos(path):
            if not macos_system_library(dependency) and not dependency.startswith("@rpath/"):
                raise RuntimeError("bezwzgledna zaleznosc poza paczka: " + dependency)


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--platform", choices=["linux", "macos"], required=True)
    parser.add_argument("--binary", type=Path, required=True)
    parser.add_argument("--output", type=Path, required=True)
    args = parser.parse_args()
    if args.platform == "linux":
        files = bundle_linux(args.binary, args.output)
        verify_linux(args.output.resolve())
    else:
        files = bundle_macos(args.binary, args.output)
        verify_macos(args.output.resolve())
    print("BUNDLE_OK %s %d bibliotek" % (args.platform, len(files)))
    for name in files:
        print(name)


if __name__ == "__main__":
    main()
