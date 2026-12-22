#!/usr/bin/env python3
"""Generator XML pakietu Mudleta ze zrodel src/ (deterministyczny).

Wersja PLUGIN_VERSION z src/arkszept/version.lua, stempel PLUGIN_BUILD z
src/arkszept/build.lua. Moduly sa rejestrowane jako package.preload i
require'owane w jawnej kolejnosci zaleznosci przez zz_bootstrap.
"""
import os
import re
import xml.sax.saxutils

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SRC = os.path.join(ROOT, "src", "arkszept")
OUT_DIR = os.path.join(ROOT, "dist")
XML_NAME = "arkadia_mudlet_arkszept.xml"
PACKAGE = "arkadia_mudlet_arkszept"

BOOTSTRAP_ORDER = [
    "version", "updater", "transport", "gui_mudlet_io", "gui_bridge",
    "gui_store", "gui_marker", "gui_session", "shim",
]


def read_version():
    with open(os.path.join(SRC, "version.lua"), encoding="utf-8") as f:
        m = re.search(r'local ARKSZEPT_VERSION = "([^"]+)"', f.read())
    if not m:
        raise SystemExit("BLAD: brak ARKSZEPT_VERSION w src/arkszept/version.lua")
    return m.group(1)


def read_build():
    with open(os.path.join(SRC, "build.lua"), encoding="utf-8") as f:
        m = re.search(r'local ARKSZEPT_BUILD\s+= "([^"]+)"', f.read())
    if not m:
        raise SystemExit("BLAD: brak ARKSZEPT_BUILD w src/arkszept/build.lua")
    return m.group(1)


def esc(s):
    return xml.sax.saxutils.escape(s)


def meta_script(version, build):
    return ("-- Wygenerowano przez scripts/build_xml.py — nie edytowac.\n"
            'local PLUGIN_VERSION = "%s"\n'
            'local PLUGIN_BUILD   = "%s"\n' % (version, build))


def wrap_script(name, body, namespace=None):
    full = "%s.%s" % (namespace, name) if namespace else name
    return ('package.preload["arkszept.%s"] = function()\n%s\nend\n'
            % (full, body))


def bootstrap_script():
    lines = [
        "-- Wygenerowano przez scripts/build_xml.py — nie edytowac.",
        "-- Bootstrap ladowania modulow (package.preload + require).",
        "arkszept = arkszept or {}",
        "",
    ]
    for entry in BOOTSTRAP_ORDER:
        lines.append('package.loaded["arkszept.%s"] = nil' % entry)
        lines.append('local ok_%s, m_%s = pcall(require, "arkszept.%s")' % (entry, entry, entry))
        lines.append('if ok_%s then' % entry)
        lines.append('  arkszept["%s"] = m_%s' % (entry, entry))
        lines.append('else cecho("<red>ArkSzept: blad ladowania %s: " .. tostring(m_%s) .. "\\n") end' % (entry, entry))
        lines.append("")
    return "\n".join(lines)


def collect_scripts():
    names = sorted(f for f in os.listdir(SRC) if f.endswith(".lua"))
    items = [(os.path.splitext(f)[0], os.path.join(SRC, f)) for f in names]
    audio_dir = os.path.join(SRC, "audio")
    if os.path.isdir(audio_dir):
        for f in sorted(os.listdir(audio_dir)):
            if f.endswith(".lua") and not f.startswith("test"):
                items.append(("audio_" + os.path.splitext(f)[0], os.path.join(audio_dir, f)))
    if not items:
        raise SystemExit("BLAD: brak zrodel Lua w " + SRC)
    return items


def render_xml(version, build):
    lines = ['<MudletPackage version="1.001">']
    lines.append("\t<ScriptPackage>")
    blocks = [("arkszept_meta", meta_script(version, build))]
    for name, path in collect_scripts():
        with open(path, encoding="utf-8", newline="") as f:
            body = f.read()
        if name.startswith("audio_"):
            short = name[len("audio_"):]
            blocks.append((name, wrap_script(short, body, namespace="audio")))
        else:
            blocks.append((name, wrap_script(name, body)))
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
