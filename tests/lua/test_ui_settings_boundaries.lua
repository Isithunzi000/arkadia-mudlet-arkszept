-- Pokrycie behawioralne ustawien, menu kontaktu, TTL, nosnika i preferencji.
-- Pelny stos produktu; stan zmieniaja publiczne operacje UI, wiring oraz
-- adapter preferencji. Asercje odczytuja stan, magazyn i wyniki renderowania.

local stub = assert(loadfile("tests/lua/mudlet_stub.lua"))()
stub.install()
_G.arkszept = { crypto = {} }
os.execute('rm -rf "' .. stub.state().config.home .. '"')

local function loadCrypto(name)
  return assert(loadfile("src/arkszept/crypto_lua/" .. name))()
end
_G.arkszept.crypto.sha256 = loadCrypto("sha256.lua")
_G.SHA256_MODULE = setmetatable({}, { __index = function(_, k)
  return _G.arkszept.crypto.sha256[k] end })
_G.arkszept.crypto.hmac = loadCrypto("hmac.lua")
_G.HMAC_MODULE = setmetatable({}, { __index = function(_, k)
  return _G.arkszept.crypto.hmac[k] end })
_G.arkszept.crypto.hkdf = loadCrypto("hkdf.lua")
_G.arkszept.crypto.aes_gcm = loadCrypto("aes_gcm.lua")
_G.arkszept.crypto.x25519 = loadCrypto("x25519.lua")

package.preload["arkszept.audio.runtime"] = function()
  return { new = function() return {} end }
end
package.loaded["arkszept.audio.runtime"] = nil

local MODULES = { "version", "base32", "utf8", "caps", "emoji",
  "gmcp_objects", "ios", "storage", "timers", "wire", "vos", "webm",
  "transport", "wav", "vos_io", "vos_controller", "vos_receiver", "logic",
  "ui", "host", "updater", "wiring" }
for _, name in ipairs(MODULES) do
  package.loaded["arkszept." .. name] = nil
end
for _, name in ipairs(MODULES) do
  package.preload["arkszept." .. name] = function()
    return assert(loadfile("src/arkszept/" .. name .. ".lua"))()
  end
end
local loaded = {}
for _, name in ipairs(MODULES) do
  local m = require("arkszept." .. name)
  assert(m ~= nil, "modul " .. name .. " zwrocil nil")
  loaded[name] = m
  _G.arkszept[name] = m
end

local ui = loaded.ui
local wiring = loaded.wiring
local storage = loaded.storage

local function contains(text, needle, message)
  assert(string.find(text, needle, 1, true) ~= nil,
    message .. ": " .. tostring(text))
end

local function t_empty_surface()
  assert(ui.activeContact == nil, "fixture: czysty profil nie ma kontaktu")
  assert(ui.renderTtlChip() == "", "brak kontaktu nie renderuje TTL")
  contains(ui.renderBearerChip(), "arkszept-hidden",
    "brak kontaktu ukrywa wybor nosnika")
  assert(ui.renderBearerMenu() == "", "zamkniete menu nosnika jest puste")
  ui.toggleBearerMenu()
  assert(ui.viewState().bearerMenuOpen == false,
    "brak kontaktu nie otwiera menu nosnika")
  ui.onBearerPick("telepatia")
  assert(ui.viewState().bearerMenuOpen == false,
    "wybor nosnika bez kontaktu jest bezpieczny")
  ui.openTtlView()
  assert(ui.viewState().ttlMenuOpen == false,
    "brak kontaktu nie otwiera widoku TTL")
  ui.toggleMenu()
  assert(ui.viewState().helpOpen == true,
    "przycisk menu bez kontaktu otwiera pomoc")
  ui.closeHelp()
  assert(ui.viewState().helpOpen == false, "pomoc mozna zamknac")
end

