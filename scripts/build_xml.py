#!/usr/bin/env python3
"""Generator XML pakietu Mudleta ze źródeł src/ (decyzja 13, KONWENCJE.md §9).

Deterministyczny: stała kolejność sekcji i skryptów (sort), brak timestampów,
escape XML. Wersja PLUGIN_VERSION czytana z src/arkszept/version.lua,
stempel PLUGIN_BUILD z src/arkszept/build.lua — jedyne źródła prawdy.

Wynik: dist/arkadia_mudlet_arkszept.xml (artefakt, nie commitowany).
M0: bootstrap pusty + alias /arkszept (pasywny, aktywny od M3).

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

ALIAS_NAME = "arkszept_alias"
ALIAS_SCRIPT = ("if arkszept and arkszept.onAlias then\n"
                "  arkszept.onAlias()\n"
                "end")
# Wzorzec rodziny: per-litera wielkość, cienki dispatch (KONWENCJE.md §7).
ALIAS_REGEX = "^/" + "".join("[%s%s]" % (c.lower(), c.upper())
                             for c in "arkszept") + "$"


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


def meta_script(version, build):
    return ("-- Wygenerowano przez scripts/build_xml.py — nie edytować.\n"
            'local PLUGIN_VERSION = "%s"\n'
            'local PLUGIN_BUILD   = "%s"\n' % (version, build))


def collect_scripts():
    """src/arkszept/*.lua oraz src/arkszept/crypto_lua/*.lua.

    Kolejność sortowana (determinizm); podkatalogi jako itemy
    `<name>` z prefiksem `crypto_lua_`. M1: krypto ze spike'a
    trafia do paczki obok modułów głównych.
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
    if not names and not prefixed:
        raise SystemExit("BŁĄD: brak źródeł Lua w " + SRC)
    return [(os.path.splitext(f)[0], os.path.join(SRC, f)) for f in names] + prefixed


def render_xml(version, build):
    lines = ['<MudletPackage version="1.001">']
    lines.append("\t<AliasPackage>")
    lines.append('\t\t<Alias isActive="yes" isFolder="no">')
    lines.append("\t\t\t<name>%s</name>" % ALIAS_NAME)
    lines.append("\t\t\t<script>%s</script>" % esc(ALIAS_SCRIPT))
    lines.append("\t\t\t<command />")
    lines.append("\t\t\t<packageName />")
    lines.append("\t\t\t<regex>%s</regex>" % esc(ALIAS_REGEX))
    lines.append("\t\t</Alias>")
    lines.append("\t</AliasPackage>")
    lines.append("\t<ScriptPackage>")
    blocks = [("arkszept_meta", meta_script(version, build))]
    for name, path in collect_scripts():
        with open(path, encoding="utf-8", newline="") as f:
            body = f.read()
        blocks.append((name, body))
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
