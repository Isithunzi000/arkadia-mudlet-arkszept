#!/usr/bin/env python3
"""Generator ikon PNG paczki (UI-D9, UI-v2 pkt 6).

Zrodlo sciezek: siatka SVG rp (arkadia-dargoth-arkszept index.ts
ARKSZEPT_ICON_PATHS) — 20 ikon, viewBox 24, obrys 1.5, currentColor.
Kopiuj-wklej 1:1 (ta sama siatka, zero zasobow zewnetrznych w runtime).

Wyjscie: src/arkszept/icons/<nazwa>-<dim|accent>-<16|24|32>.png
(komitowane; re-run tego samego zrodla = identyczne bajty).

Wymaga: cairosvg (narzedzie deweloperskie; NIE jest zaleznoscia paczki).

Uzyce: python3 scripts/build_icons.py [--check]
  --check: rebuild do katalogu tymczasowego + porownanie bajtowe z src/
           (bramka determinizmu/swiezosci, jak --check w build_mpackage).
"""
import os
import sys
import tempfile

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT = os.path.join(ROOT, "src", "arkszept", "icons")
MANIFEST = os.path.join(ROOT, "src", "arkszept", "icons.sha256")

# Tokeny UI-v2 (src/arkszept/ui.lua ARKSZEPT_TOKENS) — warianty ikon.
VARIANTS = {"dim": "#9aa0ab", "accent": "#d99a4e"}
SIZES = (16, 24, 32)

# Siatka rp 1:1 (index.ts ARKSZEPT_ICON_PATHS; kolejnosc alfabetyczna).
ICON_PATHS = {
    "arrow-back": '<path d="M19 12H5"/><path d="M12 19l-7-7 7-7"/>',
    "check": '<path d="M4 12l5 5L20 6"/>',
    "clock": '<circle cx="12" cy="12" r="9"/><path d="M12 7v5l3 3"/>',
    "dots": '<circle cx="12" cy="5" r="1"/><circle cx="12" cy="12" r="1"/>'
            '<circle cx="12" cy="19" r="1"/>',
    "file": '<path d="M14 3H7a2 2 0 0 0-2 2v14a2 2 0 0 0 2 2h10a2 2 0 0 0 2-2V8z"/>'
            '<path d="M14 3v5h5"/>',
    "gear": '<circle cx="12" cy="12" r="3.2"/><path d="M12 2.8v2.6"/>'
            '<path d="M12 18.6v2.6"/><path d="M2.8 12h2.6"/>'
            '<path d="M18.6 12h2.6"/><path d="M5.5 5.5l1.8 1.8"/>'
            '<path d="M16.7 16.7l1.8 1.8"/><path d="M18.5 5.5l-1.8 1.8"/>'
            '<path d="M7.3 16.7l-1.8 1.8"/>',
    "help": '<circle cx="12" cy="12" r="9"/>'
            '<path d="M9.2 9a2.8 2.8 0 0 1 5.5.7c0 1.8-2.7 2.3-2.7 3.8"/>'
            '<path d="M12 17h.01"/>',
    "image": '<rect x="4" y="5" width="16" height="14" rx="2"/>'
             '<circle cx="9" cy="10" r="1.6"/>'
             '<path d="M4.5 17l4.5-4.5 3.5 3.5 3-3 4 4"/>',
    "lock-closed": '<rect x="5" y="11" width="14" height="9" rx="2"/>'
                   '<path d="M8 11V7a4 4 0 0 1 8 0v4"/>',
    "lock-open": '<rect x="5" y="11" width="14" height="9" rx="2"/>'
                 '<path d="M8 11V7a4 4 0 0 1 7.8-1.3"/>',
    "lock-slashed": '<rect x="5" y="11" width="14" height="9" rx="2"/>'
                    '<path d="M8 11V7a4 4 0 0 1 7.6-1.9"/>'
                    '<path d="M4 4l16 16"/>',
    "mic": '<rect x="9" y="3" width="6" height="11" rx="3"/>'
           '<path d="M5 11a7 7 0 0 0 14 0"/><path d="M12 18v3"/>',
    "plus": '<path d="M12 5v14"/><path d="M5 12h14"/>',
    "shield-check": '<path d="M12 3l7 3v5c0 4.5-3 8-7 10-4-2-7-5.5-7-10V6z"/>'
                    '<path d="M9 12l2 2 4-4"/>',
    "shield-exclaim": '<path d="M12 3l7 3v5c0 4.5-3 8-7 10-4-2-7-5.5-7-10V6z"/>'
                      '<path d="M12 8v5"/><path d="M12 16h.01"/>',
    "smile": '<circle cx="12" cy="12" r="9"/>'
             '<path d="M8.5 14.5a4.5 4.5 0 0 0 7 0"/>'
             '<path d="M9 9.5h.01"/><path d="M15 9.5h.01"/>',
    "speaker": '<path d="M11 6 7 9.5H4v5h3l4 3.5z"/>'
               '<path d="M15 9.5a4 4 0 0 1 0 5"/>',
    "speaker-off": '<path d="M11 6 7 9.5H4v5h3l4 3.5z"/>'
                   '<path d="m15.5 9.5 5 5"/><path d="m20.5 9.5-5 5"/>',
    "star": '<path d="M12 3l2.7 5.6 6.1.8-4.5 4.3 1.1 6.1L12 16.9 '
            '6.6 19.8l1.1-6.1L3.2 9.4l6.1-.8z"/>',
    "telepathy": '<circle cx="12" cy="14" r="4.2"/><path d="M12 5.5V3"/>'
                 '<path d="M6.5 7.5L5 5"/><path d="M17.5 7.5L19 5"/>',
}

