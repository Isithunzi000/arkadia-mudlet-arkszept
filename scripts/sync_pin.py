#!/usr/bin/env python3
"""Strażnik pinu vendor/rp (ground truth protokołu, PLAN.md §4 pkt 10, §6.1).

vendor/rp/ zawiera testowy snapshot modułów JS rp oparty na 6050cd8a
(v4.0.15), z jawnie dokumentowanymi korektami normy do 4.2.2. Moduły służą
wyłącznie strażnikom parzystości testów; NIE trafiają do paczki. Źródło bazy i
każdej korekty: tarball/REST pod pełnym sha, z weryfikacją blobów i wpisem w
WERYFIKACJE.md. PIN zamraża bajty faktycznie używanego snapshotu.

Tryby:
  (bez argumentów)  read-only: porównuje sha256 plików z PIN; drukuje
                    rozbieżności; exit 1 przy dryfie (PLAN.md §10)
  --write           regeneruje PIN z bieżących plików (ręczny bump po
                    release rp, z wpisem w trackerze — PLAN.md §9 pkt 10)
"""
import hashlib
import os
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
VENDOR = os.path.join(ROOT, "vendor", "rp")
PIN_NAME = "PIN"


def sha256(path):
    h = hashlib.sha256()
    with open(path, "rb") as f:
        for chunk in iter(lambda: f.read(65536), b""):
            h.update(chunk)
    return h.hexdigest()


def pin_path():
    return os.path.join(VENDOR, PIN_NAME)


def current_files():
    return sorted(f for f in os.listdir(VENDOR)
                  if f != PIN_NAME and os.path.isfile(os.path.join(VENDOR, f)))


def read_pin():
    entries = {}
    if not os.path.isfile(pin_path()):
        return entries
    with open(pin_path(), encoding="utf-8") as f:
        for line in f:
            line = line.strip()
            if not line:
                continue
            digest, name = line.split(None, 1)
            entries[name.strip()] = digest
    return entries


def write_pin():
    files = current_files()
    if not files:
        raise SystemExit("BŁĄD: vendor/rp pusty — nic do przypięcia")
    lines = ["%s  %s" % (sha256(os.path.join(VENDOR, f)), f) for f in files]
    with open(pin_path(), "w", encoding="utf-8", newline="\n") as f:
        f.write("\n".join(lines) + "\n")
    print("PIN zapisany: %d plików" % len(files))


def check():
    files = current_files()
    pinned = read_pin()
    if not files:
        raise SystemExit("BŁĄD: vendor/rp puste — uruchom sync z tarballa rp")
    if not pinned:
        raise SystemExit("BŁĄD: brak PIN — vendor nieprzypięty")
    problems = []
    for name in files:
        digest = sha256(os.path.join(VENDOR, name))
        if name not in pinned:
            problems.append("brak w PIN: " + name)
        elif pinned[name] != digest:
            problems.append("sha256 różni się: " + name)
    for name in pinned:
        if name not in files:
            problems.append("w PIN, brak na dysku: " + name)
    if problems:
        for p in problems:
            print("ROZBIEŻNOŚĆ: " + p)
        raise SystemExit(1)
    print("PIN OK: %d plików zgodnych" % len(files))


def main():
    if "--write" in sys.argv:
        write_pin()
    else:
        check()


if __name__ == "__main__":
    main()
