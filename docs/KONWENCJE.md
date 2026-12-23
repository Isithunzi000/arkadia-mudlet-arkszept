# KONWENCJE — budowa i publikacja pluginów Mudlet (rodzina repo ownera)

Data analizy: 2026-10-04. Źródła (odczytane z repo @ HEAD):
`arkadia-mudlet-pasek_czas`, `arkadia-mudlet-calendar_imperium`,
`arkadia-mudlet-calendar_ishtar`, `arkadia-mudlet-truwer` (1.0.12),
`arkadia-mudlet-treningi`, `arkadia-mpackage`, `arkadia-package-publish`.

ArkSzept-port **przestrzega tych konwencji w całości** — odchylenia
wymagają decyzji ownera i wpisu w tej tabeli.

## 1. Układ repo (jednolity we wszystkich pięciu)

```
<repo>/
  <nazwa_pakietu>.xml      # JEDYNE źródło kodu pakietu (Mudlet XML)
  README.md                # instalacja, komendy, aktualizacje, licencja
  LICENSE
  scripts/
    build_mpackage.py      # deterministyczny zip + config.lua
    stamp_build_date.py    # stempel PLUGIN_BUILD (DD-MM-YYYY)
    validate_xml.py        # bramka well-formedness (expat)
  .github/workflows/
    validate.yml           # XML gate na każdy push/PR
    release.yml            # tag v* → release z assetami
```

## 2. build_mpackage.py — kontrakt builda

- **Wersja = `local PLUGIN_VERSION = "X.Y.Z"` w XML** (regex jest
  jedynym źródłem prawdy; mismatch z tagiem = exit 1 w release.yml).