SVG_TMPL = (
    '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" '
    'width="{size}" height="{size}" fill="none" stroke="{color}" '
    'stroke-width="1.5" stroke-linecap="round" stroke-linejoin="round">'
    "{paths}</svg>"
)


def render_all(out_dir):
    """Rasterizuje caly rejestr do out_dir. Zwraca posortowana liste
    (relpath, bytes) — deterministyczna (stala kolejnosc, stale parametry)."""
    import cairosvg  # lokalny import: skrypt dev, nie bramka CI bez --check
    entries = []
    for name in sorted(ICON_PATHS):
        for variant in sorted(VARIANTS):
            svg = SVG_TMPL.format(size=SIZES[-1], color=VARIANTS[variant],
                                  paths=ICON_PATHS[name])
            for size in SIZES:
                png = cairosvg.svg2png(bytestring=svg.encode("utf-8"),
                                       output_width=size, output_height=size)
                rel = "%s-%s-%d.png" % (name, variant, size)
                entries.append((rel, png))
    entries.sort()
    for rel, png in entries:
        with open(os.path.join(out_dir, rel), "wb") as f:
            f.write(png)
    return entries


def main():
    if "--check" in sys.argv:
        with tempfile.TemporaryDirectory() as tmp:
            fresh = dict(render_all(tmp))
        stale = []
        for rel in sorted(os.listdir(OUT)):
            with open(os.path.join(OUT, rel), "rb") as f:
                if fresh.get(rel) != f.read():
                    stale.append(rel)
        missing = [r for r in fresh if not os.path.exists(os.path.join(OUT, r))]
        if stale or missing:
            raise SystemExit(
                "BLAD: ikony nieaktualne (stale: %d, braki: %d) — "
                "uruchom scripts/build_icons.py" % (len(stale), len(missing)))
        import hashlib
        want = "\n".join("%s  %s" % (hashlib.sha256(fresh[r]).hexdigest(), r)
                         for r in sorted(fresh)) + "\n"
        have = open(MANIFEST, encoding="utf-8").read() \
            if os.path.exists(MANIFEST) else ""
        if have != want:
            raise SystemExit(
                "BLAD: manifest icons.sha256 nieaktualny — "
                "uruchom scripts/build_icons.py")
        print("ikony OK: %d plikow + manifest, bajty identyczne" % len(fresh))
        return

    os.makedirs(OUT, exist_ok=True)
    entries = render_all(OUT)
    # Manifest sha256: bramka CI (check_icons.py) weryfikuje bajty PNG bez
    # cairosvg (brak w srodowisku CI); regenerowany przy kazdym renderze.
    import hashlib
    lines = ["%s  %s" % (hashlib.sha256(png).hexdigest(), rel)
             for rel, png in entries]
    with open(MANIFEST, "w", encoding="utf-8") as f:
        f.write("\n".join(lines) + "\n")
    print("ikony OK: wygenerowano %d plikow do %s (+ manifest)" % (len(entries), OUT))


if __name__ == "__main__":
    main()
