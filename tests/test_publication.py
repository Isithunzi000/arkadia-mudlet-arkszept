"""Straznik gotosci publikacyjnej paczki Mudlet (unittest, stdlib).

Port koncepcji rp402/tests/test_publication.py (wtyczka www: opis
PluginInfo == plugin.json) na paczke Mudlet: opis config.lua
(widzi installer/mudlet-web) musi byc identyczny z opisem w README
(widza uzytkownicy GitHuba). Pilnuje tez, zeby README nie wracalo
do notatek wrazliwych, ze wersja jest zgodna z wydaniem
(KONWENCJE s5/s9), ze THIRD-PARTY-NOTICES jest spojny ze stanem
paczki (obecnie: brak komponentow — helper audio dopiero faza HA)
i ze artefakty release'owe maja stale nazwy (F3: tozsamosc paczki
na mudlet-web z nazwy pliku; nazwy z wersja zabronione).

Uruchomienie z repo root: python3 -m unittest discover -s tests -t . -v
"""
import hashlib
import io
import json
import os
import re
import tempfile
import unittest
import zipfile
from pathlib import Path
from tests.helper_fixtures import make_helpers

ROOT = Path(__file__).resolve().parents[1]


def read_build_mpackage():
    return (ROOT / "scripts" / "build_mpackage.py").read_text(encoding="utf-8")


def extract_const(src, name):
    m = re.search(name + r'\s*=\s*\(\s*\n((?:.|\n)*?)\n\)', src)
    if not m:
        m = re.search(name + r'\s*=\s*"((?:[^"\\]|\\.)*)"', src)
        if not m:
            raise AssertionError("brak stalej " + name + " w build_mpackage.py")
        return json.loads('"' + m.group(1) + '"')
    # konkatencja stringow w nawiasach: zbierz wszystkie literaly
    parts = re.findall(r'"((?:[^"\\]|\\.)*)"', m.group(1))
    return "".join(json.loads('"' + p + '"') for p in parts)


def build_zip():
    """Buduje paczke do katalogu tymczasowego (jak w rp: test buduje zip)."""
    import sys
    sys.path.insert(0, str(ROOT / "scripts"))
    import tempfile
    import build_mpackage
    tmp = Path(tempfile.mkdtemp(prefix="arkszept-pubtest-"))
    with tempfile.TemporaryDirectory() as helpers_tmp:
        helpers = make_helpers(Path(helpers_tmp) / "helpers")
        return build_mpackage.build_zip(tmp, helpers_dir=helpers)