local function t_preferences()
  assert(ui.loadVoiceAutoplay() == true,
    "autoodtwarzanie jest domyslnie wlaczone")
  ui.saveVoiceAutoplay(false)
  assert(ui.loadVoiceAutoplay() == false,
    "zapis autoodtwarzania zachowuje wylaczenie")
  contains(ui.renderSettingsView(), "Automatyczne odtwarzanie",
    "widok ustawien zawiera autoodtwarzanie")
  assert(string.find(ui.renderSettingsView(), " checked", 1, true) == nil,
    "wylaczone autoodtwarzanie nie jest zaznaczone")
  ui.onVoiceAutoplayChange(true)
  assert(ui.loadVoiceAutoplay() == true
    and ui.status.text == "Automatyczne odtwarzanie włączone",
    "wlaczenie autoodtwarzania zapisuje preferencje i status")
  contains(ui.renderSettingsView(), " checked",
    "wlaczone autoodtwarzanie jest zaznaczone")
  ui.onVoiceAutoplayChange(false)
  assert(ui.loadVoiceAutoplay() == false
    and ui.status.text == "Automatyczne odtwarzanie wyłączone",
    "wylaczenie autoodtwarzania zapisuje preferencje i status")
  ui.onVoiceAutoplayChange(nil)
  assert(ui.loadVoiceAutoplay() == false,
    "wartosc nieboolowska nie wlacza autoodtwarzania")

  assert(ui.loadVoicePtt() == false, "PTT jest domyslnie wylaczone")
  ui.saveVoicePtt(true)
  assert(ui.loadVoicePtt() == true, "PTT zapisuje wlaczenie")
  ui.saveVoicePtt(false)
  assert(ui.loadVoicePtt() == false, "PTT zapisuje wylaczenie")

  assert(ui.loadEnterSends() == true, "Enter domyslnie wysyla")
  ui.saveEnterSends(false)
  assert(ui.loadEnterSends() == false, "Enter zapisuje wylaczenie wysylki")
  ui.saveEnterSends(true)
  assert(ui.loadEnterSends() == true, "Enter zapisuje wlaczenie wysylki")

  ui.saveVoiceBind({ code = "Digit5", ctrl = 1, alt = false, shift = "yes" })
  local bind = ui.loadVoiceBind()
  assert(bind and bind.code == "Digit5" and bind.ctrl == true
    and bind.alt == false and bind.shift == true,
    "bind jest zapisywany w znormalizowanej postaci")
  assert(ui.formatVoiceBind(bind) == "CTRL+SHIFT+5",
    "format bindu usuwa Digit i zachowuje kolejnosc modyfikatorow")
  assert(ui.formatVoiceBind({ code = "KeyQ", alt = true }) == "ALT+Q",
    "format bindu usuwa Key")
  assert(ui.formatVoiceBind({}) == "", "pusty kod bindu ma pusty format")
  assert(ui.formatVoiceBind(nil) == "brak", "brak bindu ma jawny opis")

  savePrefs("arkszept.voice_bind", { code = "", ctrl = true })
  assert(ui.loadVoiceBind() == nil, "pusty kod bindu jest odrzucany")
  savePrefs("arkszept.voice_bind", { code = 7 })
  assert(ui.loadVoiceBind() == nil, "nietekstowy kod bindu jest odrzucany")
  savePrefs("arkszept.voice_bind", "invalid")
  assert(ui.loadVoiceBind() == nil, "nietabelaryczny bind jest odrzucany")
  ui.saveVoiceBind(nil)
  assert(ui.loadVoiceBind() == nil, "kasowanie bindu usuwa preferencje")

  ui.setVoiceBindCapture(true)
  assert(ui.voiceBindCapture() == true, "przechwytywanie bindu jest widoczne")
  ui.setVoiceBindCapture(false)
  assert(ui.voiceBindCapture() == false, "przechwytywanie bindu mozna zamknac")
end

local function t_missing_preference_adapters()
  local originalLoad, originalSave = _G.loadPrefs, _G.savePrefs
  local ok, err = pcall(function()
    _G.loadPrefs = nil
    _G.savePrefs = nil

    assert(ui.loadVoiceAutoplay() == true,
      "autoplay bez adaptera pozostaje domyslnie wlaczone")
    ui.saveVoiceAutoplay(false)

    assert(ui.loadVoicePtt() == false,
      "PTT bez adaptera pozostaje wylaczone")
    ui.saveVoicePtt(true)

    assert(ui.loadVoiceBind() == nil,
      "bind bez adaptera jest niedostepny")
    ui.saveVoiceBind({ code = "KeyQ" })

    assert(ui.loadEnterSends() == true,
      "Enter bez adaptera pozostaje domyslnie wysylany")
    ui.saveEnterSends(false)
  end)
  _G.loadPrefs, _G.savePrefs = originalLoad, originalSave
  assert(ok, err)
end

local function discardAndRunDeferred()
  local deferred = ui.guardAction()
  assert(type(deferred) == "function", "guard zachowuje odlozona akcje")
  ui.discardInlineChanges()
  ui.cancelInline()
  deferred()
end

