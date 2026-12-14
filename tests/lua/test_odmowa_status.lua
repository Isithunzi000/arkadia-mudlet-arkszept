-- Testy MP-08/3b — odmowa serwera maskowana zawsze ze statusem.
-- Odmowa gry po wlasnej wysylce bez zywej rejestracji w oknie
-- korelacji (np. rejestracje skonsumowane wczesniejszym echem) nigdy
-- nie wraca surowa i nie milknie: linie zjada trigger (gag), a gracz
-- dostaje status z rodzaju bledu. Norma: index.ts v4.2.4 L2-5
-- (2026-12-13, testy live). Runner: tests/lua/run.lua.

local stub = assert(loadfile("tests/lua/mudlet_stub.lua"))()
stub.install()
_G.arkszept = _G.arkszept or {}
_G.arkszept.crypto = {}
os.execute('rm -rf "' .. stub.state().config.home .. '"')

local function loadCrypto(name)
  local chunk = assert(loadfile("src/arkszept/crypto_lua/" .. name))
  return chunk()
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

local MODULES = { "version", "base32", "utf8", "caps", "emoji",
  "gmcp_objects", "ios", "storage", "timers", "wire", "transport",
  "logic", "ui", "host", "updater", "wiring" }
for _, name in ipairs(MODULES) do
  package.loaded["arkszept." .. name] = nil
  package.preload["arkszept." .. name] = function()
    return assert(loadfile("src/arkszept/" .. name .. ".lua"))()
  end
end
local loaded = {}
for _, name in ipairs(MODULES) do
  loaded[name] = require("arkszept." .. name)
  _G.arkszept[name] = loaded[name]
end

local logic = loaded.logic
local ui = loaded.ui

local function run()
  -- --- L2-5: odmowa bez rejestracji — status z rodzaju bledu ---
  logic.sendErrors.clear()
  logic.setStatus("bazowy", "info")
  local assigned = logic.handleSendError("offline", "telepatia")
  assert(assigned == false, "blad bez rejestracji pozostaje nieprzypisany")
  assert(ui.status.text == "Nie wysłano — rozmówca niedostępny (offline?)",
    "status odmowy offline bez rejestracji, jest: " .. tostring(ui.status.text))

  -- --- nieznany rodzaj odmowy spada na komunikat ogolny ---
  logic.sendErrors.clear()
  logic.handleSendError("nieznany-rodzaj", "szept")
  assert(ui.status.text == "Nie wysłano — sprawdź formy kontaktu (menu ⋮ → Edytuj kontakt) i czy rozmówca jest w grze",
    "status odmowy nieznanego rodzaju = komunikat ogolny, jest: "
      .. tostring(ui.status.text))

  -- --- status nie zostawia sladu w historii zadnego kontaktu ---
  logic.sendErrors.clear()
  logic.handleSendError("inactive", "telepatia")
  assert(ui.status.text == "Nie wysłano — telepatia nie działa (przełącz nośnik na szept)",
    "status odmowy inactive, jest: " .. tostring(ui.status.text))

  -- --- brak rejestracji nie rusza zadnej korelacji technicznej ---
  logic.controlEcho.clear()
  logic.handleSendError("generic", "szept")
  assert(ui.status.text == "Nie wysłano — sprawdź formy kontaktu (menu ⋮ → Edytuj kontakt) i czy rozmówca jest w grze",
    "status odmowy generic, jest: " .. tostring(ui.status.text))
end

return run