class TestPublicationReady(unittest.TestCase):
    """Opis katalogowy: config.lua description (build_mpackage.py
    DESCRIPTION) == opis w README — to widzi installer/mudlet-web
    i uzytkownicy GitHuba; niespojnosc = dwa rozne opisy produktu."""

    @classmethod
    def setUpClass(cls):
        cls.desc = extract_const(read_build_mpackage(), "DESCRIPTION")

    def test_description_identical_in_both(self):
        readme = (ROOT / "README.md").read_text(encoding="utf-8")
        self.assertIn(self.desc, readme,
                      "README nie zawiera dokladnie opisu z config.lua "
                      "(DESCRIPTION w build_mpackage.py)")

    # Opis paczki Mudlet jest dwujezyczny (PL + EN) pod katalog mpackage;
    # klienci www i Dargoth zostaja z opisem PL. Stala zapisana w Pythonie,
    # zeby test nie czytal jej z tego samego zrodla co produkcja.
    EXPECTED_DESC = (
        "E2E szyfrowany komunikator: teksty, obrazki i wiadomości głosowe "
        "między sparowanymi graczami. Serwer gry widzi wyłącznie "
        "zaszyfrowane ramki (alias /arkszept). E2E encrypted messenger: "
        "text, images and voice messages between paired players. "
        "The game server sees only encrypted frames (alias /arkszept)."
    )

    def test_description_matches_family_manifests(self):
        # Nazwa metody zachowana dla kotwic; kontrakt paczki Mudlet to PL+EN.
        self.assertEqual(self.desc, self.EXPECTED_DESC,
                         "opis paczki Mudlet w build_mpackage.py != oczekiwany PL+EN")

    def test_mpackage_config_description_is_exact_bilingual_pl_en(self):
        self.assertEqual(len(self.EXPECTED_DESC), 301)
        self.assertNotIn('"', self.EXPECTED_DESC)
        self.assertNotIn("\n", self.EXPECTED_DESC)
        path, _, _ = build_zip()
        with zipfile.ZipFile(path) as zf:
            raw_cfg = zf.read("config.lua")
        # Odczyt pola przez prawdziwe Lua 5.1 (dofile pliku config.lua z paczki).
        import subprocess
        import shutil
        with tempfile.TemporaryDirectory() as tmp:
            cfg_path = Path(tmp) / "config.lua"
            cfg_path.write_bytes(raw_cfg)
            lua_path = Path(tmp) / "read_desc.lua"
            lua_path.write_text(
                'dofile(arg[1])\n'
                'io.write(description .. "\\n" .. tostring(title) .. "\\n" .. tostring(mpackage))\n',
                encoding="utf-8",
            )
            lua_bin = shutil.which("lua5.1") or shutil.which("lua")
            self.assertIsNotNone(lua_bin, "brak binarki lua/lua5.1 do sprawdzenia config.lua")
            out = subprocess.run([lua_bin, str(lua_path), str(cfg_path)],
                                 capture_output=True, text=True, timeout=15)
            self.assertEqual(out.returncode, 0, out.stderr)
            lines = out.stdout.splitlines()
            self.assertEqual(len(lines), 3, out.stdout[:200])
            self.assertEqual(lines[0], self.EXPECTED_DESC)
            self.assertEqual(lines[1], "ArkSzept")
            self.assertEqual(lines[2], "arkadia_mudlet_arkszept")

    def test_description_consistent_in_package_build_and_readme(self):
        with zipfile.ZipFile(build_zip()[0]) as zf:
            cfg = zf.read("config.lua").decode("utf-8")
        self.assertIn(f'description = "{self.EXPECTED_DESC}"\n', cfg)
        self.assertIn('title = "ArkSzept"\n', cfg)
        self.assertIn('author = "Isithunzi000"\n', cfg)
        self.assertIn('mpackage = "arkadia_mudlet_arkszept"\n', cfg)

        build_lua = (ROOT / "src" / "arkszept" / "build.lua").read_text(encoding="utf-8")
        self.assertIn(f'local ARKSZEPT_DESCRIPTION = "{self.EXPECTED_DESC}"', build_lua)

        readme = (ROOT / "README.md").read_text(encoding="utf-8")
        self.assertTrue(readme.startswith("# ArkSzept\n"), "README ma naglowek # ArkSzept jak www/dg")
        self.assertIn(f"\n> {self.EXPECTED_DESC}\n", readme,
                      "README ma blok cytatu z dokladnie opisem paczki")
        self.assertIn("oficjalny WWW, Dargoth lub Mudlet", readme,
                      "README opisuje zgodnosc klientow www, Dargoth i Mudlet")

    def test_readme_no_sensitive_notes(self):
        readme = (ROOT / "README.md").read_text(encoding="utf-8").lower()
        for bad in ("collaborator", "zalogowania", "github_pat", "token"):
            self.assertNotIn(bad, readme,
                             f"README zawiera notatke wrazliwa: {bad}")


