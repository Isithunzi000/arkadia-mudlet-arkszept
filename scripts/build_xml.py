#!/usr/bin/env python3
"""Generator XML pakietu Mudleta ze źródeł src/ (decyzja 13, KONWENCJE.md §9).

Deterministyczny: stała kolejność sekcji i skryptów (sort), brak timestampów,
escape XML. Wersja PLUGIN_VERSION czytana z src/arkszept/version.lua,
stempel PLUGIN_BUILD z src/arkszept/build.lua — jedyne źródła prawdy.

Wynik: dist/arkadia_mudlet_arkszept.xml (artefakt, nie commitowany).

M8d (WERYFIKACJE §28–29): moduły NIE wykonują się przy rejestracji itemu —
każdy item ustawia package.preload["arkszept.<nazwa>"]. Ostatni item
`zz_bootstrap` czyści package.loaded (reinstall tej samej paczki w sesji
przez updater nie może zwrócić starego cache require) i require'uje moduły
w jawnej kolejności zależności, publikując wyniki z powrotem do
_G.arkszept.* (w tym arkszept.crypto.<nazwa>). Dzięki temu load-time
`pcall(require, "arkszept.wire")` w logic/ui/wiring działa w prawdziwym
Mudlecie, gdzie moduły są inline w XML i pliki nie istnieją na dysku.

Użycie: python3 scripts/build_xml.py
"""
import os
import re
import xml.sax.saxutils

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SRC = os.path.join(ROOT, "src", "arkszept")
OUT_DIR = os.path.join(ROOT, "dist")
XML_NAME = "arkadia_mudlet_arkszept.xml"
PACKAGE = "arkadia_mudlet_arkszept"

# Kolejność ładowania modułów w bootstrapie (jawne zależności, M8d).
# Krypto pierwsza (proxy LAZY rozwiązuje wzajemne odwołania sha256/hmac),
# wiring na końcu — entry point, sam require'uje resztę przez swoje
# load-time pcall-e, które teraz trafiają w package.preload.
BOOTSTRAP_ORDER = [
    "crypto.sha256", "crypto.hmac", "crypto.hkdf", "crypto.x25519",
    "crypto.aes_gcm",
    "version", "base32", "utf8", "caps", "emoji", "gmcp_objects",
    "ios", "storage", "timers", "wire", "vos", "webm",
    "audio.loader", "audio.process", "audio.runtime", "transport",
    "wav", "vos_io", "vos_controller", "vos_receiver",
    "ios_io", "ios_preview", "ios_receiver", "logic", "ui", "host", "updater", "wiring",
]


def read_version():
    with open(os.path.join(SRC, "version.lua"), encoding="utf-8") as f:
        m = re.search(r'local ARKSZEPT_VERSION = "([^"]+)"', f.read())
    if not m:
        raise SystemExit("BŁĄD: brak ARKSZEPT_VERSION w src/arkszept/version.lua")
    return m.group(1)


def read_build():
    with open(os.path.join(SRC, "build.lua"), encoding="utf-8") as f:
        m = re.search(r'local ARKSZEPT_BUILD\s+= "([^"]+)"', f.read())
    if not m:
        raise SystemExit("BŁĄD: brak ARKSZEPT_BUILD w src/arkszept/build.lua")
    return m.group(1)


def esc(s):
    return xml.sax.saxutils.escape(s)


PROXY_SCRIPT = (
    "-- Proxy LAZY dla spike'owych globali (M2a): hmac.lua czyta\n"
    "-- SHA256_MODULE, hkdf.lua czyta HMAC_MODULE -- w czasie wywolania,\n"
    "-- nie ladunku; metatablica przelicza odwolanie na arkszept.crypto.*,\n"
    "-- wiec kolejnosc itemow XML (hkdf przed hmac) przestaje bolec.\n"
    "SHA256_MODULE = setmetatable({}, { __index = function(_, k)\n"
    "  return arkszept.crypto.sha256[k]\n"
    "end })\n"
    "HMAC_MODULE = setmetatable({}, { __index = function(_, k)\n"
    "  return arkszept.crypto.hmac[k]\n"
    "end })\n"
)


def meta_script(version, build):
    return ("-- Wygenerowano przez scripts/build_xml.py — nie edytować.\n"
            'local PLUGIN_VERSION = "%s"\n'
            'local PLUGIN_BUILD   = "%s"\n' % (version, build)
            + PROXY_SCRIPT)


def wrap_script(name, body, namespace=None):
    """Rejestruje moduł jako package.preload (M8d) — chunk NIE wykonuje się
    przy ładowaniu itemu, więc load-time pcall(require, ...) w zależnych
    modułach trafia w preload, a kolejność alfabetyczna itemów XML przestaje
    decydować. Wykonanie dopiero z bootstrapa (zz_bootstrap). Moduły
    zagnieżdżone trafiają do wskazanej przestrzeni arkszept.*."""
    full = "%s.%s" % (namespace, name) if namespace else name
    return ('package.preload["arkszept.%s"] = function()\n%s\nend\n'
            % (full, body))