local function t_menu_settings_and_ttl(c)
  ui.switchTo(c.name)
  -- MP-09 F4 (#10): sas i wipe zyja w sekcji sparowanej (dg U2/UI-v3,
  -- www renderMenu 1456-1470) — fixture musi miec aktywna sesje, inaczej
  -- lista menu jest zgodna z norma i pozycji po prostu nie ma
  c.machine = { state = "sparowany", session = { active = true } }
  ui.toggleMenu()
  assert(ui.viewState().menuOpen == true, "menu kontaktu otwiera sie")
  local menu = ui.renderContactMenu(c)
  contains(menu, 'data-menu-action="settings"', "menu zawiera ustawienia")
  contains(menu, 'data-menu-action="delete-contact"', "menu zawiera usuniecie")
  assert(string.find(menu, "Na pewno?", 1, true) == nil,
    "lista menu nie jest dialogiem potwierdzenia")

  ui.onEncryptCheckChange(c, false)
  contains(ui.renderContactMenu(c), "Wymaga włączonego szyfrowania",
    "WIPE wyjasnia wymagane szyfrowanie")
  contains(ui.renderEncryptCheck(c), ">Szyfruj szepty</label>",
    "checkbox szyfrowania ma etykiete")
  assert(string.find(ui.renderEncryptCheck(c), " checked", 1, true) == nil,
    "wylaczone szyfrowanie nie jest zaznaczone")
  ui.onEncryptCheckChange(c, true)
  contains(ui.renderEncryptCheck(c), " checked",
    "wlaczone szyfrowanie jest zaznaczone")
  contains(ui.renderEncryptCheck(nil), " checked",
    "brak kontaktu uzywa bezpiecznej wartosci szyfrowania")
  ui.onEncryptCheckChange(nil, false)

  contains(ui.renderConfirm(nil), "Na pewno?",
    "domyslny dialog ma pytanie potwierdzenia")
  contains(ui.renderConfirm("Synthetic confirmation"), "Synthetic confirmation",
    "dialog przyjmuje wlasny tekst")

  ui._settingsBtnHandler()
  assert(ui.viewState().settingsOpen == true,
    "przycisk ustawien otwiera widok")
  ui._settingsBtnHandler()
  assert(ui.viewState().settingsOpen == false,
    "przycisk ustawien zamyka widok")

  ui.setInlineMode("add")
  ui.setInlineValues("add", { name = "Unsaved" })
  ui.openSettingsView()
  assert(ui.viewState().settingsOpen == false and ui.guardActive(),
    "brudna forma blokuje ustawienia")
  discardAndRunDeferred()
  assert(ui.viewState().settingsOpen == true,
    "odrzucenie zmian wykonuje odlozone ustawienia")
  ui.closeSettingsView()

  ui.setInlineMode("add")
  ui.setInlineValues("add", { name = "Unsaved" })
  ui.closeMenu()
  ui.toggleMenu()
  assert(ui.viewState().menuOpen == false and ui.guardActive(),
    "brudna forma blokuje otwarcie menu")
  discardAndRunDeferred()
  assert(ui.viewState().menuOpen == true,
    "odrzucenie zmian wykonuje odlozone menu")
  ui.closeMenu()

  assert(ui.renderTtlChip() == "", "TTL bez zapisu nie pokazuje chipa")
  ui.onTtlPresetClick(nil, 30)
  assert(storage.loadTtlSec(c.name) == nil,
    "brak kontaktu nie zapisuje TTL")
  ui.onTtlPresetClick(c, "30")
  assert(storage.loadTtlSec(c.name) == 30
    and ui.status.text == "Znikające wiadomości: 30 sekund",
    "preset TTL zapisuje czas i status")
  contains(ui.renderTtlChip(), "arkszept-ttl-chip",
    "zapisany TTL pokazuje chip")
  contains(ui.renderTtlView(c), 'data-ttl="30" aria-pressed="true"',
    "widok TTL zaznacza biezacy preset")

  ui.setInlineMode("add")
  ui.setInlineValues("add", { name = "Unsaved" })
  ui.openTtlView()
  assert(ui.viewState().ttlMenuOpen == false and ui.guardActive(),
    "brudna forma blokuje widok TTL")
  discardAndRunDeferred()
  assert(ui.viewState().ttlMenuOpen == true,
    "odrzucenie zmian wykonuje odlozony widok TTL")
  ui.closeTtlView()
  assert(ui.viewState().ttlMenuOpen == false, "widok TTL mozna zamknac")

  ui.onTtlPresetClick(c, "not-a-number")
  assert(storage.loadTtlSec(c.name) == nil
    and ui.status.text == "Znikające wiadomości wyłączone",
    "niepoprawny preset wylacza TTL")
  contains(ui.renderTtlView(c), 'data-ttl="0" aria-pressed="true"',
    "brak TTL zaznacza preset Wylaczone")

  -- MP-TRANSPORT-042: odmowa zapisu nie moze udawac sukcesu (1:1 normy —
  -- komunikat normy, brak renderowania nowego wyboru).
  local realStorage = package.loaded["arkszept.storage"]
  package.loaded["arkszept.storage"] = {
    saveTtlSec = function() return false end,
    loadTtlSec = realStorage.loadTtlSec,
  }
  ui.onTtlPresetClick(c, 120)
  package.loaded["arkszept.storage"] = realStorage
  assert(ui.status.text == "Nie zapisano ustawienia znikających wiadomości — wybór pozostał bez zmian",
    "odmowa zapisu TTL daje komunikat normy")
  assert(storage.loadTtlSec(c.name) == nil,
    "odmowa zapisu TTL nie zmienia zapisanej wartosci")
  contains(ui.renderTtlView(c), 'data-ttl="0" aria-pressed="true"',
    "odmowa zapisu zostawia zaznaczenie bez zmian")