class TestReleaseVersion(unittest.TestCase):
    """Wersja wydania: version.lua to jedyne zrodlo prawdy; generowany
    XML (PLUGIN_VERSION) i config.lua w paczce musza sie zgadzac; wersja
    == 1.2.0 (F10: release z pelnym VoS/IoS i natywnym E2E; fizyczne F9B
    pozostaje osobnym dowodem wlascicielskim)."""

    @classmethod
    def setUpClass(cls):
        src = (ROOT / "src" / "arkszept" / "version.lua").read_text(
            encoding="utf-8")
        m = re.search(r'local ARKSZEPT_VERSION = "([^"]+)"', src)
        assert m, "brak ARKSZEPT_VERSION w version.lua"
        cls.version = m.group(1)
        cls.mpackage_path, _, _ = build_zip()

    def test_version_identical_in_code_and_pkg(self):
        with zipfile.ZipFile(self.mpackage_path) as zf:
            cfg = zf.read("config.lua").decode("utf-8")
            names = set(zf.namelist())
        m = re.search(r'version = "([^"]+)"', cfg)
        self.assertIsNotNone(m, "config.lua bez wersji")
        self.assertEqual(m.group(1), self.version,
                         "config.lua w paczce != version.lua")
        xml_name = "arkadia_mudlet_arkszept.xml"
        self.assertIn(xml_name, names, "paczka bez wlasnego XML")
        with zipfile.ZipFile(self.mpackage_path) as zf:
            xml = zf.read(xml_name).decode("utf-8")
        self.assertIn('local PLUGIN_VERSION = "%s"' % self.version, xml,
                      "PLUGIN_VERSION w XML != version.lua")

    def test_version_is_release(self):
        self.assertEqual(self.version, "1.10.13")

    def test_uninstall_guard_matches_mpackage_name(self):
        path, _, _ = build_zip()
        with zipfile.ZipFile(path) as zf:
            raw_cfg = zf.read("config.lua").decode("utf-8")
        m = re.search(r'(?m)^mpackage\s*=\s*"([^"]+)"', raw_cfg)
        self.assertIsNotNone(m, "brak mpackage w config.lua paczki")
        pkg_name = m.group(1)
        self.assertEqual(pkg_name, "arkadia_mudlet_arkszept")
        for rel in ("src/arkszept/transport.lua", "src/arkszept/shim.lua"):
            lua_src = (ROOT / rel).read_text(encoding="utf-8")
            self.assertIn('local PACKAGE_NAME = "%s"' % pkg_name, lua_src,
                          rel + " musi miec PACKAGE_NAME zgodne z mpackage")
            self.assertIn("if name ~= PACKAGE_NAME then return end", lua_src,
                          rel + " musi ignorowac uninstall innych paczek")

    def test_release_notes_and_weryfikacje_match_version_and_sha(self):
        import hashlib
        ver = self.version
        rel = (ROOT / "docs" / "RELEASES.md").read_text(encoding="utf-8")
        m = re.search(r"(?ms)^## v" + re.escape(ver) + r"\n(.*?)(?=^## |\Z)", rel)
        self.assertIsNotNone(m, "brak sekcji ## v" + ver + " w docs/RELEASES.md")
        body = m.group(1)
        import tempfile
        import sys
        sys.path.insert(0, str(ROOT / "scripts"))
        import build_mpackage
        with tempfile.TemporaryDirectory() as tmp:
            prod_zip, _, _ = build_mpackage.build_zip(tmp)
            want_sha = hashlib.sha256(Path(prod_zip).read_bytes()).hexdigest()
        self.assertIn("SHA-256: " + want_sha, body,
                      "SHA-256 w notatkach wydań nie zgadza sie z paczka")
        wer = (ROOT / "docs" / "WERYFIKACJE.md").read_text(encoding="utf-8")
        self.assertIn("## Weryfikacja wydania " + ver + " ", wer,
                      "brak wpisu weryfikacji wydania w docs/WERYFIKACJE.md")


class TestUpdaterStaticMetadataContract(unittest.TestCase):
    def test_workflow_publishes_latest_json_asset(self):
        yml = (ROOT / ".github" / "workflows" / "release.yml").read_text(encoding="utf-8")
        self.assertIn("latest.json", yml, "workflow wydania nie tworzy pliku latest.json")
        self.assertIn('"tag_name"', yml, "latest.json zawiera pole tag_name")
        upload_lines = [ln for ln in yml.splitlines() if "gh release upload" in ln or "gh release create" in ln]
        self.assertTrue(upload_lines, "brak komend publikacji release")
        self.assertTrue(all("dist/latest.json" in ln for ln in upload_lines),
                        "kazda komenda publikacji wysyla dist/latest.json")

    def test_conventions_section7_documents_static_metadata_url(self):
        doc = (ROOT / "docs" / "KONWENCJE.md").read_text(encoding="utf-8")
        start = doc.index("## 7. Aktualizator")
        nxt = doc.find("\n## ", start + 3)
        end = nxt if nxt != -1 else len(doc)
        sec = doc[start:end]
        self.assertIn("releases/latest/download/latest.json", sec)
        api_lines = [ln for ln in sec.splitlines() if ln.startswith("UPDATE_API_URL")]
        self.assertEqual(len(api_lines), 1)
        self.assertNotIn("api.github.com", api_lines[0])