def bootstrap_script():
    """Ostatni item XML: czyści cache require i ładuje moduły w kolejności
    zależności, publikując wyniki do _G.arkszept.* (w tym
    arkszept.crypto.<nazwa>). Bez czyszczenia package.loaded reinstall tej
    samej paczki w sesji zwróciłby stary cache."""
    lines = [
        "-- Wygenerowano przez scripts/build_xml.py — nie edytować.",
        "-- M8d: bootstrap ładowania modułów (package.preload + require).",
        "arkszept = arkszept or {}",
        "arkszept.crypto = arkszept.crypto or {}",
        "arkszept.audio = arkszept.audio or {}",
        "",
    ]
    for entry in BOOTSTRAP_ORDER:
        short = entry.split(".", 1)[1] if "." in entry else entry
        lines.append('package.loaded["arkszept.%s"] = nil' % entry)
        lines.append(
            'local ok_%s, m_%s = pcall(require, "arkszept.%s")' % (
                short, short, entry))
        lines.append(
            'if ok_%s then' % short)
        if entry.startswith("crypto."):
            lines.append('  arkszept.crypto["%s"] = m_%s' % (short, short))
        elif entry.startswith("audio."):
            lines.append('  arkszept.audio["%s"] = m_%s' % (short, short))
        else:
            lines.append('  arkszept["%s"] = m_%s' % (short, short))
        lines.append(
            'else cecho("<red>ArkSzept: blad ladowania %s: " '
            '.. tostring(m_%s) .. "\\n") end' % (entry, short))
        lines.append("")
    return "\n".join(lines)


def collect_scripts():
    """Moduły główne oraz zagnieżdżone crypto_lua/ i audio/.

    Kolejność sortowana jest deterministyczna. Prefiks nazwy itemu XML
    zachowuje płaski format Mudleta, a wrap_script odtwarza właściwą nazwę
    require: arkszept.crypto.* albo arkszept.audio.*.
    """
    names = sorted(f for f in os.listdir(SRC) if f.endswith(".lua"))
    sub = os.path.join(SRC, "crypto_lua")
    prefixed = []
    if os.path.isdir(sub):
        # test*.lua ze spike'a to harness weryfikacyjny, nie kod paczki
        prefixed = sorted(
            ("crypto_lua_" + os.path.splitext(f)[0], os.path.join(sub, f))
            for f in os.listdir(sub)
            if f.endswith(".lua") and not f.startswith("test")
        )
    audio_dir = os.path.join(SRC, "audio")
    audio = []
    if os.path.isdir(audio_dir):
        audio = sorted(
            ("audio_" + os.path.splitext(f)[0], os.path.join(audio_dir, f))
            for f in os.listdir(audio_dir)
            if f.endswith(".lua") and not f.startswith("test")
        )
    if not names and not prefixed and not audio:
        raise SystemExit("BŁĄD: brak źródeł Lua w " + SRC)
    return ([(os.path.splitext(f)[0], os.path.join(SRC, f)) for f in names]
            + prefixed + audio)


def render_xml(version, build):
    lines = ['<MudletPackage version="1.001">']
    lines.append("\t<ScriptPackage>")
    blocks = [("arkszept_meta", meta_script(version, build))]
    for name, path in collect_scripts():
        with open(path, encoding="utf-8", newline="") as f:
            body = f.read()
        is_crypto = name.startswith("crypto_lua_")
        is_audio = name.startswith("audio_")
        if is_crypto:
            short = name[len("crypto_lua_"):]
        elif is_audio:
            short = name[len("audio_"):]
        else:
            short = name
        namespace = "crypto" if is_crypto else ("audio" if is_audio else None)
        blocks.append((name, wrap_script(short, body, namespace=namespace)))
    blocks.append(("zz_bootstrap", bootstrap_script()))
    for sname, body in blocks:
        lines.append('\t\t<Script isActive="yes" isFolder="no">')
        lines.append("\t\t\t<name>%s</name>" % sname)
        lines.append("\t\t\t<eventHandlerList />")
        lines.append("\t\t\t<script>%s</script>" % esc(body))
        lines.append("\t\t</Script>")
    lines.append("\t</ScriptPackage>")
    lines.append("</MudletPackage>")
    return "\n".join(lines) + "\n"


def build(out_dir=None):
    version = read_version()
    build_date = read_build()
    out = out_dir or os.path.join(OUT_DIR)
    os.makedirs(out, exist_ok=True)
    path = os.path.join(out, XML_NAME)
    with open(path, "w", encoding="utf-8", newline="\n") as f:
        f.write(render_xml(version, build_date))
    return path


def main():
    path = build()
    print("XML OK: " + path)


if __name__ == "__main__":
    main()
