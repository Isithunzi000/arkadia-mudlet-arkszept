#!/usr/bin/env python3
"""M8d — straznik ladowania modulow z wygenerowanego XML (red->green).

Kontekst (WERYFIKACJE §28, test E2E na prawdziwym AppImage 5.0.1):
moduly logic/ui/wiring robia pcall(require, "arkszept.wire") na poziomie
chunka. W harnessie dziala (package.preload z plikow), ale w prawdziwym
Mudlecie moduly sa INLINE w XML — require nie znajduje plikow, a kolejnosc
alfabetyczna itemow (ui PRZED wire) domyka porazke: moduly laduja sie jako
{_error = ...} i cala logika szeptow nie zyje (alias dziala, bo transport
nie ma load-time require).

Kontrakt naprawy (build_xml.py):
1. kazdy item modulu rejestruje package.preload["arkszept.<nazwa>"]
   (chunk NIE wykonuje sie przy rejestracji);
2. ostatni item "zz_bootstrap" czysci package.loaded i require'uje moduly
   we wlasnej kolejnosci zaleznosci, publikujac wyniki do _G.arkszept.*;
3. dowod behawioralny: wykonanie wszystkich chunkow z XML w kolejnosci
   dokumentu (jak Mudlet) pod lua5.1 ze shimami daje moduly bez _error.

Runner: python3 -m unittest discover -s tests -t . (tez CI).
"""
import os
import shutil
import subprocess
import sys
import tempfile
import unittest
import xml.etree.ElementTree as ET

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
DIST_XML = os.path.join(ROOT, "dist", "arkadia_mudlet_arkszept.xml")

LUA_RUNNER = r'''
-- Behawioralny test ladowania XML (M8d): wykonuje chunki skryptow
-- w kolejnosci dokumentu (jak compileAll Mudleta) i sprawdza, ze
-- po zaladowaniu wszystkich modulow zadne _error nie zostalo.
local HOME = "/tmp/arkszept-xml-mod-test"
os.execute("rm -rf " .. HOME)
os.execute("mkdir -p " .. HOME)

-- shimy minimalnego API Mudleta (analog tests/lua/test_updater.lua)
_G.getMudletHomeDir = function() return HOME end
_G.registerAnonymousEventHandler = function(ev, fn)
  _G.__H = _G.__H or {}
  _G.__H[ev] = _G.__H[ev] or {}
  table.insert(_G.__H[ev], fn)
  return #_G.__H[ev]
end
_G.killAnonymousEventHandler = function() end
_G.tempTimer = function(_, fn) return 0 end
_G.exists = function() return 1 end
_G.cecho = function() end
_G.permAlias = function() return 1 end
_G.killAlias = function() end
_G.send = function() end

local scripts = assert(loadfile(arg[1]), "brak pliku skryptow")()
local errors = {}
for _, s in ipairs(scripts) do
  local chunk, cerr = loadstring(s.body, "item:" .. s.name)
  if not chunk then
    errors[#errors + 1] = s.name .. ": SYNTAX: " .. tostring(cerr)
  else
    local ok, rerr = pcall(chunk)
    if not ok then
      errors[#errors + 1] = s.name .. ": RUNTIME: " .. tostring(rerr)
    end
  end
end

local a = rawget(_G, "arkszept") or {}
local bad = {}
-- obecnosc zaladowanych modulow (nie tylko brak _error): nil oznacza,
-- ze bootstrap nie opublikowal modulu (require nie trafil w preload)
for _, m in ipairs({"version", "updater", "transport", "gui_mudlet_io",
                    "gui_bridge", "gui_store", "gui_marker", "gui_session", "shim"}) do
  if a[m] == nil then bad[#bad + 1] = m .. ":BRAK" end
end
for _, m in ipairs({"updater", "transport", "gui_mudlet_io", "gui_bridge",
                    "gui_store", "gui_marker", "gui_session", "shim"}) do
  local t = a[m]
  if t == nil then
    bad[#bad + 1] = m .. ":NIL"
  elseif type(t) == "table" and t._error then
    bad[#bad + 1] = m .. ":" .. tostring(t._error)
  end
end
if a.gui_session and a.gui_session.spin and a.gui_session.spin() ~= nil then
  bad[#bad + 1] = "shim uruchomil sesje bez permRegexTrigger"
end

print("LOAD_ERRORS=" .. #errors)
for _, e in ipairs(errors) do print("  " .. e) end
print("MODULE_ERRORS=" .. #bad)
for _, e in ipairs(bad) do print("  " .. e) end
print("WERSJA=" .. tostring(a.version))
print("ONALIAS=" .. type(a.onAlias))
print("SHIM_ATTACH=" .. type(a.shim and a.shim.attachDefault))
os.exit((#errors == 0 and #bad == 0) and 0 or 1)
'''


