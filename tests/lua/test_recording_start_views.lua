-- MP-08/2: start nagrywania zamyka widoki i jedna sciezka UI dla klik/bind.
-- Norma (docs/PARITY-v1.json#/audioLifecycle/recordingStart):
--   clickAndBindUseSameUiPath = true — klik w przycisk nagrywania i bind
--     klawiszowy przechodza przez te sama funkcje UI startu;
--   closeViews = [ttl, settings, sas, help] — po rozpoczeciu nagrywania
--     zamkniete sa te cztery widoki.
-- Rozstrzygniecie wzgledem wer §171: tam mierzono bramke otwarcia
-- (MP-HOST-009 — proba otwarcia podczas nagrywania zwraca false bez
-- skutkow ubocznych); tutaj mierzymy skutek pomyslnego STARTU
-- nagrywania — oba wymagania wspolistnieja bez konfliktu. Otwarty
-- widok przed startem jest domykany przez start; odmowa otwarcia w
-- trakcie nagrywania niczego nie zamyka.
-- Wymagania: MP-PARITY-098, MP-PARITY-099 (positive/negative/race/
-- native — czesc natywna w runnerze natywnym). Runner: tests/lua/run.lua.

local stub = assert(loadfile("tests/lua/mudlet_stub.lua"))()
stub.install()
_G.arkszept = { crypto = {} }
os.execute('rm -rf "' .. stub.state().config.home .. '"')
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

local MODULES = { "version", "base32", "utf8", "caps", "emoji",
  "gmcp_objects", "ios", "storage", "timers", "wire", "vos", "webm",
  "transport", "wav", "vos_io", "vos_controller", "vos_receiver", "logic",
  "ui", "host", "updater" }
local WIRING_LATE = "wiring"
for _, name in ipairs(MODULES) do
  package.loaded["arkszept." .. name] = nil
end
package.preload["arkszept." .. WIRING_LATE] = nil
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

local function eq(a, b, msg)
  assert(a == b, (msg or "rownosc") .. ": " .. tostring(a)
    .. " ~= " .. tostring(b))
end
local function yes(v, msg) assert(v, msg or "oczekiwano prawdy") end
local function no(v, msg) assert(not v, msg or "oczekiwano falszu") end

-- --- Kontroler nagrywania (wzor fakeVos z test_recording_lock.lua) ---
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

local function armRecordingClick()
  rec = fakeVos()
  ui.setVosController(rec)
  eq(ui.vosToggleRecording(), true, "nagrywanie startuje z klikiem")
end

local function armRecordingBind()
  rec = fakeVos()
  ui.setVosController(rec)
  eq(ui.vosPttDown("F9"), true, "nagrywanie startuje z bindu")
  eq(ui.vosPttUp("F9"), true, "PTT release konczy nagrywanie")
  eq(ui.viewState().vosRecording, false, "nagrywanie z bindu zamkniete")
end

local function stopRecording()
  eq(ui.vosToggleRecording(), true, "nagrywanie konczy sie")
  eq(ui.viewState().vosRecording, false, "flaga nagrywania schodzi")
end

-- Po odmowie startu (entryErr) flaga nagrywania nie wstaje, wiec
-- vosToggleRecording w scenariuszach negative probowalby STARTOWAC
-- ponownie. Ten pomocnik tylko sprzata ewentualny stan sesji.
local function stopRecordingLock()
  if ui.viewState().vosRecording then stopRecording() end
end

local CONTACT = { name = "Esk", genitive = "esk", dative = "eskowi",
  bearer = "szept", encryptOut = true, history = {},
  machine = { state = "sparowany", peerCaps = 1,
    session = { active = true } } }

local REAL_LOGIC = _G.arkszept.logic
local LOGIC_TTL = setmetatable({}, { __index = REAL_LOGIC })
local PKG_LOGIC = "arkszept.logic"
local function useContact()
  ui.activeContact = CONTACT
  ui.contacts = { CONTACT }
  _G.arkszept.logic = LOGIC_TTL
  package.loaded[PKG_LOGIC] = LOGIC_TTL
end

-- Otwiera mozliwie pelny zestaw widokow naraz: TTL (zamyka settings i
-- menu na wejsciu), SAS i pomoc sa niezalezne. Zwraca stan do asercji.
local function openViewSet()
  useContact()
  ui.openSettingsView()
  ui.openHelp()
  ui.openSasView()
  eq(ui.openTtlView(), true, "podwidok TTL otwarty")
  local vs = ui.viewState()
  eq(vs.settingsOpen, false, "settings zamkniete przez otwarcie TTL")
  eq(vs.ttlMenuOpen, true, "TTL otwarte")
  eq(vs.sasViewOpen, true, "SAS otwarte")
  eq(vs.helpOpen, true, "pomoc otwarta")
end

local function assertAllClosed(what)
  local vs = ui.viewState()
  eq(vs.settingsOpen, false, what .. ": settings zamkniete")
  eq(vs.ttlMenuOpen, false, what .. ": TTL zamkniete")
  eq(vs.sasViewOpen, false, what .. ": SAS zamkniete")
  eq(vs.helpOpen, false, what .. ": pomoc zamknieta")
end

local function closeAllViews()
  ui.closeSettingsView()
  ui.closeTtlView()
  ui.closeSasView()
  ui.closeHelp()
end

-- ============ 098: klik i bind ta sama sciezka UI ========================
local function t_same_ui_path()
  openViewSet()
  armRecordingClick()
  assertAllClosed("klik")
  eq(rec.starts, 1, "startRecording dokladnie raz z klikiem")
  stopRecording()
  closeAllViews()

  openViewSet()
  armRecordingBind()
  assertAllClosed("bind")
  eq(rec.starts, 1, "startRecording dokladnie raz z bindu")
  -- roznice w opcjach sa dopuszczalne wylacznie w polach trybu PTT:
  eq(rec.lastOpts.ptt, true, "bind oznacza tryb PTT")
  eq(rec.lastOpts.bind, "F9", "bind przenosi klawisz")
  ui.activeContact = nil
end

-- ============ 099 positive: start zamyka wszystkie cztery widoki =========
local function t_close_views_positive()
  openViewSet()
  armRecordingClick()
  assertAllClosed("start nagrywania")
  stopRecording()

  -- settings osobno (TTL zamyka settings na wejsciu, wiec scenariusz
  -- settings -> start wymaga osobnego przejscia):
  closeAllViews()
  useContact()
  eq(ui.openSettingsView(), true, "settings otwarte")
  armRecordingClick()
  assertAllClosed("start nagrywania (settings)")
  stopRecording()
  ui.activeContact = nil
end

-- ============ 099 negative: odmowa startu zostawia widoki ================
local function t_close_views_negative()
  -- scenariusz A: pelny zestaw widokow otwarty PRZED odmowa —
  -- brak kontaktu odmawia startu, widoki zostaja nietkniete.
  openViewSet()
  ui.activeContact = nil
  rec = fakeVos()
  ui.setVosController(rec)
  local started = ui.vosToggleRecording()
  no(started, "start odmowiony bez kontaktu")
  eq(rec.starts, 0, "startRecording niewywolany przy odmowie")
  local vs = ui.viewState()
  eq(vs.ttlMenuOpen, true, "TTL zostaje otwarte przy odmowie")
  eq(vs.sasViewOpen, true, "SAS zostaje otwarte przy odmowie")
  eq(vs.helpOpen, true, "pomoc zostaje otwarta przy odmowie")
  stopRecordingLock()
  ui.activeContact = CONTACT
  closeAllViews()
  -- scenariusz B: odmowa NIE otwiera zamknietych widokow —
  -- bramka nagrywania (vosEntryError) nie ma skutkow ubocznych.
  useContact()
  eq(ui.openSettingsView(), true, "settings otwarte w stanie czystym")
  ui.activeContact = nil
  rec = fakeVos()
  ui.setVosController(rec)
  no(ui.vosToggleRecording(), "start ponownie odmowiony bez kontaktu")
  eq(rec.starts, 0, "startRecording niewywolany w scenariuszu B")
  eq(ui.viewState().settingsOpen, true,
    "odmowa startu nie domyka otwartych ustawien")
  stopRecordingLock()
  ui.activeContact = CONTACT
  closeAllViews()
  ui.activeContact = nil
end

-- ============ 099 race: otwarte widoki + start domyka; stop przywraca ===
local function t_close_views_race()
  openViewSet()
  armRecordingClick()
  assertAllClosed("wyscig")
  -- bramka otwarcia z wer §171 dziala nadal w trakcie nagrywania:
  eq(ui.openSettingsView(), false, "settings odmowione w trakcie")
  eq(ui.openTtlView(), false, "TTL odmowione w trakcie")
  stopRecording()
  eq(ui.openSettingsView(), true, "settings dostepne po zakonczeniu")
  closeAllViews()
  ui.activeContact = nil
end

local function run()
  t_same_ui_path()
  t_close_views_positive()
  t_close_views_negative()
  t_close_views_race()
  _G.lfs = ORIG_LFS
end

return run
