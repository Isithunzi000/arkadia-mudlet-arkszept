-- Tozsamosc operacji przez cykl zycia (MP-02): echo kontrolne z pelnym
-- identity (payload, odbiorca, nosnik, epoka, generacja postaci), zadna
-- globalna "ostatnia wysylka" w korelacji, niejednoznacznosc pendingSends
-- uniewaznia obie korelacje zamiast nadpisywac, restart czysci wszystkie
-- rejestry. Norma: dg 4.2.2 (EchoTracker generacyjny, ambiguousPendingSends,
-- resetCharacterRuntime); korelacja echa kontrolnego bez epoki/generacji od
-- www 1.7.9 / dg 4.3.1 (2026-12-15). Runner: tests/lua/run.lua.
package.path = "./src/?.lua;./src/?/init.lua;" .. package.path

-- --- instalacja modulow jak w wrap XML / test_wire.lua (M2a) ---
local function loadCrypto(name)
  local chunk = assert(loadfile("src/arkszept/crypto_lua/" .. name))
  return chunk()
end
_G.arkszept = _G.arkszept or { crypto = {} }
_G.arkszept.crypto = _G.arkszept.crypto or {}
_G.arkszept.crypto.sha256 = _G.arkszept.crypto.sha256 or loadCrypto("sha256.lua")
_G.SHA256_MODULE = _G.SHA256_MODULE or setmetatable({}, { __index = function(_, k)
  return _G.arkszept.crypto.sha256[k] end })
_G.arkszept.crypto.hmac = _G.arkszept.crypto.hmac or loadCrypto("hmac.lua")
_G.HMAC_MODULE = _G.HMAC_MODULE or setmetatable({}, { __index = function(_, k)
  return _G.arkszept.crypto.hmac[k] end })
_G.arkszept.crypto.hkdf = _G.arkszept.crypto.hkdf or loadCrypto("hkdf.lua")
_G.arkszept.crypto.aes_gcm = _G.arkszept.crypto.aes_gcm or loadCrypto("aes_gcm.lua")
_G.arkszept.crypto.x25519 = _G.arkszept.crypto.x25519 or loadCrypto("x25519.lua")
_G.arkszept.base32 = _G.arkszept.base32 or assert(loadfile("src/arkszept/base32.lua"))()
_G.arkszept.utf8 = _G.arkszept.utf8 or assert(loadfile("src/arkszept/utf8.lua"))()

local originalLogic = package.loaded["arkszept.logic"]
local originalLogicPreload = package.preload["arkszept.logic"]
local originalTransport = package.loaded["arkszept.transport"]
local originalTransportPreload = package.preload["arkszept.transport"]
package.preload["arkszept.logic"] = nil