def extract_scripts(path):
    """Zwraca liste (name, body) skryptow z XML w kolejnosci dokumentu."""
    tree = ET.parse(path)
    out = []
    for script in tree.iter("Script"):
        name_el = script.find("name")
        body_el = script.find("script")
        if name_el is not None and body_el is not None:
            out.append((name_el.text or "", body_el.text or ""))
    return out


def ensure_dist():
    subprocess.run(
        [sys.executable, os.path.join(ROOT, "scripts", "build_xml.py")],
        cwd=ROOT, check=True, capture_output=True,
    )


class TestXmlLoadContract(unittest.TestCase):
    scripts = None

    @classmethod
    def setUpClass(cls):
        ensure_dist()
        cls.scripts = extract_scripts(DIST_XML)

    def test_moduly_rejestruja_preload(self):
        """Kazdy item modulu (poza meta i bootstrap) MUSI rejestrowac
        package.preload zamiast wykonywac chunk natychmiast."""
        registered = 0
        for name, body in self.scripts:
            if name in ("arkszept_meta", "zz_bootstrap"):
                continue
            self.assertIn(
                'package.preload["arkszept.', body,
                "item %s nie rejestruje package.preload (natychmiastowe "
                "wykonanie chunka lami zaleznosci w prawdziwym Mudlecie)" % name,
            )
            registered += 1
        self.assertEqual(registered, 13, "oczekiwana liczba modulow runtime")

    def test_bootstrap_jako_ostatni_item(self):
        """Ostatni item to zz_bootstrap require'ujacy moduly."""
        self.assertEqual(len(self.scripts), 15)
        last_name, last_body = self.scripts[-1]
        self.assertEqual(last_name, "zz_bootstrap")
        self.assertIn('require', last_body)
        self.assertIn('"arkszept.shim"', last_body)
        self.assertIn('"arkszept.transport"', last_body)
        self.assertLess(last_body.index('require, "arkszept.transport"'),
                        last_body.index('require, "arkszept.shim"'))
        for legacy in ("wiring", "logic", "ui", "host"):
            self.assertNotIn('require, "arkszept.' + legacy + '"', last_body)
        self.assertIn("package.loaded", last_body,
                      "bootstrap musi czyscic package.loaded (reinstall)")

    def test_behawioralnie_brak_error_w_modulach(self):
        """Dowod pod lua5.1: wykonanie chunkow z XML jak Mudlet daje
        moduly bez _error (RED: logic/ui/wiring z _error)."""
        lua = shutil.which("lua5.1") or shutil.which("lua")
        if not lua:
            self.skipTest("brak binarki lua5.1")
        scripts_lua = []
        with tempfile.NamedTemporaryFile(
                "w", suffix=".lua", delete=False, encoding="utf-8") as f:
            f.write("return {\n")
            for name, body in self.scripts:
                f.write("  {name=%s, body=%s},\n" % (
                    _lua_str(name), _lua_str(body)))
            f.write("}\n")
            scripts_lua.append(f.name)
        runner = None
        try:
            with tempfile.NamedTemporaryFile(
                    "w", suffix=".lua", delete=False, encoding="utf-8") as f:
                f.write(LUA_RUNNER)
                runner = f.name
            proc = subprocess.run(
                [lua, runner, scripts_lua[0]],
                capture_output=True, text=True, timeout=120,
            )
            out = proc.stdout + proc.stderr
            self.assertEqual(
                proc.returncode, 0,
                "ladowanie XML pod lua5.1 nie przechodzi:\n" + out,
            )
            self.assertIn("MODULE_ERRORS=0", out)
            self.assertIn("LOAD_ERRORS=0", out)
            self.assertIn("ONALIAS=function", out)
            self.assertIn("SHIM_ATTACH=function", out)
        finally:
            for p in (scripts_lua[0], runner):
                if p:
                    os.unlink(p)


def _lua_str(s):
    return "[%s[" % ("=" * 8) + "\n" + s + "\n" + "]" + "=" * 8 + "]"


if __name__ == "__main__":
    unittest.main()
