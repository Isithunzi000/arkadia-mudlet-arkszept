-- MP-04/5: blokada otwierania ustawien i presetow TTL podczas
-- nagrywania z kanonicznym komunikatem. Norma (www panel.js commit
-- 22035f5d, updateControls 3706-3719): ttlBtn.disabled = !c || !encOn
-- || recNow, gearBtn.disabled = recNow; tooltipy blokady TTL_TOOL
-- _RECORDING ("Dostepne po zakonczeniu nagrywania") i SETTINGS_RECORDING
-- ("Ustawienia — dostepne po zakonczeniu nagrywania"). renderMenu
-- (W3e/W22, 1449-1457): pozycja "Ustawienia" w menu rozmowy jest
-- NIEPODLOGOWA podczas nagrywania — to jedyna druga droga do
-- openSettings obok gearBtn, bez niej gate dziurawy. Norma NIE domyka
-- juz otwartych widokow gdy nagrywanie sie zaczyna i otwarcie NIE
-- przerywa nagrywania (przed 4.0.11 dg przerywal przez voiceAbort —
-- zablokowane). Wymagania: MP-HOST-009 (positive/negative/native/race),
-- MP-PARITY-138 (kanoniczny lancuch). Runner: tests/lua/run.lua.

local stub = assert(loadfile("tests/lua/mudlet_stub.lua"))()
stub.install()
_G.arkszept = { crypto = {} }
os.execute('rm -rf "' .. stub.state().config.home .. '"')
-- Higiena stanu wspoldzielonego (wzor z test_zoom_layer.lua): wczesniejsze
-- pliki suite podmieniaja _G.lfs na atrape; natywne sciezki storage
-- wymagaja prawdziwego mkdir w profilu stubu.
local ORIG_LFS = _G.lfs
_G.lfs = {
  mkdir = function(path)
    os.execute('mkdir -p "' .. tostring(path) .. '"')
    return true
  end,
}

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

-- WIRING_LATE: wiring.lua na koncu main chunku sam wywoluje
-- M.bootstrap(), a bootstrap woła host.attach() — natywny adapter. Testy
-- modelu (gate HTML i funkcji otwarcia) nie potrzebuja adaptera, wiec
-- wiring laduje sie dopiero w run() przed czescia natywna (wzor
-- test_zoom_layer.lua).
local MODULES = { "version", "base32", "utf8", "caps", "emoji",
  "gmcp_objects", "ios", "storage", "timers", "wire", "vos", "webm",
  "transport", "wav", "vos_io", "vos_controller", "vos_receiver", "logic",
  "ui", "host", "updater" }
local WIRING_LATE = "wiring"
for _, name in ipairs(MODULES) do
  package.loaded["arkszept." .. name] = nil
end
package.loaded["arkszept." .. WIRING_LATE] = nil
for _, name in ipairs(MODULES) do
  package.preload["arkszept." .. name] = function()
    return assert(loadfile("src/arkszept/" .. name .. ".lua"))()
  end
end
package.preload["arkszept." .. WIRING_LATE] = function()
  return assert(loadfile("src/arkszept/" .. WIRING_LATE .. ".lua"))()
end
for _, name in ipairs(MODULES) do
  local m = require("arkszept." .. name)
  assert(m ~= nil, "modul " .. name .. " zwrocil nil")
  _G.arkszept[name] = m
end

local ui = _G.arkszept.ui
local host = _G.arkszept.host

local TTL_TIP_IDLE = "Znikające wiadomości: 2 minuty — kliknij, aby zmienić"
local TTL_TIP_REC = "Dostępne po zakończeniu nagrywania"
local SETTINGS_TIP_IDLE = "Ustawienia"
local SETTINGS_TIP_REC = "Ustawienia — dostępne po zakończeniu nagrywania"

local function eq(a, b, msg)
  assert(a == b, (msg or "rownosc") .. ": " .. tostring(a)
    .. " ~= " .. tostring(b))
end
local function yes(v, msg) assert(v, msg or "oczekiwano prawdy") end
local function no(v, msg) assert(not v, msg or "oczekiwano falszu") end