class TestGuiAssets(unittest.TestCase):
    """Fala B: strona webview mostka GUI w paczce. Mudlet wypakowuje
    wpisy zipa do katalogu profilu; spin serwuje je helperem z --ui."""

    @classmethod
    def setUpClass(cls):
        cls.mpackage_path, _, _ = build_zip()

    def test_gui_tree_in_package(self):
        with zipfile.ZipFile(self.mpackage_path) as zf:
            names = set(zf.namelist())
        self.assertIn("gui/index.html", names, "paczka bez strony webview")
        self.assertIn("gui/mudlet_main.js", names,
                      "paczka bez adaptera hosta webview")
        self.assertIn("gui/ui/arkszept_logic.js", names,
                      "paczka bez zbytu UI www")
        self.assertIn("gui/ui/wire.js", names, "paczka bez silnika wire UI")
        self.assertIn("gui/ui/manifest.json", names,
                      "paczka bez manifestu UI")
        self.assertIn("gui/ui/sentlog.js", names,
                      "paczka bez modulu dziennika ramek")

    def test_gui_tree_matches_working_copy(self):
        with zipfile.ZipFile(self.mpackage_path) as zf:
            zipped = {name: zf.read(name) for name in zf.namelist()
                      if name.startswith("gui/")}
        disk = {}
        for dirpath, dirnames, filenames in os.walk(
                os.path.join(ROOT, "gui")):
            dirnames[:] = sorted(dirnames)
            for fname in sorted(filenames):
                path = os.path.join(dirpath, fname)
                rel = os.path.relpath(path, ROOT).replace(os.sep, "/")
                with open(path, "rb") as f:
                    disk[rel] = f.read()
        self.assertEqual(sorted(zipped), sorted(disk),
                         "zawartosc gui/ w paczce != drzewo robocze")
        for rel, data in disk.items():
            self.assertEqual(zipped[rel], data,
                             "bajty niezgodne z drzewem roboczym: " + rel)


class TestThirdPartyNotices(unittest.TestCase):
    """Spojnosc THIRD-PARTY-NOTICES ze stanem paczki. Obecnie helper
    audio jest w fazie HA (M9) — notices deklaruje brak komponentow;
    gdy HA2 dolozy codec2/libopus do paczki, ten test wymusi wpisy
    i obecnosc notices w zipie (jak w rp402)."""

    def setUp(self):
        self.notices = (ROOT / "THIRD-PARTY-NOTICES.md").read_text(
            encoding="utf-8")
        self.mpackage_path, _, _ = build_zip()

    def test_notices_state_consistent_with_zip(self):
        with zipfile.ZipFile(self.mpackage_path) as zf:
            names = zf.namelist()
        audio_bins = [n for n in names
                      if n.endswith((".wasm", ".c2", ".opus", ".webm"))
                      or "/audio/" in n]
        declares = re.findall(
            r"^- `([^`]+)`", self.notices, flags=re.MULTILINE)
        if audio_bins:
            self.assertIn("THIRD-PARTY-NOTICES.md", names,
                          "paczka z binariami audio bez notices w zipie")
            for frag in ("Codec2", "libopus"):
                self.assertIn(frag, self.notices,
                              f"notices: brak '{frag}' mimo binariow")
        else:
            self.assertFalse(any("codec2" in d.lower() or "opus" in d.lower()
                                 for d in declares),
                             "notices deklaruje komponenty, ktorych nie ma "
                             "w paczce (spojnosc: HA2 ma uzupelnic oba)")

    def test_no_third_party_binaries_sneaked_in(self):
        with zipfile.ZipFile(self.mpackage_path) as zf:
            names = zf.namelist()
        for n in names:
            self.assertFalse(n.endswith(".wasm"),
                             f"paczka zawiera binaria WASM: {n}")
        self.assertNotIn("vendor/rp", "\n".join(names),
                         "piny testowe ground truth w paczce")
        self.assertNotIn("vendor/www", "\n".join(names),
                         "silnik normy w paczce")


class TestReleaseAssetsContract(unittest.TestCase):
    """F3: tozsamosc paczki na mudlet-web z nazwy pliku — stale nazwy
    artefaktow, nazwy z wersja zabronione (KONWENCJE s2/s9)."""

    def test_fixed_package_names(self):
        src = read_build_mpackage()
        pkg = re.search(r'PACKAGE = "([^"]+)"', src).group(1)
        self.assertEqual(pkg, "arkadia_mudlet_arkszept")
        bad = re.findall(r'"[^"]*\d+_\d+_\d+[^"]*"', src)
        self.assertEqual(bad, [], f"nazwy z wersja w buildzie: {bad}")
        ver = re.search(r'local ARKSZEPT_VERSION = "([^"]+)"',
                        (ROOT / "src" / "arkszept" / "version.lua")
                        .read_text(encoding="utf-8")).group(1)
        self.assertNotIn(ver.replace(".", "_"), pkg,
                         "wersja w nazwie pakietu (F3: stale nazwy)")

    def test_double_build_deterministic(self):
        p1, _, d1 = build_zip()
        p2, _, d2 = build_zip()
        self.assertEqual(d1, d2,
                         "build niedeterministyczny (dwukrotny build w teście)")


if __name__ == "__main__":
    unittest.main()