- `config.lua` generowane: `mpackage`, `author = "Isithunzi000"`,
  `title`, `description` (obowiązkowy, po polsku+angielsku, wzmiana
  „Wtyczka do gry Arkadia MUD (arkadia.rpg.pl)"), `version`.
  **Bez pola `created`** (determinizm; `created` dokleja dopiero sync
  do packages.mudlet.org, sekcja 6).
- Zip: wpisy **sortowane**, `date_time=(1980,1,1,0,0,0)` sztywne,
  `external_attr` stałe, `ZIP_DEFLATED`. Dwukrotny build = identyczny
  SHA-256 (twarda bramka w release.yml).
- Artefakty w `dist/`: `<pakiet>.mpackage` + `<pakiet>.xml`, oba o
  **stałych nazwach == nazwa pakietu** (F3: tożsamość paczki na
  mudlet-web bierze się z nazwy pliku; nazwy z wersją zabraniane).
- Build waliduje XML przed zipem (import `validate_xml_bytes`).

## 3. stamp_build_date.py — stempel builda

- Nadpisuje `local PLUGIN_BUILD   = "DD-MM-YYYY"` w XML **dokładnie
  jedno trafienie** (0 lub 2 = exit 1).
- Odpalany PRZED tagiem; re-run tego samego dnia = no-op
  (idempotentność). Zip pozostaje zgodny ze źródłem bajtowo.

## 4. validate_xml.py — bramka XML

- `xml.dom.minidom` / expat; błąd → linia+kolumna, exit 1.
- Wywołania: `validate.yml` (push/PR), `release.yml` (przed buildem),
  `build_mpackage.py` (przed zipem).

## 5. release.yml — przepłył wydania

1. Trigger: push tag `v*` (lub ręcznie; wtedy tag z `git describe`).
2. **Guard: tag (bez v) == PLUGIN_VERSION w XML** — mismatch = exit 1.
3. Walidacja XML.
4. **Bramka determinizmu: build 2×, identyczny SHA-256** mpackage.
5. Release przez `gh`: istniejący release → `gh release upload
   --clobber` (idempotentny re-run); nowy → `gh release create` z
   assetami `.mpackage` + `.xml`, **tytuł opisowy z tagiem**
   (wzór pasek: `--title "Pasek kalendarza $TAG"`).
- `actions/checkout@11bd7190…` (sha-pinned v4.2.2, zweryfikowany
  `git ls-remote`) — pin sha we workflow.

## 6. Publikacja na packages.mudlet.org (repo `arkadia-mpackage`)

- **Trusted publishing OIDC** z GitHub Actions — zero tokenów w repo.
- Workflow `sync-publish.yml` ręczny (Actions → Run workflow;
  opcjonalny input `package` = jeden pakiet).
- `sources.json`: wpis per pakiet
  `{mpackage, source_repo, asset, created}` — **dla ArkSzept trzeba
  dodać wpis** (decyzja ownera przy M8; `created` = stała data ISO,
  walidowana regexem).
- `state.json`: stan etapów per pakiet — run bez nowych wersji = no-op,
  przerwany run wznawia się od ostatniego kroku (idempotentność).
- Wariant publikowany = asset źródłowy **z doklejonym `created` w
  `config.lua`; reszta wpisów bajtowo identyczna** (twarda bramka w
  `sync.py` + `tests/test_sync.py`).
- Repo `arkadia-package-publish` (katalog Dargoth) to osobny kanał —
  dla Mudleta NIE dotyczy.

## 7. Aktualizator w pluginie (kontrakt 1:1 ze źródeł truwera 1.0.12)

Stałe w XML (module-scoped):

```lua
UPDATE_REPO        = "<repo>"            -- np. "arkadia-mudlet-truwer"
UPDATE_PKG_NAME    = "<pakiet>"          -- np. "truwer"
UPDATE_CMD         = "/<pakiet> aktualizuj"
UPDATE_THROTTLE_SEC = 8 * 3600
UPDATE_API_URL     = "https://github.com/Isithunzi000/" .. UPDATE_REPO .. "/releases/latest/download/latest.json"
UPDATE_CACHE_PATH  = getMudletHomeDir() .. "/<pakiet>_update_cache.lua"
```

Przepływ:
1. **Start klienta**: cichy check (throttle 8 h, cache w profilu) →
   jeśli nowsza wersja: **powiadomienie wyłącznie** (nikt nic nie
   instaluje bez gracza — zgodne z regulaminem i zasadami ownera).
   Metadane (`{"tag_name": "vX.Y.Z"}`) są publikowane jako statyczny asset
   `latest.json` każdego wydania — bez zapytań do `api.github.com` (brak
   limitu 60 zapytań na godzinę dla zapytań anonimowych).
2. **`<pkg> aktualizuj`** (alias w XML): ręczny check → pobranie
   `https://github.com/Isithunzi000/<repo>/releases/download/v<ver>/<pakiet>.mpackage`
   przez `downloadFile(pkgPath, url)` do `getMudletHomeDir()`,
   handler `sysDownloadDone` (rejestrowany przez
   `registerAnonymousEventHandler`, zdejmowany po użyciu).
3. **`verifyPkg(path)`** przed instalacją: magia `PK\x03\x04` na
   początku, rekord centralny `PK\x05\x06` w ostatnich 64 KiB, oraz
   obecność własnego XML w bajtach (`UPDATE_OWN_XML` — marker
   pakietu). Fail = usuń pobrany plik + komunikat.
4. Instalacja: `uninstallPackage(UPDATE_PKG_NAME)` + sprzątanie
   `legacyPkgs()` (historyczne nazwy paczek z mudlet-web) →
   `tempTimer(1, …)` → `installPackage(path)` → `os.remove(path)` →
   komunikat „Zaktualizowano do wersji X. Zrestartuj Mudleta".
5. `mudletOlderThan(4, 6)` = aktualizator niedostępny (komunikat).

Aliasy w XML — wzorzec rodziny (per-litera wielkość, cienki dispatch):

```xml
<regex>^/[Tt][Rr][Uu][Ww][Ee][Rr]$</regex>
<script>if truwer and truwer.onAlias then truwer.onAlias() end</script>
```

Wersjonowanie w module: `local PLUGIN_VERSION = "…"` +
`local PLUGIN_BUILD   = "…"` (dwa spacje przed `=` — wzorzec
stempla!), `mod.version`, `mod.build`, `mod.banner()`.

## 8. Punkty wstrzykiwania determinizmu (zgodność z rp/harness)

Truwer XML używa tego samego wzorca co rp: `core._now`,
`core._random`, `core._armTimer` (domyślnie `tempTimer`),
`core._clearTimer` (domyślnie `killTimer`) — testy harnessu podmieniają
je na wirtualny zegar. ArkSzept-port **utrzymuje ten wzorzec**
(adapters w `timers.lua`), dzięki czemu scenariusze `arkszept-*`
działają bez zmian.

## 9. Decyzje dla ArkSzept-port (różnice wynikające ze skali kodu)

Rodzina: cały kod w jednym XML. ArkSzept: ~20 modułów Lua + testy —
wpisanie wszystkiego ręcznie w XML jest nieutrzymywalne. Decyzje
zamknięte (uzupełnienie PLAN.md §4):

1. **XML generowany ze `src/`** — nowy `scripts/build_xml.py`
   (deterministyczny: stała kolejność `<ScriptPackage>`, stałe nazwy,
   escape XML); `build_mpackage.py` z rodziny używany bez zmian koncepcji
   (zmiana: źródłem wersji jest `src/arkszept/version.lua`, nie regex
   z XML — regex czyta **wygenerowany** XML albo guard czyta
   `version.lua` wprost; wybór: guard release.yml czyta `version.lua`,
   build_xml.lua czyta `version.lua` i wstawia `PLUGIN_VERSION` +
   `PLUGIN_BUILD` do XML).
2. **Nazwa pakietu: `arkadia_mudlet_arkszept`** (stałe nazwy assetów
   `arkadia_mudlet_arkszept.mpackage`/`.xml`; tożsamość na mudlet-web).
3. **Aktualizator = kontrakt sekcji 7** (`UPDATE_PKG_NAME =
   "arkadia_mudlet_arkszept"`, komenda `/arkszept aktualizuj`,
   throttle 8 h, verifyPkg z markerem własnego XML). Wielkość paczki
   z helperem audio nie zmienia kontraktu (jeden mpackage).
4. **Teardown przy unload** — ulepszenie względem truwera (tam znany
   problem osieroconych timerów): wszystkie aliasy/triggery
   `perm*` w grupie `arkszept` + `sysUninstallPackage`/`saveExit`
   zdejmuje timery i zamyka UI. Test w harnessie: przeładowanie
   paczki bez duplikatów triggerów.
5. **Zip `ZIP_DEFLATED`** (konwencja rodziny), bramka = podwójny build
   na tym samym runnerze (nie porównanie między maszynami).

## 10. Checklist wdrożenia konwencji (M0/M8)

- [ ] `scripts/build_xml.py` (generator XML ze `src/`, wersja z
      `version.lua`, wzorzec stempla `PLUGIN_BUILD` 1:1)
- [ ] `scripts/build_mpackage.py` (kontrakt sekcji 2, nazwa
      `arkadia_mudlet_arkszept`, DEFLATED, FIXED_DATE)
- [ ] `scripts/stamp_build_date.py` (wzór rodziny, cel = wygenerowany
      XML — stamp PRZED buildem, w źródłach stempel trzyma
      `version.lua`/`build.lua`… wariant: stempel w osobnym
      `src/arkszept/build.lua` generowanym przez stamp; szczegół
      zamykany przy M0)
- [ ] `scripts/validate_xml.py` + `validate.yml` (bramka push/PR)
- [ ] `release.yml` (guard tag==version.lua, walidacja, build 2×,
      `gh release create/upload --clobber`, tytuł „ArkSzept $TAG")
- [ ] aliasy w XML wg wzoru sekcji 7 (per-litera, cienki dispatch do
      `arkszept.main`)
- [ ] aktualizator (moduł `src/arkszept/updater.lua`, kontrakt sekcji 7)
- [ ] wpis w `arkadia-mpackage/sources.json` (przy M8, po pierwszym
      release; `created` = data pierwszej publikacji)
