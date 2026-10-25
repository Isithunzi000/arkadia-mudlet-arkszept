"""Syntetyczne cztery artefakty do testow paczki; nigdy dane produkcyjne."""
from pathlib import Path


ARTIFACTS = {
    "windows-x86_64": ["arkszept-audio.exe", "libwebp.dll"],
    "linux-x86_64": ["arkszept-audio", "lib/libwebp.so.7"],
    "macos-arm64": ["arkszept-audio", "lib/libwebp.7.dylib"],
    "macos-x86_64": ["arkszept-audio", "lib/libwebp.7.dylib"],
}


def make_helpers(root):
    root = Path(root)
    root.mkdir(parents=True)
    for artifact, names in ARTIFACTS.items():
        for name in names:
            path = root / artifact / name
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_bytes((artifact + "/" + name + "\0fixture").encode())
    return root