-- --- Kontroler nagrywania (wzor fakeVos z test_zoom_layer.lua) ---
local rec = nil
local function fakeVos()
  local c = { starts = 0, finishes = {} }
  function c:startRecording(opts)
    c.starts = c.starts + 1
    c.lastOpts = opts
    c.recording = true
    return { fake = true }
  end
  function c:finishRecording(reason, cb)
    c.recording = false
    c.finishes[#c.finishes + 1] = reason
    if cb then cb(nil, nil) end
    return true
  end
  function c:cancel() c.recording = false return true end
  return c
end

local function armRecording()
  rec = fakeVos()
  ui.setVosController(rec)
  eq(ui.vosToggleRecording(), true, "nagrywanie startuje")
  eq(ui.viewState().vosRecording, true, "flaga nagrywania widoczna")
end

local function stopRecording()
  eq(ui.vosToggleRecording(), true, "nagrywanie konczy sie")
  eq(ui.viewState().vosRecording, false, "flaga nagrywania schodzi")
end

-- --- Kontakt z presetem TTL 120 s (etykieta "2 minuty") ---
local CONTACT = { name = "Esk", genitive = "esk", dative = "eskowi",
  bearer = "szept", encryptOut = true, history = {},
  machine = { state = "sparowany", peerCaps = 1,
    session = { active = true } } }

-- Reszta logiki z prawdziwego modulu (__index), zeby repaint nie trafil
-- na dziury atrapy. UWAGA: wiring.lua (875) na bootstrap NADPISUJE
-- logic.loadTtlSec = storage.loadTtlSec na tej tabeli — preset chipa
-- zapisujemy wiec realnie przez storage (run(), po zaladowaniu wiringu),
-- nie przez atrapowe pole (atrappa zostalaby skasowana przez bootstrap).
local REAL_LOGIC = _G.arkszept.logic
local LOGIC_TTL = setmetatable({}, { __index = REAL_LOGIC })

local PKG_LOGIC = "arkszept.logic"
local function useContact()
  ui.activeContact = CONTACT
  ui.contacts = { CONTACT }
  -- ui.logic() czyta _G.arkszept.logic, ale host.logicMod() czyta
  -- package.loaded — podmiana musi isc w oba registry (wzor
  -- test_zoom_layer.lua przy podmianach storage).
  _G.arkszept.logic = LOGIC_TTL
  package.loaded[PKG_LOGIC] = LOGIC_TTL
end

local function widgets()
  return stub.state().widgets
end

-- ============ model: gate otwarcia ustawien (gear + funkcja) ============
local function t_settings_gate_model()
  useContact()
  eq(ui.openSettingsView(), true, "otwarcie ustawien gdy brak nagrywania")
  eq(ui.viewState().settingsOpen, true, "widok ustawien otwarty")
  ui.closeSettingsView()

  armRecording()
  eq(ui.openSettingsView(), false,
    "otwarcie ustawien odmowione podczas nagrywania")
  eq(ui.viewState().settingsOpen, false,
    "widok ustawien NIE otwiera sie podczas nagrywania")
  -- ta sama droga co gearBtn (W3b): handler przycisku z modelu.
  ui._settingsBtnHandler()
  eq(ui.viewState().settingsOpen, false,
    "klik gearBtn podczas nagrywania bez skutku")
  -- odmowa otwarcia nie wolno prerywac nagrywania (norma: otwarcie
  -- NIE przerywa; przed 4.0.11 dg przerywal przez voiceAbort).
  eq(#rec.finishes, 0, "nagrywanie nietknięte przez odmowę")
  eq(ui.viewState().vosRecording, true, "nagrywanie trwa dalej")

  stopRecording()
  eq(ui.openSettingsView(), true,
    "otwarcie ustawien ponownie dostepne po zakonczeniu")
  ui.closeSettingsView()
  ui.activeContact = nil
end

-- ============== model: gate otwarcia presetow TTL (openTtlView) ==========
local function t_ttl_gate_model()
  useContact()
  eq(ui.openTtlView(), true, "otwarcie TTL gdy brak nagrywania")
  eq(ui.viewState().ttlMenuOpen, true, "podwidok TTL otwarty")
  ui.closeTtlView()

  armRecording()
  eq(ui.openTtlView(), false, "otwarcie TTL odmowione podczas nagrywania")
  eq(ui.viewState().ttlMenuOpen, false,
    "podwidok TTL NIE otwiera sie podczas nagrywania")
  eq(#rec.finishes, 0, "nagrywanie nietknięte przez odmowę TTL")

  stopRecording()
  eq(ui.openTtlView(), true, "otwarcie TTL ponownie dostepne po zakonczeniu")
  ui.closeTtlView()
  ui.activeContact = nil
end

-- ====== model: menu rozmowy — pozycja ustawien niepodlogowa + tooltip =====
local function t_menu_render_model()
  useContact()
  yes(ui.menuItemEnabled, "predykat dostepnosci pozycji menu istnieje")
  eq(ui.menuItemEnabled({ action = "settings" }, CONTACT), true,
    "pozycja ustawien dostepna bez nagrywania")
  eq(ui.menuItemEnabled({ action = "ttl" }, CONTACT), true,
    "pozycja TTL zawsze dostepna (blokada jest w gate otwarcia)")

  local idleHtml = ui.renderContactMenu(CONTACT)
  no(idleHtml:find("arkszept%-menu%-disabled", 1, false),
    "bez nagrywania brak klasy wylaczenia")
  yes(idleHtml:find('title="' .. SETTINGS_TIP_IDLE .. '"', 1, true),
    "bez nagrywania tooltip pozycji ustawien")

  armRecording()
  eq(ui.menuItemEnabled({ action = "settings" }, CONTACT), false,
    "pozycja ustawien niepodlogowa podczas nagrywania")
  eq(ui.menuItemEnabled({ action = "ttl" }, CONTACT), true,
    "pozycja TTL nadal podlogowa (inna droga niz updateControls)")

  local recHtml = ui.renderContactMenu(CONTACT)
  yes(recHtml:find("arkszept%-menu%-disabled", 1, false),
    "klasa wylaczenia przy nagrywaniu")
  yes(recHtml:find('title="' .. SETTINGS_TIP_REC .. '"', 1, true),
    "kanoniczny tooltip blokady pozycji ustawien (MP-PARITY-138)")
  -- tooltip roboczy ustawien znika (zastapiony kanonicznym lancuchem):
  no(recHtml:find('title="' .. SETTINGS_TIP_IDLE .. '"', 1, true),
    "tooltip roboczy ustawien zastapiony kanonicznym blokady")
  stopRecording()
  ui.activeContact = nil
end

-- ============ race: otwarty widok NIE jest zamykany przez start nagrywania
local function t_race_view_stays_open()
  -- MP-08/2: korekta interpretacji — PARITY-v1 recordingStart.closeViews
  -- zamyka ttl/settings/sas/help PO POMYSLNYM STARCIE nagrywania (wer
  -- §194, test_recording_start_views). Ponizszy scenariusz mierzy obecnie
  -- oba kierunki: start domyka otwarty widok, a bramka otwarcia w trakcie
  -- nagrywania nadal odmawia bez skutkow ubocznych.
  useContact()
  eq(ui.openTtlView(), true, "podwidok TTL otwarty przed nagrywaniem")
  armRecording()
  eq(ui.viewState().ttlMenuOpen, false,
    "start nagrywania domyka otwarty widok TTL (recordingStart.closeViews)")
  eq(ui.openSettingsView(), false,
    "druga droga (ustawienia) nadal odmowiona w trakcie")
  eq(ui.viewState().settingsOpen, false,
    "odmowa otwarcia w trakcie nagrywania niczego nie zamyka")
  stopRecording()
  eq(ui.openTtlView(), true,
    "koniec nagrywania przywraca dostepnosc widoku")
  ui.closeTtlView()
  ui.activeContact = nil
end

-- ==================== natywne: chip TTL + paintMenu =======================
local function nativePanel()
  assert(host.attach(), "attach w stubie")
  if not host.isOpen() then host.open() end
  useContact()
  host.repaint()
end

local function closeNative()
  if host.isOpen() then host.close() end
  ui.activeContact = nil
end

local TTL_CHIP = "arkszeptPanel/top/ttl"
local MENU_SETTINGS = "arkszeptPanel/menu/settings"

local function t_native_ttl_chip_tooltip()
  nativePanel()
  eq(widgets().tooltips[TTL_CHIP], TTL_TIP_IDLE,
    "chip TTL: tooltip roboczy bez nagrywania")
  armRecording()
  host.repaint()
  eq(widgets().tooltips[TTL_CHIP], TTL_TIP_REC,
    "chip TTL: kanoniczny tooltip blokady podczas nagrywania (MP-PARITY-138)")
  stopRecording()
  host.repaint()
  eq(widgets().tooltips[TTL_CHIP], TTL_TIP_IDLE,
    "chip TTL: tooltip roboczy wraca po zakonczeniu")
  closeNative()
end

local function t_native_menu_settings_disabled()
  nativePanel()
  ui.toggleMenu()
  host.repaint()
  eq(widgets().tooltips[MENU_SETTINGS], SETTINGS_TIP_IDLE,
    "natywna pozycja ustawien: tooltip roboczy bez nagrywania")
  yes(widgets().clicks[MENU_SETTINGS],
    "natywna pozycja ustawien: callback bez nagrywania")

  armRecording()
  -- menu zostaje otwarte (toggle juz byl) — repaint na otwartym menu
  host.repaint()
  eq(widgets().tooltips[MENU_SETTINGS], SETTINGS_TIP_REC,
    "natywnie: kanoniczny tooltip blokady ustawien podczas nagrywania")
  -- Mudlet nie kasuje callbackow — wylaczona kontrolka ma no-op:
  yes(widgets().clicks[MENU_SETTINGS],
    "natywny callback pozycji istnieje (no-op)")
  stub.click(MENU_SETTINGS)
  eq(ui.viewState().settingsOpen, false,
    "klik wylaczona pozycje menu nie otwiera ustawien (W3e/W22)")
  eq(ui.viewState().menuOpen, true,
    "klik wylaczona pozycje nie zamyka menu")

  stopRecording()
  host.repaint()
  eq(widgets().tooltips[MENU_SETTINGS], SETTINGS_TIP_IDLE,
    "tooltip roboczy wraca po zakonczeniu nagrywania")
  yes(widgets().clicks[MENU_SETTINGS],
    "callback wraca po zakonczeniu nagrywania")
  stub.click(MENU_SETTINGS)
  eq(ui.viewState().settingsOpen, true,
    "po zakonczeniu klik otwiera ustawienia z powrotem")
  ui.closeSettingsView()
  ui.closeMenu()
  closeNative()
end

local function t_native_missing_export_fallbacks()
  -- Gałęzie defensywnego fallbacku (TEXT or …) w host.lua są osiągalne
  -- tylko przy braku eksportu kanonicznego napisu po stronie ui (rozjazd
  -- wersji modułów) — wymuszamy go, żeby oba warianty "evaluated" miały
  -- trafienie w pokryciu instrumentowanym.
  local realUi = _G.arkszept.ui
  local savedTtlText = realUi.TTL_TOOL_RECORDING_TEXT
  local savedSettingsText = realUi.SETTINGS_RECORDING_TEXT
  nativePanel()
  ui.toggleMenu()
  armRecording()
  host.repaint()
  eq(widgets().tooltips[TTL_CHIP], TTL_TIP_REC,
    "przed mutacja: kanoniczny tooltip chipa TTL")
  eq(widgets().tooltips[MENU_SETTINGS], SETTINGS_TIP_REC,
    "przed mutacja: kanoniczny tooltip pozycji ustawien")

  realUi.TTL_TOOL_RECORDING_TEXT = nil
  realUi.SETTINGS_RECORDING_TEXT = nil
  host.repaint()
  eq(widgets().tooltips[TTL_CHIP], TTL_TIP_IDLE,
    "fallback chipa TTL bez eksportu kanonicznego napisu")
  eq(widgets().tooltips[MENU_SETTINGS], SETTINGS_TIP_REC,
    "fallback pozycji ustawien bez eksportu kanonicznego napisu")

  realUi.TTL_TOOL_RECORDING_TEXT = savedTtlText
  realUi.SETTINGS_RECORDING_TEXT = savedSettingsText
  host.repaint()
  eq(widgets().tooltips[TTL_CHIP], TTL_TIP_REC,
    "kanoniczny tooltip chipa TTL wraca po przywroceniu eksportu")
  eq(widgets().tooltips[MENU_SETTINGS], SETTINGS_TIP_REC,
    "kanoniczny tooltip pozycji ustawien wraca po przywroceniu eksportu")
  stopRecording()
  ui.closeMenu()
  closeNative()
end

local function run()
  -- Najpierw model (bez adaptera), potem doładuj wiring (natywny
  -- adapter przez bootstrap) i testy natywne — wzor kolejnosci z
  -- test_zoom_layer.lua.
  t_settings_gate_model()
  t_ttl_gate_model()
  t_menu_render_model()
  t_race_view_stays_open()
  local mW = require("arkszept." .. WIRING_LATE)
  assert(mW ~= nil, "modul wiring zwrocil nil")
  _G.arkszept[WIRING_LATE] = mW
  -- Bootstrap wiringu podstawil storage.loadTtlSec pod logic.loadTtlSec
  -- (wiring.lua:875) — preset zapisujemy realna sciezka storage, zeby
  -- chip TTL namalowal sie przez produkcyjny lancuch (bez atrapy pola).
  _G.arkszept.storage.saveTtlSec(CONTACT.name, 120)
  t_native_ttl_chip_tooltip()
  t_native_menu_settings_disabled()
  t_native_missing_export_fallbacks()
  _G.arkszept.logic = REAL_LOGIC
  package.loaded[PKG_LOGIC] = REAL_LOGIC
  _G.lfs = ORIG_LFS
end

return run
