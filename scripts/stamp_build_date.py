#!/usr/bin/env python3
"""Stamp daty builda: nadpisuje stempel dzisiejszą datą (DD-MM-YYYY).

Kontrakt rodziny (KONWENCJE.md §3, wzorzec: pasek_stamp.py).
Cel: src/arkszept/build.lua (decyzja KONWENCJE §9 pkt 1 — stempel w źródłach,
XML dostaje go przez build_xml.py).
Odpalać PRZED buildem/tagiem; re-run tego samego dnia = no-op.
Wzorzec musi trafić dokładnie raz, inaczej exit 1.

Użycie: python3 scripts/stamp_build_date.py
"""
import os
import re
from datetime import date

TODAY = date.today().strftime("%d-%m-%Y")
HERE = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))

TARGETS = [
    ("src/arkszept/build.lua",
     re.compile(r'local ARKSZEPT_BUILD\s+= "\d{2}-\d{2}-\d{4}"'),
     'local ARKSZEPT_BUILD   = "%s"'),
]

STRICT = True


def stamp_file(root, rel, rx, template):
    path = os.path.join(root, rel)
    if not os.path.isfile(path):
        if STRICT:
            raise SystemExit("BŁĄD: brak pliku " + path)
        print("pomijam: " + rel + " (brak w drzewie źródeł)")
        return None
    with open(path, encoding="utf-8", newline="") as f:
        s = f.read()
    hits = rx.findall(s)
    if len(hits) != 1:
        raise SystemExit(
            "BŁĄD: wzorzec stempla w %s: %d trafień (oczekiwano 1)"
            % (rel, len(hits)))
    new = template % TODAY
    if hits[0] == new:
        print("bez zmian: %s (już %s)" % (rel, TODAY))
        return False
    s = s.replace(hits[0], new, 1)
    with open(path, "w", encoding="utf-8", newline="") as f:
        f.write(s)
    print("stamp: %s: %s -> %s" % (rel, hits[0], new))
    return True


def main():
    wyniki = [stamp_file(HERE, *t) for t in TARGETS]
    znalezione = [w for w in wyniki if w is not None]
    if not znalezione:
        raise SystemExit("BŁĄD: nie znaleziono żadnego celu w " + HERE)
    print("gotowe: zmieniono %d plik(ów)" % sum(znalezione))


if __name__ == "__main__":
    main()
