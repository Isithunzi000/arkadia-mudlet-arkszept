-- Testy MP-08/3c — druga proba korelacji echa po miejscowniku.
-- Gra odpowiada na szept linia "Szepczesz do <dopelniacz>", a rejestracja
-- ramki kontrolnej trzyma celownik kontaktu. Gdy obie formy sie roznia,
-- pierwsza proba matchEcho po dopełniaczu pada; norma (index.ts v4.2.4
-- L2-8, patch 19b4a222) dodaje druga probe z miejscownikiem wyprowadzonym
-- jednoznacznie z dopełniacza. Runner: tests/lua/run.lua.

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
local wire = loaded.wire

local function mkContact(name, genitive, dative)
  return {
    name = name, genitive = genitive, dative = dative,
    history = {}, unseenCount = 0, encryptOut = true, bearer = "szept",
    machine = {
      fp8 = { 0, 15, 255 },
      session = { active = function() return true end },
    },
  }
end

-- Rejestracja echa ramki kontrolnej z identity 1:1 jak registerControlEcho
-- (recipient = celownik szeptu), bez wywoływania pelnej sciezki wysylki.
local function registerCtl(c, msgId)
  local meta = {
    kind = "pair-accept", contactName = c.name,
    payload = string.upper(wire.MARKER2 .. msgId),
    recipient = c.dative, bearer = "szept",
    epoch = logic.epochOf(c),
    characterGeneration = logic.characterGeneration(),
  }
  return logic.controlEcho.register(logic.ctlKey(msgId), meta)
end

local function echoLine(msgId)
  return wire.MARKER2 .. msgId
end

local function run()
  -- --- L2-8: echo po dopełniaczu, rejestracja po celowniku -> hide ---
  logic.controlEcho.clear()
  logic.sendErrors.clear()
  local alfa = mkContact("Alfa", "alfy", "alfie")
  logic.contacts = { alfa }
  local idA = wire.msgIdFromCounter(101)
  assert(registerCtl(alfa, idA), "fixture: rejestracja kontrolki")
  local res = logic.handleEcho("alfy", echoLine(idA), "szept")
  assert(res == "hide",
    "echo po dopełniaczu rozpoznane po drugiej probie celownikiem, jest: "
      .. tostring(res))

  -- --- celownik nadal wygrywa pierwsza proba (bez regresji) ---
  logic.controlEcho.clear()
  local alfa2 = mkContact("Alfa", "alfy", "alfie")
  logic.contacts = { alfa2 }
  local idB = wire.msgIdFromCounter(102)
  registerCtl(alfa2, idB)
  res = logic.handleEcho("alfie", echoLine(idB), "szept")
  assert(res == "hide", "echo po celowniku od razu schowane, jest: "
    .. tostring(res))

  -- --- jednorazowosc: drugie echo tego samego msgId zostaje widoczne ---
  res = logic.handleEcho("alfy", echoLine(idB), "szept")
  assert(res ~= "hide", "powtorne echo nie konsumuje dwa razy, jest: "
    .. tostring(res))

  -- --- wieloznacznosc dopełniacza nie wyprowadza miejscownika ---
  logic.controlEcho.clear()
  local g1 = mkContact("Gamma", "alfy", "alfie")
  local g2 = mkContact("Gama", "alfy", "alfi")
  logic.contacts = { g1, g2 }
  local idC = wire.msgIdFromCounter(103)
  registerCtl(g1, idC)
  res = logic.handleEcho("alfy", echoLine(idC), "szept")
  assert(res ~= "hide",
    "wieloznaczny dopełniacz nie uruchamia drugiej proby, jest: "
      .. tostring(res))

  -- --- nieznany dopełniacz: bez drugiej proby, echo widoczne ---
  logic.controlEcho.clear()
  logic.contacts = { mkContact("Alfa", "alfy", "alfie") }
  local idD = wire.msgIdFromCounter(104)
  registerCtl(logic.contacts[1], idD)
  res = logic.handleEcho("bety", echoLine(idD), "szept")
  assert(res ~= "hide", "nieznany dopełniacz zostaje widoczny, jest: "
    .. tostring(res))

  -- --- nosnik nadal wymuszony: druga proba nie zgadza sie na telepatie ---
  logic.controlEcho.clear()
  local t = mkContact("Alfa", "alfy", "alfie")
  t.bearer = "telepatia"
  logic.contacts = { t }
  local idE = wire.msgIdFromCounter(105)
  local metaT = {
    kind = "pair-accept", contactName = t.name,
    payload = string.upper(echoLine(idE)),
    recipient = t.genitive, bearer = "telepatia",
    epoch = logic.epochOf(t),
    characterGeneration = logic.characterGeneration(),
  }
  logic.controlEcho.register(logic.ctlKey(idE), metaT)
  res = logic.handleEcho("alfy", echoLine(idE), "szept")
  assert(res ~= "hide",
    "druga proba nie pomija kontroli nosnika (telepatia vs szept), jest: "
      .. tostring(res))

  -- --- kontakt bez miejscownika: druga proba nie zostaje wydana ---
  -- Rejestr zapisal pusty celownik (np. starszy zapis bez tego pola);
  -- dopełniacz jest jednoznaczny, ale wyprowadzony miejscownik jest pusty,
  -- wiec proba z pustym odbiorca nie jest wydawana wcale.
  logic.controlEcho.clear()
  local bare = mkContact("Alfa", "alfy", nil)
  logic.contacts = { bare }
  local idF = wire.msgIdFromCounter(106)
  registerCtl(bare, idF)
  local calls = 0
  local realMatch = logic.controlEcho.matchEcho
  logic.controlEcho.matchEcho = function(...)
    calls = calls + 1
    return realMatch(...)
  end
  res = logic.handleEcho("alfy", echoLine(idF), "szept")
  logic.controlEcho.matchEcho = realMatch
  assert(res ~= "hide",
    "pusty miejscownik nie daje ukrycia, jest: " .. tostring(res))
  assert(calls == 1,
    "pusty wyprowadzony miejscownik = jedna proba korelacji, jest: "
      .. tostring(calls))
end

return run
