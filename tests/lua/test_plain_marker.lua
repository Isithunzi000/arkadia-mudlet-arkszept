-- Znacznik (jawnie) przy wpisach 1:1 bez szyfrowania.
-- Norma: www arkszept_panel.js W25-F6b (dg L3402-3408) — meta wpisu
-- out/in z flaga plain dostaje span "(jawnie)"; nigdy sam kolor.
-- Obie powierzchnie Mudleta: HTML (ui.renderHistory) i konsola
-- natywna (host.paintHistoryEntry przez repaint + zrzut ech konsoli).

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
local host = loaded.host
local wiring = loaded.wiring

local function contains(text, needle, message)
  assert(string.find(text, needle, 1, true) ~= nil,
    message .. ": " .. tostring(text))
end
local function notContains(text, needle, message)
  assert(string.find(text, needle, 1, true) == nil,
    message .. ": " .. tostring(text))
end

local PLAIN_OUT = { kind = "msg", dir = "out", channel = "szept",
  text = "jawny tekst out", ts = 100, plain = true }
local PLAIN_IN = { kind = "msg", dir = "in", channel = "szept",
  text = "jawny tekst in", payload = "jawny tekst in", ts = 101,
  plain = true }
local ENCRYPTED_OUT = { kind = "msg", dir = "out", channel = "szept",
  text = "szyfrowany tekst", payload = "ABC123MARKER", ts = 102 }

local function world()
  wiring.addContact("Jawnosciowy", "jawnosciowego", "jawnosciowemu")
  local c = wiring.find("Jawnosciowy")
  assert(c, "kontakt fixture")
  c.history = { PLAIN_OUT, PLAIN_IN, ENCRYPTED_OUT }
  ui.switchTo(c.name)
  return c
end

local function t_ui_marker()
  local c = world()
  local html = ui.renderHistory(c)
  contains(html, "(jawnie)",
    "wpis jawny out ma znacznik (jawnie)")
  local first = string.find(html, "(jawnie)", 1, true)
  local second = string.find(html, "(jawnie)", first + 1, true)
  assert(second ~= nil, "oba wpisy jawne (out i in) maja znacznik")
  -- znacznik przy wlasciwym dymku: po tekscie jawnego out przed
  -- szyfrowanym wpisem nie ma innego wystapienia
  local encPos = string.find(html, "szyfrowany tekst", 1, true)
  assert(encPos ~= nil, "fixture: wpis szyfrowany obecny")
  assert(second < encPos, "znaczniki poprzedzaja wpis szyfrowany")
  notContains(html:sub(encPos), "(jawnie)",
    "wpis szyfrowany nie ma znacznika (jawnie)")
end

local function t_host_marker()
  local c = world()
  host.open()
  host.repaint()
  local echoes = stub.echoesOf("arkszeptPanel/hist/console")
  local joined = table.concat(echoes, "\n")
  contains(joined, "jawny tekst out", "konsola natywna maluje jawny out")
  contains(joined, "jawny tekst in", "konsola natywna maluje jawny in")
  contains(joined, "(jawnie)", "konsola natywna ma znacznik (jawnie)")
  local first = string.find(joined, "(jawnie)", 1, true)
  local second = string.find(joined, "(jawnie)", first + 1, true)
  assert(second ~= nil, "oba wpisy jawne w konsoli maja znacznik")
  local encPos = string.find(joined, "szyfrowany tekst", 1, true)
  assert(encPos ~= nil, "fixture: wpis szyfrowany w konsoli")
  assert(second < encPos, "znaczniki konsoli poprzedzaja wpis szyfrowany")
  notContains(joined:sub(encPos), "(jawnie)",
    "wpis szyfrowany w konsoli bez znacznika")
end

t_ui_marker()
t_host_marker()
print("OK test_plain_marker")
