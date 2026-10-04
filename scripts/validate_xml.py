#!/usr/bin/env python3
"""Bramka well-formedness XML pakietu Mudleta (parser minidom/expat).

Kontrakt rodziny (KONWENCJE.md §4, wzorzec: pasek_validate.py).
Błąd parsowania → komunikat z numerem linii i kolumny + exit 1.
Wywoływana z: validate.yml (push/PR), build_mpackage.py (przed zipem).

W tym repo XML jest GENEROWANY ze src/ (KONWENCJE §9 dec. 1), więc
walidacja domyślnie dotyczy artefaktu w dist/ — najpierw build_xml.py.

Użycie:
  python3 scripts/validate_xml.py [plik.xml]
  (bez argumentu: dist/arkadia_mudlet_arkszept.xml)
"""
import os
import sys
import xml.dom.minidom
from xml.parsers.expat import ExpatError

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
DEFAULT_XML = os.path.join(ROOT, "dist", "arkadia_mudlet_arkszept.xml")


def validate_xml_bytes(xml_bytes, label):
    """Parsuje XML; przy błędzie wypisuje linię/kolumnę i przerywa (exit 1)."""
    try:
        xml.dom.minidom.parseString(xml_bytes)
    except ExpatError as e:
        raise SystemExit(
            "BŁĄD: %s nie jest poprawnym XML (linia %d, kolumna %d): %s"
            % (label, e.lineno, e.offset, e)
        )


def main():
    path = sys.argv[1] if len(sys.argv) > 1 else DEFAULT_XML
    if len(sys.argv) > 2 or not os.path.isfile(path):
        raise SystemExit(__doc__)
    with open(path, "rb") as f:
        data = f.read()
    validate_xml_bytes(data, os.path.basename(path))
    print("XML OK: " + os.path.basename(path))


if __name__ == "__main__":
    main()