local tests = {}
local function test(name, fn) tests[#tests + 1] = { name = name, fn = fn } end
local function eq(a, b, msg)
  assert(a == b, (msg or "rownosc") .. ": " .. tostring(a) .. " ~= " .. tostring(b))
end
local function yes(v, msg) assert(v, msg or "oczekiwano wartosci prawdziwej") end
local function no(v, msg) assert(not v, msg or "oczekiwano wartosci falszywej") end
local function contains(value, needle)
  assert(string.find(tostring(value), needle, 1, true),
    tostring(value) .. " nie zawiera " .. needle)
end
local function upvalue(fn, name)
  local i = 1
  while true do
    local key, value = debug.getupvalue(fn, i)
    assert(key ~= nil, "brak upvalue " .. name)
    if key == name then return value, i end
    i = i + 1
  end
end
local function setUpvalue(fn, name, value)
  local _, i = upvalue(fn, name)
  debug.setupvalue(fn, i, value)
end
local function withGlobal(name, value, action)
  local old = _G[name]
  _G[name] = value
  local ok, err = pcall(action)
  _G[name] = old
  assert(ok, err)
end

local W = require("arkszept.wire")

local function fixture(configure)
  local f = { statuses = {}, persisted = 0, prints = {}, calls = {} }
  f.transport = {}
  function f.transport.sendFrameLines(...)
    f.calls[#f.calls + 1] = { kind = "frame", args = { ... } }
    local result = f.sendResult or
      { ok = true, status = "wyslano", sentLines = 1, totalLines = 1 }
    if f.onSend then f.onSend(...) end
    return result
  end
  function f.transport.sendConscious(...) return true end
  function f.transport.send(...) return true end
  package.loaded["arkszept.transport"] = f.transport
  package.loaded["arkszept.logic"] = nil
  local logic = require("arkszept.logic")
  assert(type(logic.sendText) == "function", "fixture: pelny modul logiki")
  f.logic = logic
  logic.contacts = {}
  logic.setStatus = function(text, kind) f.statuses[#f.statuses + 1] = { text = text, kind = kind } end
  logic.onContactsPersist = function() f.persisted = f.persisted + 1 end
  logic.printGame = function(text) f.prints[#f.prints + 1] = text end
  if configure then configure(f) end
  return f
end

local function contact(name)
  return {
    name = name or "Alfa", genitive = "alfy", dative = "alfie",
    history = {}, unseenCount = 0, encryptOut = true, bearer = "szept",
    machine = {
      state = "sparowany", peerCaps = 31, fp8 = { 0, 15, 255 },
      session = {
        active = function() return true end,
        seal = function() return { ok = true, frame = { "synthetic-frame" } } end,
      },
    },
  }
end

local function armoredLine(frame, msgId)
  local lines = W.armorPayload(frame, msgId)
  eq(#lines, 1, "ramka kontrolna ma jedna linie")
  return string.upper(lines[1])
end

-- --- pomocnicze: reset z prawdziwa ramka ---

local function resetClick(f, c)
  c.machine.clickResetNotify = function()
    return { ok = true, frame = W.buildResetNotifyFrame() }
  end
  return f.logic.doResetNotifyClick(c)
end

test("stare echo nie domyka nowej operacji: niejednoznacznosc klucza AAA", function()
  local f = fixture()
  local c = contact(); f.logic.contacts = { c }
  resetClick(f, c)
  resetClick(f, c)
  local line = armoredLine(W.buildResetNotifyFrame(), "AAA")
  eq(f.logic.handleEcho("alfie", line, "szept"), "keep-foreign",
    "dwa zywe wpisy tego samego payloadu = niejednoznacznosc, echo zostaje")
  yes(f.logic.controlEcho.has(f.logic.ctlKey("AAA")),
    "niejednoznacznosc niczego nie konsumuje")
end)

test("echo kontrolne domyka wylacznie wlasna operacje po payloadzie", function()
  local f = fixture()
  local c = contact(); f.logic.contacts = { c }
  resetClick(f, c) -- wpis 1: reset
  c.machine.incoming = true
  c.machine.clearIncomingOffer = function() return true end
  f.logic.doRejectClick(c) -- wpis 2: pair-reject (inny payload, ten sam klucz AAA)
  local rejectLine = armoredLine(W.buildPairRejectFrame(), "AAA")
  eq(f.logic.handleEcho("alfie", rejectLine, "szept"), "hide",
    "echo pair-reject domyka wylacznie wpis pair-reject")
  yes(f.logic.controlEcho.has(f.logic.ctlKey("AAA")),
    "wpis resetu pozostaje nietkniety po meczu rejectu")
  local resetLine = armoredLine(W.buildResetNotifyFrame(), "AAA")
  eq(f.logic.handleEcho("alfie", resetLine, "szept"), "hide",
    "pozniejsze echo resetu domyka wlasny wpis")
  no(f.logic.controlEcho.has(f.logic.ctlKey("AAA")), "oba wpisy zamkniete")
end)

test("echo kontrolne odrzuca zly odbiorce i zly nosnik", function()
  local f = fixture()
  local c = contact(); f.logic.contacts = { c }
  resetClick(f, c)
  local line = armoredLine(W.buildResetNotifyFrame(), "AAA")
  eq(f.logic.handleEcho("becie", line, "szept"), "keep-foreign",
    "odbiorca spoza kontekstu operacji nie meczy")
  eq(f.logic.handleEcho("alfie", line, "telepatia"), "keep-foreign",
    "nosnik spoza kontekstu operacji nie meczy")
  yes(f.logic.controlEcho.has(f.logic.ctlKey("AAA")),
    "wpis pozostaje po probach z obcym identity")
  eq(f.logic.handleEcho("alfie", line, "szept"), "hide",
    "poprawny identity meczy wlasny wpis")
end)

-- Norma www 1.7.9 / dg 4.3.1 (2026-12-15): korelacja echa kontrolnego
-- wylacznie po payload+odbiorca+nosnik; epoka sesji (re-pair) i generacja
-- postaci NIE biora udzialu — echo zawieszone nad konsola w chwili re-pair
-- lub reloginu zostaje zagluszone zamiast przecieknac jako obcy szyfrogram.
test("stare echo po re-pairze meczy wpis niezaleznie od epoki", function()
  local f = fixture()
  local c = contact(); f.logic.contacts = { c }
  resetClick(f, c)
  local line = armoredLine(W.buildResetNotifyFrame(), "AAA")
  c.machine.fp8 = { 9, 9, 9 } -- re-pair: inna epoka sesji
  eq(f.logic.handleEcho("alfie", line, "szept"), "hide",
    "zmiana epoki nie blokuje meczu wlasnego echa")
  no(f.logic.controlEcho.has(f.logic.ctlKey("AAA")),
    "wpis skonsumowany mimo zmiany epoki")
end)

test("stare echo po zmianie generacji postaci meczy wpis", function()
  local f = fixture()
  local c = contact(); f.logic.contacts = { c }
  resetClick(f, c)
  local line = armoredLine(W.buildResetNotifyFrame(), "AAA")
  f.logic.bumpCharacterGeneration()
  eq(f.logic.handleEcho("alfie", line, "szept"), "hide",
    "zmiana generacji nie blokuje meczu wlasnego echa")
  no(f.logic.controlEcho.has(f.logic.ctlKey("AAA")),
    "wpis skonsumowany mimo zmiany generacji")
end)

test("selektywny discard po operationId przy bledzie gry", function()
  local f = fixture()
  local c = contact(); f.logic.contacts = { c }
  resetClick(f, c)
  resetClick(f, c)
  local sentRefs = {}
  for _, call in ipairs(f.calls) do sentRefs[#sentRefs + 1] = call.args[5] end
  eq(#sentRefs, 2, "dwa transporty z sentRef")
  local genBefore = f.logic.characterGeneration()
  -- reczny zapis bledu gry dla pierwszej operacji (kolejnosc FIFO)
  f.logic.sendErrors.register(sentRefs[1],
    { recipient = "alfie", payload = "komenda-a", bearer = "szept" })
  yes(f.logic.handleSendError("generic", "szept"), "blad przypisany")
  yes(sentRefs[1].failed, "pierwsza operacja oznaczona failed")
  yes(f.logic.controlEcho.has(f.logic.ctlKey("AAA")),
    "druga operacja nadal zyje po selektywnym discardzie")
  eq(f.logic.characterGeneration(), genBefore, "blad nie rusza generacji")
end)

test("kolizja klucza pending uniewaznia obie korelacje zamiast nadpisywac", function()
  local f = fixture()
  local c = contact(); f.logic.contacts = { c }
  c.machine.session.seal = function()
    return { ok = true, frame = { "synthetic-frame" } }
  end
  -- wymuszamy ten sam msgId dla dwoch wysylek
  f.logic.msgIdOfFrame = function() return "K3F" end
  local r1 = f.logic.sendText(c, "pierwsza")
  local r2 = f.logic.sendText(c, "druga")
  yes(r1.ok and r2.ok, "obie wysylki udane")
  eq(r1.entry.status, "wyslano", "wynik pierwszej z transportu")
  eq(r2.entry.status, "wyslano", "wynik drugiej z transportu")
  local pending = upvalue(f.logic.handleEcho, "pendingSends")
  eq(pending["Alfa:K3F"], nil, "kolizja nie zostawia rekordu w pendingSends")
  yes(f.logic.ambiguousPendingSends.has("Alfa:K3F"),
    "klucz trafia do zbioru niejednoznacznosci")
  -- guard normy (rp handleEcho, index.ts:2070): wpis pod niejednoznacznym
  -- kluczem — nawet recznie wstawiony — nigdy nie zamyka sie echa
  pending["Alfa:K3F"] = { contactName = "Alfa", entry = r2.entry, timer = nil }
  local r = f.logic.handleEcho("alfie", "123ABDK3F-1", "szept")
  eq(r, "keep-foreign", "echo niejednoznacznego klucza niczego nie zamyka")
  yes(pending["Alfa:K3F"] ~= nil, "wpis pod niejednoznacznym kluczem nietkniety")
end)

test("klucz ponownie uzywalny po wygasnieciu niejednoznacznosci", function()
  local f = fixture()
  local c = contact(); f.logic.contacts = { c }
  c.machine.session.seal = function()
    return { ok = true, frame = { "synthetic-frame" } }
  end
  f.logic.msgIdOfFrame = function() return "M6A" end
  local timers = {}
  withGlobal("tempTimer", function(_, fn)
    timers[#timers + 1] = fn
    return #timers
  end, function()
    f.logic.sendText(c, "pierwsza")
    f.logic.sendText(c, "druga")
    yes(f.logic.ambiguousPendingSends.has("Alfa:M6A"), "kolizja zarejestrowana")
    eq(#timers >= 3, true, "timery: dwa pending + jeden ambiguity")
    timers[#timers]() -- wygaszenie niejednoznacznosci
    no(f.logic.ambiguousPendingSends.has("Alfa:M6A"),
      "po TTL klucz nie jest juz niejednoznaczny")
    f.logic.msgIdOfFrame = function() return "M6A" end
    local r3 = f.logic.sendText(c, "trzecia")
    yes(r3.ok, "trzecia wysylka udana")
    local pending = upvalue(f.logic.handleEcho, "pendingSends")
    yes(pending["Alfa:M6A"] ~= nil, "trzecia wysylka rejestruje korelacje")
    eq(f.logic.handleEcho("alfie", "123ABDM6A-1", "szept"), "hide",
      "echo trzeciej wysylki domyka wlasna korelacje")
  end)
end)

test("resetRuntime czysci wszystkie rejestry i uniewaznia generacje", function()
  local f = fixture()
  local c = contact(); f.logic.contacts = { c }
  resetClick(f, c) -- controlEcho
  f.logic.noticedEchoes.add("Alfa:XYZ") -- noticedEchoes
  f.logic.sendErrors.register({ probe = 1 }, { recipient = "alfie",
    payload = "x", bearer = "szept" }) -- sendErrors
  f.logic.ambiguousPendingSends.add("Alfa:AMB") -- ambiguity
  c.machine.session.seal = function()
    return { ok = true, frame = { "synthetic-frame" } }
  end
  f.logic.msgIdOfFrame = function() return "RST" end
  f.logic.sendText(c, "tekst") -- pendingSends
  local pending = upvalue(f.logic.handleEcho, "pendingSends")
  yes(next(pending) ~= nil, "pendingSends zasiane")
  local genBefore = f.logic.characterGeneration()
  f.logic.resetRuntime()
  eq(next(pending), nil, "pendingSends puste po resecie")
  -- Norma www 1.7.9 / dg 4.3.1: resetRuntime NIE czysci controlEcho
  -- (wpisy dojrzewaja do wlasnego timeoutu; relogin nie wolno przepuszczac
  -- szyfrogramu) — odwrotnie niz pozostale rejestry.
  yes(f.logic.controlEcho.has(f.logic.ctlKey("AAA")),
    "controlEcho nietkniety przez resetRuntime")
  no(f.logic.noticedEchoes.has("Alfa:XYZ"), "noticedEchoes puste")
  no(f.logic.ambiguousPendingSends.has("Alfa:AMB"), "ambiguousPendingSends puste")
  eq(f.logic.sendErrors.matchError("szept"), nil, "sendErrors puste")
  eq(f.logic.characterGeneration(), genBefore + 1, "generacja rosnie")
  local line = armoredLine(W.buildResetNotifyFrame(), "AAA")
  eq(f.logic.handleEcho("alfie", line, "szept"), "hide",
    "echo po resecie meczy ocalały wpis, nie przecieka jako obce")
end)

test("wiring sprzata wszystkie rejestry przy wyjsciu i deinstalacji", function()
  local src = read_wiring()
  local _, nExit = string.gsub(src, "onSysExitEvent", "onSysExitEvent")
  yes(nExit >= 1, "handler wyjscia istnieje")
  local body = string.match(src, "local function onSysExitEvent%(%).-\nend")
  yes(body, "cialo onSysExitEvent")
  contains(body, "resetRuntime", "wyjscie czysci przez logic.resetRuntime")
  local un = string.match(src, "local function onSysUninstallPackage%(.-\nend")
  yes(un, "cialo onSysUninstallPackage")
  contains(un, "resetRuntime", "deinstalacja czysci przez logic.resetRuntime")
  no(string.find(src, "sendErrors.clear()", 1, true),
    "zadne lokalne czyszczenie sendErrors poza resetRuntime")
end)

function read_wiring()
  local fh = assert(io.open("src/arkszept/wiring.lua", "rb"))
  local s = fh:read("*a")
  fh:close()
  return s
end

local ok, err = xpcall(function()
  for _, t in ipairs(tests) do
    local testOk, testErr = pcall(t.fn)
    if not testOk then error(t.name .. ": " .. tostring(testErr), 0) end
    print("PASS operation-identity/" .. t.name)
  end
end, function(e) return e end)
package.loaded["arkszept.logic"] = originalLogic
package.preload["arkszept.logic"] = originalLogicPreload
package.loaded["arkszept.transport"] = originalTransport
package.preload["arkszept.transport"] = originalTransportPreload
assert(ok, err)
print("OPERATION IDENTITY OK: " .. #tests .. " grup")

return function() end