end

local function t_bearer_and_counter(c)
  ui.switchTo(c.name)
  contains(ui.renderComposerTools(), 'data-gate="mic"',
    "narzedzia kompozera zawieraja bramke mikrofonu")
  contains(ui.renderComposerTools(), 'data-gate="img"',
    "narzedzia kompozera zawieraja bramke obrazu")
  contains(ui.renderComposerRow(c), "Znikające wiadomości — wybierz czas",
    "aktywny TTL ma zwykly tooltip")

  ui.onEncryptCheckChange(c, false)
  contains(ui.renderComposerTools(), "Obrazy wymagają szyfrowania",
    "obraz przy jawnym tekscie ma tooltip bramki")
  contains(ui.renderComposerRow(c), "Znikające wiadomości wymagają szyfrowania",
    "TTL przy jawnym tekscie ma tooltip bramki")
  assert(ui.renderTtlChip() == "", "jawny tekst ukrywa chip TTL")
  ui.onEncryptCheckChange(c, true)

  contains(ui.renderBearerChip(), "Szept", "domyslny nosnik to szept")
  ui.toggleBearerMenu()
  assert(ui.viewState().bearerMenuOpen == true,
    "chip otwiera menu nosnika")
  local menu = ui.renderBearerMenu()
  contains(menu, 'data-bearer="szept" aria-pressed="true"',
    "menu zaznacza szept")
  contains(menu, 'data-bearer="telepatia" aria-pressed="false"',
    "menu nie zaznacza telepatii")
  ui.onBearerPick("telepatia")
  assert(c.bearer == "telepatia" and ui.viewState().bearerMenuOpen == false
    and ui.status.text == "Nośnik dla " .. c.name .. ": telepatia",
    "wybor telepatii zapisuje nosnik, zamyka menu i ustawia status")
  contains(ui.renderBearerChip(), "Telepatia", "chip pokazuje telepatie")

  ui.toggleBearerMenu()
  contains(ui.renderBearerMenu(), 'data-bearer="telepatia" aria-pressed="true"',
    "menu zaznacza telepatie")
  ui.onBearerPick("invalid")
  assert(c.bearer == "szept", "nieznany nosnik wraca bezpiecznie do szeptu")
  ui.toggleBearerMenu()
  assert(ui.viewState().bearerMenuOpen == true,
    "menu nosnika otwiera sie po wyborze")
  ui.toggleBearerMenu()
  assert(ui.viewState().bearerMenuOpen == false,
    "ponowny toggle zamyka menu nosnika")

  contains(ui.renderLineCounter(nil, false), "arkszept-accent-text",
    "krotki tekst miesci sie w limicie telepatii")
  contains(ui.renderLineCounter(100000, true), "arkszept-danger-text",
    "dlugi tekst czasowy przekracza limit telepatii")
  contains(ui.renderLineCounter(100000, true), "Za długie na telepatię",
    "przekroczenie limitu ma jawny tooltip")
end

local function t_mute(c)
  local persisted = 0
  local previous = ui.onContactsPersist
  ui.onContactsPersist = function() persisted = persisted + 1 end
  ui.onMuteToggle("Missing synthetic contact")
  assert(persisted == 0, "nieznany kontakt nie zapisuje wyciszenia")
  ui.onMuteToggle(c.name)
  assert(c.voiceMuted == true and persisted == 1,
    "wyciszenie kontaktu jest zapisywane")
  ui.onMuteToggle(c.name)
  assert(c.voiceMuted == false and persisted == 2,
    "ponowny klik zdejmuje wyciszenie")
  ui.onContactsPersist = previous
end

return function()
  t_empty_surface()
  t_preferences()
  t_missing_preference_adapters()
  local c = wiring.addContact("Probegamma", "probegammy", "probegammie")
  t_menu_settings_and_ttl(c)
  t_bearer_and_counter(c)
  t_mute(c)
end
