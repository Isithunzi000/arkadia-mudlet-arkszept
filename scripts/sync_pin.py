#!/usr/bin/env python3
"""Strażnik pinów vendor/rp i vendor/www (ground truth protokołu,
PLAN.md §4 pkt 10, §6.1; MP-07/1).

vendor/rp/ zawiera testowy snapshot modułów JS rp oparty na 0e9633767e86
(4.2.2, norma Dargoth), z jednym jawnie dokumentowanym wyjątkiem:
fabryka makeKeygen2 w wire.js zachowuje wodospad CSPRNG -> pula entropii
-> odmowa, świadomą adaptację portu (Mudlet bez /dev/urandom nie ma innego
CSPRNG; norma 4.2.2 wymaga wyłącznie CSPRNG, test wire-keygen.test.mjs w
arkadia-dargoth-testy). Usunięcie wodospadu to zakres MP-03 (kryptografia);
do tego czasu snapshot i port trzymają ten sam kontrakt keygen. Moduły służą
wyłącznie strażnikom parzystości testów; NIE trafiają do paczki. Źródło bazy
i każdej korekty: REST pod pełnym sha, z weryfikacją blobów i wpisem w
WERYFIKACJE.md §153. PIN zamraża bajty faktycznie używanego snapshotu.

vendor/www/ (MP-07/1) zawiera testowy snapshot silnika normy w układzie
trójwarstwowym (decyzja 2026-12-18): arkszept_logic.js z
www-arkadia_arkszept @49ce096240af542e5fc7ca5aab127784a0d16620 (1.11.0)
oraz 8 modułów rdzennych z biblioteki arkszept-js
@2871037a5992a32fdac25ea891af3698ec972113 (v1.3.3; tarball z tagu,
weryfikacja sha256 z IMPORT-MANIFEST fail-closed; wire, vos, webm, ios,
ios_state, profile, storage, character_context — bajtowo identyczne
z kontraktem PARITY). Razem 9 plików: pełne domknięcie importów
arkszept_logic.js. Bump z b1e6ba49 / 1.8.0 w wydaniu 1.8.0, wpis
WERYFIKACJE norma-1.11.0. To silnik referencyjny złotego testu
różnicowego MP-07. UWAGA: wire/vos/ios NIE są wymienne z vendor/rp —
lineacja dg 4.2.2 różni się bajtowo (wodospad entropii w rp, inne limity
ios); porównanie wykonano bajtowo w audycie MP-07/1. Moduły służą
wyłącznie testom różnicowym; NIE trafiają do paczki.

Tryby:
  (bez argumentów)  read-only: porównuje sha256 plików z PIN we
                    WSZYSTKICH zarejestrowanych vendorach (rp i www);
                    drukje rozbieżności; exit 1 przy dryfie (PLAN.md §10)
  <nazwa>           read-only per vendor (rp|www)
  <katalog>         read-only dla dowolnego katalogu z PIN (mutacje
                    kontrolne w testach: kopia tymczasowa)
  --write <nazwa>   regeneruje PIN z bieżących plików (ręczny bump po
                    release źródła, z wpisem w trackerze — PLAN.md §9 pkt 10)
"""
import hashlib
import os
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
PIN_NAME = "PIN"
VENDORS = ("rp", "www")


def sha256(path):
    h = hashlib.sha256()
    with open(path, "rb") as f:
        for chunk in iter(lambda: f.read(65536), b""):
            h.update(chunk)
    return h.hexdigest()


def vendor_dir(name):
    return os.path.join(ROOT, "vendor", name)


def pin_path(vdir):
    return os.path.join(vdir, PIN_NAME)


def current_files(vdir):
    return sorted(f for f in os.listdir(vdir)
                  if f != PIN_NAME and os.path.isfile(os.path.join(vdir, f)))


def read_pin(vdir):
    entries = {}
    if not os.path.isfile(pin_path(vdir)):
        return entries
    with open(pin_path(vdir), encoding="utf-8") as f:
        for line in f:
            line = line.strip()
            if not line:
                continue
            digest, name = line.split(None, 1)
            entries[name.strip()] = digest
    return entries


def write_pin(name, vdir):
    files = current_files(vdir)
    if not files:
        raise SystemExit("BŁĄD: %s pusty — nic do przypięcia" % vdir)
    lines = ["%s  %s" % (sha256(os.path.join(vdir, f)), f) for f in files]
    with open(pin_path(vdir), "w", encoding="utf-8", newline="\n") as f:
        f.write("\n".join(lines) + "\n")
    print("PIN zapisany: %s: %d plików" % (name, len(files)))


def check(name, vdir):
    if not os.path.isdir(vdir):
        raise SystemExit("BŁĄD: %s nie istnieje — vendor niezsynchronizowany"
                         % vdir)
    files = current_files(vdir)
    pinned = read_pin(vdir)
    if not files:
        raise SystemExit("BŁĄD: %s puste — uruchom sync z tarballa źródła"
                         % vdir)
    if not pinned:
        raise SystemExit("BŁĄD: brak PIN — vendor nieprzypięty")
    problems = []
    for fname in files:
        digest = sha256(os.path.join(vdir, fname))
        if fname not in pinned:
            problems.append("brak w PIN: " + fname)
        elif pinned[fname] != digest:
            problems.append("sha256 różni się: " + fname)
    for fname in pinned:
        if fname not in files:
            problems.append("w PIN, brak na dysku: " + fname)
    if problems:
        for p in problems:
            print("ROZBIEŻNOŚĆ: %s: %s" % (name, p))
        return False
    print("PIN OK: %s %d plików zgodnych" % (name, len(files)))
    return True


def resolve(target):
    """Zwraca (nazwa, katalog) dla nazwy zarejestrowanej albo ścieżki."""
    if target in VENDORS:
        return target, vendor_dir(target)
    if os.path.isdir(target):
        return os.path.basename(os.path.abspath(target).rstrip("/")), \
            os.path.abspath(target)
    raise SystemExit("BŁĄD: nieznany vendor: " + target)


def main():
    args = [a for a in sys.argv[1:] if not a.startswith("--")]
    write = "--write" in sys.argv
    if write:
        if len(args) != 1:
            raise SystemExit("BŁĄD: --write wymaga dokładnie jednej nazwy")
        name, vdir = resolve(args[0])
        write_pin(name, vdir)
        return
    if len(args) == 0:
        ok = True
        for name in VENDORS:
            ok = check(name, vendor_dir(name)) and ok
        if not ok:
            raise SystemExit(1)
        return
    name, vdir = resolve(args[0])
    if not check(name, vdir):
        raise SystemExit(1)


if __name__ == "__main__":
    main()
