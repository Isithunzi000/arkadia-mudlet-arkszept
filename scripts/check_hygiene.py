#!/usr/bin/env python3
"""Strażnik higieny repo (PLAN.md §9 pkt 4, §12) — ZAWSZE read-only.

Skanuje tracked files pod kątem:
1. Wulgaryzmów — wzorzec budowany z fragmentów (lista NIE może zawierać
   wulgaryzmów dosłownie, bo sama byłaby naruszeniem zasady czystości repo).
2. Sekretów — realne tokeny (github_pat_, klucze PEM, sk-..., AWS AKIA...).
3. Ścieżek/nazw środowiska roboczego (montaże robocze poza repo).
4. Prawdziwych imion postaci z gry — zewnętrzny plik .name-blocklist
   (gitignored, jedno imię na linię, '#' = komentarz; wzór rp:
   tests/test_name_blocklist.py). Brak pliku = pomijamy (CI-neutralne),
   jak w repo ground truth.

Wyjście: lista naruszeń (plik:linia) + exit 1; czysto = exit 0.
Uruchamiany lokalnie przed każdym commitem i w CI (tests.yml).
"""
import os
import re
import subprocess
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
NAME_BLOCKLIST = os.path.join(ROOT, ".name-blocklist")

# Wulgaryzmy: konstrukcja z fragmentów (repo pozostaje czyste literalnie).
_FRAGS = [
    ("ch", "uj"), ("ku", "rw"), ("pie", "rdol"), ("jeb", ""),
    ("skur", "wysyn"), ("dzi", "wka"), ("kur", "wa"), ("piz", "da"),
    ("doj", "eb"), ("wyj", "eb"), ("zaj", "eb"), ("naj", "eb"),
    ("spier", "dalaj"), ("wypier", "dalaj"), ("oddal", " się"),
]
PROFANITY = re.compile(
    "(" + "|".join(a + b for a, b in _FRAGS if b) + ")", re.IGNORECASE)

SECRETS = re.compile(
    r"github_pat_[A-Za-z0-9_]{20,}"
    r"|-----BEGIN [A-Z ]*PRIVATE KEY-----"
    r"|sk-[A-Za-z0-9]{20,}"
    r"|AKIA[0-9A-Z]{16}"
)

ENV_PATHS = re.compile(r"/mnt/[A-Za-z0-9_./-]+|/home/[a-z]+/(work|projekty)/")

TEXT_EXT = re.compile(
    r"\.(lua|py|md|yml|yaml|json|xml|txt|mjs|js|ts|lua\.in)$", re.IGNORECASE)
# Binaria vendoringowane (wektory) — bez skanowania tekstowego.
ALWAYS_SKIP = re.compile(r"\.(bit|c2|armor|wasm|png)$", re.IGNORECASE)
# Zbyt UI www (gui/ui/): kopiowany wiernie, przypięty sha256 w
# docs/PRODUKCJA-MP.json; generowane bloby base64 (wasm w .js) dają
# fałszywe trafienia wzorca wulgaryzmu. KOD WŁASNY (gui/index.html,
# gui/mudlet_main.js) jest skanowany normalnie.
VENDORED_UI = re.compile(r"^gui/ui/")


def tracked_files():
    try:
        out = subprocess.run(["git", "ls-files"], cwd=ROOT,
                             capture_output=True, text=True, check=True)
        return [l.strip() for l in out.stdout.splitlines() if l.strip()]
    except Exception:
        # poza repo git — pełny spacer bez .git i dist
        result = []
        for base, dirs, files in os.walk(ROOT):
            dirs[:] = [d for d in dirs if d not in (".git", "dist", "__pycache__")]
            for f in files:
                result.append(os.path.relpath(os.path.join(base, f), ROOT))
        return sorted(result)


def load_name_blocklist():
    if not os.path.isfile(NAME_BLOCKLIST):
        return []
    names = []
    with open(NAME_BLOCKLIST, encoding="utf-8") as f:
        for line in f:
            line = line.strip()
            if line and not line.startswith("#"):
                names.append(line.lower())
    return names


def main():
    names = load_name_blocklist()
    name_re = (re.compile(r"(^|[^A-Za-zĄĆĘŁŃÓŚŹŻ])(" + "|".join(
        re.escape(n) for n in names) + r")([^A-Za-zĄĆĘŁŃÓŚŹŻ]|$)", re.IGNORECASE)
        if names else None)

    problems = []
    for rel in tracked_files():
        if ALWAYS_SKIP.search(rel) or VENDORED_UI.search(rel) \
                or not TEXT_EXT.search(rel):
            continue
        path = os.path.join(ROOT, rel)
        if not os.path.isfile(path):
            continue
        with open(path, encoding="utf-8", errors="replace") as f:
            for i, line in enumerate(f, 1):
                if PROFANITY.search(line):
                    problems.append("%s:%d: wulgaryzm" % (rel, i))
                if SECRETS.search(line):
                    problems.append("%s:%d: wzorzec sekretu" % (rel, i))
                if ENV_PATHS.search(line):
                    problems.append("%s:%d: ścieżka środowiska" % (rel, i))
                if name_re and name_re.search(line):
                    problems.append("%s:%d: imię z bloklisty" % (rel, i))

    if problems:
        for p in problems:
            print("HYGIENE " + p)
        print("BŁĄD: %d naruszeń" % len(problems))
        sys.exit(1)
    print("HYGIENE OK (%d plików, imion w bloklisty: %d)"
          % (len(tracked_files()), len(names)))


if __name__ == "__main__":
    main()
