-- Granice logiki: rzadkie wejscia, bledy zaleznosci i kontrolowane timery.
-- Testy nie uruchamiaja macierzy natywnych ani przegladarkowych.
package.path = "./src/?.lua;./src/?/init.lua;" .. package.path

local originalLogic = package.loaded["arkszept.logic"]
local originalLogicPreload = package.preload["arkszept.logic"]
local originalTransport = package.loaded["arkszept.transport"]
local originalWire = package.loaded["arkszept.wire"]
local originalWirePreload = package.preload["arkszept.wire"]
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
  assert(string.find(tostring(value), needle, 1, true), tostring(value) .. " nie zawiera " .. needle)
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
local function withUpvalue(fn, name, value, action)
  local old, i = upvalue(fn, name)
  debug.setupvalue(fn, i, value)
  local ok, err = pcall(action)
  debug.setupvalue(fn, i, old)
  assert(ok, err)
end
local function withGlobal(name, value, action)
  local old = _G[name]
  _G[name] = value
  local ok, err = pcall(action)
  _G[name] = old
  assert(ok, err)
end
local function withModule(name, loaded, preload, action)
  local oldLoaded, oldPreload = package.loaded[name], package.preload[name]
  package.loaded[name], package.preload[name] = loaded, preload
  local ok, err = pcall(action)
  package.loaded[name], package.preload[name] = oldLoaded, oldPreload
  assert(ok, err)
end

local function fixture(configure)
  local f = { statuses = {}, persisted = 0, prints = {}, calls = {}, timers = {}, killed = {} }
  f.transport = {}
  function f.transport.sendFrameLines(...)
    f.calls[#f.calls + 1] = { kind = "frame", args = { ... } }
    local result = f.sendResult or { ok = true }
    if f.onSend then f.onSend(...) end
    return result
  end
  function f.transport.sendConscious(...)
    f.calls[#f.calls + 1] = { kind = "conscious", args = { ... } }
    if f.onConscious then f.onConscious(...) end
    if f.consciousResult ~= nil then return f.consciousResult end
    return true
  end
  function f.transport.send(...)
    f.calls[#f.calls + 1] = { kind = "send", args = { ... } }
    return true
  end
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
    name = name or "Alfa", genitive = "alfa", dative = "alfie",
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

local function withMissingDependency(name, action)
  withModule(name, nil, function() error("synthetic unavailable " .. name) end, action)
end

test("modul zwraca jawny sentinel przy braku kazdej wymaganej zaleznosci", function()
  withMissingDependency("arkszept.wire", function()
    package.loaded["arkszept.logic"] = nil
    local logic = require("arkszept.logic")
    contains(logic._error, "brak arkszept.wire lub arkszept.transport")
  end)
  package.loaded["arkszept.wire"] = originalWire
  withMissingDependency("arkszept.transport", function()
    package.loaded["arkszept.logic"] = nil
    local logic = require("arkszept.logic")
    contains(logic._error, "brak arkszept.wire lub arkszept.transport")
  end)
end)

test("normalizacja nazw i prezentacja powodow obsluguja wszystkie odmowy", function()
  local f = fixture()
  eq(f.logic.normalizeName(nil), nil)
  eq(f.logic.normalizeName("   "), nil)
  eq(f.logic.normalizeName(" Alfa9 "), nil)
  eq(f.logic.normalizeName("  aLFA  "), "Alfa")
  eq(f.logic.humanizeSealReason(nil), "nieznany błąd")
  eq(f.logic.humanizeSealReason("sesja zamknieta"), "sesja została zamknięta")
  eq(f.logic.humanizeSealReason("inny powod"), "inny powod")
end)

test("aktywnosc sesji rozroznia brak closure i jawne wartosci logiczne", function()
  local f = fixture()
  eq(f.logic.sessionActive(nil), false)
  eq(f.logic.sessionActive({}), false)
  eq(f.logic.sessionActive({ active = true }), true)
  eq(f.logic.sessionActive({ active = false }), false)
  eq(f.logic.sessionActive({ active = function() return true end }), true)
  eq(f.logic.sessionActive({ active = function() return nil end }), false)
end)

test("martwy adapter framePlain zostal usuniety strukturalnie", function()
  local file = assert(io.open("src/arkszept/logic.lua", "rb"))
  local source = file:read("*a")
  file:close()
  no(string.find(source, "local function framePlain(", 1, true),
    "osierocony framePlain nadal istnieje")
end)

test("oferta parowania obsluguje bramki keygen odmowe i transport", function()
  local f = fixture()
  eq(f.logic.doPairClick(nil), nil)
  eq(f.logic.doPairClick({}), nil)
  local c = contact(); c.dative = nil
  local frame, gate = f.logic.doPairClick(c)
  eq(frame, nil); contains(gate, "Brakuje form")

  local stirred = 0
  f.logic.stirEntropy = function(value) stirred = stirred + 1; eq(value, "pair") end
  c = contact()
  function c.machine:clickPair() error("KEYGEN") end
  eq(f.logic.doPairClick(c), nil)
  contains(f.statuses[#f.statuses].text, "Nie udało się wygenerować kluczy")

  c = contact()
  function c.machine:clickPair() return { ok = false, reason = "sesja zamknieta" } end
  eq(f.logic.doPairClick(c), nil)
  contains(f.statuses[#f.statuses].text, "sesja została zamknięta")

  c = contact()
  function c.machine:clickPair() return nil end
  eq(f.logic.doPairClick(c), nil)
  contains(f.statuses[#f.statuses].text, "Wysyłanie oferty")

  c = contact()
  function c.machine:clickPair() return { frame = { 1 } } end
  f.sendResult = { ok = false, reason = "brak celu" }
  eq(f.logic.doPairClick(c), nil)
  contains(f.statuses[#f.statuses].text, "Nie wysłano: brak celu")

  f.sendResult = { ok = true }
  eq(f.logic.doPairClick(c)[1], 1)
  eq(stirred, 5)
end)

test("anulowanie i akceptacja parowania maja komplet negatywow", function()
  local f = fixture()
  eq(f.logic.doCancelPairOfferClick(nil), nil)
  eq(f.logic.doCancelPairOfferClick({}), nil)
  local c = contact()
  c.machine.cancelPairOffer = function() return nil end
  eq(f.logic.doCancelPairOfferClick(c), nil)
  c.machine.cancelPairOffer = function() return { ok = false, reason = "brak oferty" } end
  eq(f.logic.doCancelPairOfferClick(c), nil)
  contains(f.statuses[#f.statuses].text, "brak oferty")
  c.machine.cancelPairOffer = function() return { ok = true } end
  eq(f.logic.doCancelPairOfferClick(c), true)

  eq(f.logic.doAcceptClick(nil), nil)
  eq(f.logic.doAcceptClick({}), nil)
  c = contact(); c.dative = ""
  local frame, gate = f.logic.doAcceptClick(c)
  eq(frame, nil); contains(gate, "Brakuje form")
  c = contact()
  function c.machine:clickAccept() error("KEYGEN") end
  eq(f.logic.doAcceptClick(c), nil)
  c = contact()
  function c.machine:clickAccept() return { ok = false, reason = "self-pair zakazany" } end
  eq(f.logic.doAcceptClick(c), nil)
  contains(f.statuses[#f.statuses].text, "z samym sobą")
  c = contact()
  function c.machine:clickAccept() return nil end
  eq(f.logic.doAcceptClick(c), nil)
  eq(c.desync, false)
  c = contact(); c.desync = true
  function c.machine:clickAccept() return { frame = { 2 } } end
  f.sendResult = { ok = false, reason = "offline" }
  eq(f.logic.doAcceptClick(c), nil)
  f.sendResult = { ok = true }
  eq(f.logic.doAcceptClick(c)[1], 2)
  eq(c.desync, false)
end)

test("odrzucenie unpair i reset obsluguja puste ramki oraz bledy gry", function()
  local f = fixture()
  eq(f.logic.doRejectClick(nil), nil)
  eq(f.logic.doRejectClick({}), nil)
  local c = contact()
  eq(f.logic.doRejectClick(c), nil)
  c.machine.incoming = { 1 }
  c.machine.clearIncomingOffer = function() c.machine.incoming = nil end
  f.sendResult = { ok = false, reason = "brak" }
  eq(f.logic.doRejectClick(c), nil)
  c.machine.incoming = { 1 }
  f.sendResult = { ok = true }
  yes(f.logic.doRejectClick(c) ~= nil)
  contains(f.statuses[#f.statuses].text, "Wysyłanie odrzucenia")

  eq(f.logic.doUnpairClick(nil), nil)
  eq(f.logic.doUnpairClick({}), nil)
  c = contact(); c.dative = nil
  eq(f.logic.doUnpairClick(c), nil)
  c = contact()
  function c.machine:clickUnpair() return {} end
  eq(f.logic.doUnpairClick(c), nil)
  eq(c.desync, false)
  c = contact()
  function c.machine:clickUnpair() return { frame = { 3 } } end
  f.logic.msgIdOfFrame = function() return "MSG" end
  f.sendResult = { ok = false, reason = "offline" }
  eq(f.logic.doUnpairClick(c), nil)
  f.sendResult = { ok = true }
  eq(f.logic.doUnpairClick(c)[1], 3)
  eq(#c.history, 1, "tylko skuteczny UNPAIR dopisuje historie")

  eq(f.logic.doResetNotifyClick(nil), nil)
  eq(f.logic.doResetNotifyClick({}), nil)
  c = contact(); c.dative = nil
  eq(f.logic.doResetNotifyClick(c), nil)
  c = contact()
  function c.machine:clickResetNotify() return {} end
  eq(f.logic.doResetNotifyClick(c), nil)
  c = contact()
  function c.machine:clickResetNotify() return { frame = { 4 } } end
  f.sendResult = { ok = false, reason = "offline" }
  eq(f.logic.doResetNotifyClick(c), nil)
  f.sendResult = { ok = true }
  eq(f.logic.doResetClick, nil)
  eq(f.logic.doResetNotifyClick(c)[1], 4)
end)

test("warunek akceptacji rozstrzyga skrzyzowanie i pierwszenstwo", function()
  local f = fixture()
  eq(f.logic.canAcceptOffer(nil), false)
  eq(f.logic.canAcceptOffer({}), false)
  local c = contact()
  c.machine.incoming = nil
  eq(f.logic.canAcceptOffer(c), false)
  c.machine.incoming = { 2 }
  eq(f.logic.canAcceptOffer(c), true)
  c.machine.state = "oczekuje"
  c.machine.pendingCount = function() return 0 end
  eq(f.logic.canAcceptOffer(c), true)
  c.machine.pendingCount = function() return 1 end
  c.machine.pending = { { pub = { 1 } } }
  eq(f.logic.canAcceptOffer(c), false)
  c.machine.pending[1].pub = { 3 }
  eq(f.logic.canAcceptOffer(c), true)
end)

test("legacy i purge zwalniaja zasoby bez wymaganego hooka", function()
  local f = fixture()
  f.logic.noteLegacyVersion(nil)
  f.logic.noteLegacyVersion({})
  local c = contact()
  f.logic.noteLegacyVersion(c)
  eq(#c.history, 1)
  contains(c.history[1].text, "starszej wersji")
  local purge = upvalue(f.logic.noteLegacyVersion, "purgeEntry")
  purge(nil)
  local image = { path = "synthetic" }
  local entry = { image = image, payload = { 1 } }
  purge(entry)
  eq(entry.image, nil); eq(entry.payload, nil)
  local purged = 0
  f.logic.onImagePurge = function(value) eq(value, image); purged = purged + 1; error("IGNORED") end
  purge({ image = image })
  eq(purged, 1)
end)

test("ramki kontrolne rozrozniaja wszystkie odpowiedzi maszyny", function()
  local f = fixture()
  f.logic.handleControlFrame2(nil, {}, {})
  f.logic.handleControlFrame2({}, {}, {})
  f.logic.handleControlFrame2(contact(), {}, nil)
  local c = contact(); c.name = "Alfa"
  c.machine.rxOffer = function() return { crossed = true, canAccept = false } end
  f.logic.handleControlFrame2(c, {}, { kind = "offer", caps = 1 })
  eq(#c.history, 2); eq(#f.prints, 1)
  c.machine.rxOffer = function() return { crossed = false, canAccept = true } end
  f.logic.printGame = nil
  f.logic.handleControlFrame2(c, {}, { kind = "offer" })
  eq(#c.history, 3)

  c.machine.rxAccept = function() return { kind = "ignored" } end
  f.logic.handleControlFrame2(c, {}, { kind = "accept" })
  eq(#c.history, 3)
  c.machine.rxAccept = function() return { kind = "repaired" } end
  f.logic.isActiveContact = function() return true end
  f.logic.handleControlFrame2(c, {}, { kind = "accept" })
  contains(c.history[#c.history].text, "Ponowne parowanie")
  eq(c.history[#c.history].kind, "info")
  c.machine.rxAccept = function() return { kind = "paired" } end
  f.logic.isActiveContact = nil
  f.logic.handleControlFrame2(c, {}, { kind = "accept" })
  eq(c.history[#c.history].kind, "success")

  c.machine.rxReject = function() return { kind = "ignored" } end
  local before = #c.history
  f.logic.handleControlFrame2(c, {}, { kind = "reject" })
  eq(#c.history, before)
  c.machine.rxReject = function() return { kind = "rejected" } end
  f.logic.handleControlFrame2(c, {}, { kind = "reject" })
  contains(c.history[#c.history].text, "Odrzucono")

  c.machine.rxResetNotify = function() return { kind = "noop" } end
  before = #c.history
  f.logic.handleControlFrame2(c, {}, { kind = "reset" })
  eq(#c.history, before)
  c.machine.rxResetNotify = function() return { kind = "reset" } end
  c.desync = true
  f.logic.handleControlFrame2(c, {}, { kind = "reset" })
  eq(c.desync, false)
  f.logic.handleControlFrame2(c, {}, { kind = "unknown" })
end)

test("desync zdalne kasowanie i epoka zachowuja izolacje wpisow", function()
  local f = fixture()
  f.logic.printGame = nil
  f.logic.reportDesync(nil)
  local c = contact()
  f.logic.printGame = function(text) f.prints[#f.prints + 1] = text end
  f.logic.reportDesync(c)
  eq(c.desync, true); eq(#c.history, 1)
  f.logic.isActiveContact = function() return true end
  f.logic.reportDesync(c)
  eq(f.statuses[#f.statuses].kind, "error")

  f.logic.deleteIncoming(nil, "A", 1)
  f.logic.deleteIncoming({}, "A", 1)
  c = contact(); c.unseenCount = 9
  c.history = {
    { dir = "out", msgId = "A" },
    { dir = "in", msgId = "B" },
    { dir = "in", msgId = "A", epoch = 1 },
  }
  f.logic.deleteIncoming(c, "A", 2)
  eq(c.history[3].kind, nil)
  f.logic.deleteIncoming(c, "A", 1)
  eq(c.history[3].kind, "deleted"); eq(c.unseenCount, 3)
  f.logic.deleteIncoming(c, "BRAK", nil)

  eq(f.logic.epochOf(nil), nil)
  eq(f.logic.epochOf({ machine = { fp8 = true } }), nil)
  eq(f.logic.epochOf(contact()), "000fff")
  eq(f.logic.epochOf({ machine = { fp8 = { 1, false, 2 } } }), "010002")
end)

test("historia formy podpowiedzi i komendy maja pelne warianty puste", function()
  local f = fixture()
  local c = contact(); c.history = {}; c.unseenCount = nil
  f.logic.appendHistory(c, { dir = "in" })
  eq(c.unseenCount, 1)
  f.logic.isConversationVisible = function() return true end
  local changed = 0
  f.logic.onHistoryChanged = function(value) eq(value, c); changed = changed + 1 end
  f.logic.appendHistory(c, { dir = "out" })
  eq(c.unseenCount, 1); eq(changed, 1)

  eq(#f.logic.missingForms(nil, "szept"), 1)
  eq(#f.logic.missingForms(nil, "telepatia"), 1)
  eq(#f.logic.missingForms(nil, "tele"), 1)
  eq(#f.logic.missingForms(contact(), "inny"), 0)
  c = contact(); c.name = nil; c.dative = ""
  local ok, msg = f.logic.gateForms(c, "szept", nil)
  eq(ok, false); contains(msg, "?")
  c = contact()
  ok, msg = f.logic.gateForms(c, "szept", "kontekst")
  eq(ok, true); eq(msg, nil)

  eq(f.logic.pairTooltip(nil), "")
  eq(f.logic.pairTooltip({}), "")
  c = contact(); c.desync = true
  contains(f.logic.pairTooltip(c), "nowe klucze")
  c.desync = false
  contains(f.logic.pairTooltip(c), "stare przestaną")
  c.machine.state = "oczekuje"
  contains(f.logic.pairTooltip(c), "Ustal")

  contains(f.logic.noticeText(nil, { 1 }, true), "")
  contains(f.logic.noticeText(nil, { 1 }, false), "")
  eq(f.logic.whisperCommand(nil), "szepcz ")
  eq(f.logic.whisperCommand({ name = "Alfa", dative = "" }), "szepcz Alfa")
  eq(f.logic.whisperCommand({ name = "Alfa", dative = "alfie" }), "szepcz alfie")
end)

test("nazwa gracza zegar identyfikator i timery maja fallbacki", function()
  local f = fixture()
  setUpvalue(f.logic.playerName, "playerNameCached", "Zapamietana")
  eq(f.logic.playerName(), "Zapamietana")
  setUpvalue(f.logic.playerName, "playerNameCached", nil)
  local printed = {}
  withGlobal("gmcp", { Char = { Name = { name = "Gracz" } } }, function()
    eq(f.logic.playerName(), "Gracz")
    eq(f.logic.playerName(), "Gracz")
  end)
  for _, value in ipairs({ false, {}, { Char = {} }, { Char = { Name = {} } },
      { Char = { Name = { name = "" } } }, { Char = { Name = { name = 7 } } } }) do
    setUpvalue(f.logic.playerName, "playerNameCached", nil)
    withGlobal("gmcp", value or nil, function()
      withGlobal("print", function(text) printed[#printed + 1] = text end, function()
        eq(f.logic.playerName(), "_wspolny")
      end)
    end)
  end
  eq(#printed, 6)

  withGlobal("getEpoch", function() return 1.25 end, function() eq(f.logic.nowMs(), 1250) end)
  withGlobal("getEpoch", nil, function() eq(f.logic.nowMs(), os.time() * 1000) end)

  local wireStub = {
    parseFrame2 = function() return nil end,
    msgIdFromCounter = function(value) return "ID" .. value end,
  }
  withUpvalue(f.logic.msgIdOfFrame, "wire", wireStub, function()
    eq(f.logic.msgIdOfFrame({}), "AAA")
    wireStub.parseFrame2 = function() return { type = "other", counter = 2 } end
    eq(f.logic.msgIdOfFrame({}), "AAA")
    wireStub.parseFrame2 = function() return { type = "msg" } end
    eq(f.logic.msgIdOfFrame({}), "AAA")
    wireStub.parseFrame2 = function() return { type = "msg", counter = 7 } end
    eq(f.logic.msgIdOfFrame({}), "ID7")
  end)

  local later = upvalue(f.logic.sendText, "later")
  local sooner = upvalue(f.logic.handleSendError, "sooner")
  withGlobal("tempTimer", nil, function() eq(later(function() end, 500), nil) end)
  local timerCallback
  withGlobal("tempTimer", function(seconds, callback)
    eq(seconds, 0.5); timerCallback = callback; return 17
  end, function()
    eq(later(function() timerCallback = "called" end, 500), 17)
    timerCallback(); eq(timerCallback, "called")
  end)
  sooner(nil)
  withGlobal("killTimer", nil, function() sooner(17) end)
  withGlobal("killTimer", function(id) eq(id, 17); error("IGNORED") end, function() sooner(17) end)
end)

test("lookup kontaktow i kluczy pending rozstrzyga niejednoznacznosc", function()
  local f = fixture()
  eq(f.logic.findContactByName("Alfa"), nil)
  eq(f.logic.findContactCi(nil), nil)
  local a = contact("Alfa"); a.genitive = "alfy"; a.dative = "alfie"
  local b = contact("Beta"); b.genitive = "bety"; b.dative = "alfie"
  f.logic.contacts = { a, b }
  eq(f.logic.findContactByName("Alfa"), a)
  eq(f.logic.findContactByName("Brak"), nil)
  eq(f.logic.findContactCi("ALFA"), a)
  eq(f.logic.findContactCi("brak"), nil)
  eq(f.logic.pendingKey("Alfa", "MSG"), "Alfa:MSG")
  eq(f.logic.ctlKey(nil), "ctl:nil")

  local resolve = upvalue(f.logic.handleEcho, "resolvePendingKey")
  eq(resolve("MSG", "  ALFY "), "Alfa:MSG")
  eq(resolve("MSG", " ALFIE "), "Beta:MSG", "kolizja form daje ostatni kontakt z listy")
  setUpvalue(f.logic.handleEcho, "pendingSends", {
    ["Alfa:MSG"] = {}, ["Beta:MSG"] = {}, ["Alfa:INNY"] = {},
  })
  eq(resolve("MSG", "nieznany"), nil)
  setUpvalue(f.logic.handleEcho, "pendingSends", { ["Alfa:MSG"] = {}, ["Alfa:INNY"] = {} })
  eq(resolve("MSG", "nieznany"), "Alfa:MSG")
  setUpvalue(f.logic.handleEcho, "pendingSends", {})
  eq(resolve("MSG", nil), nil)
end)

test("callback dostarczenia kontrolki obsluguje kazdy rodzaj akcji", function()
  local f = fixture()
  local delivered = upvalue(f.logic.controlEcho.matchEcho, "onDelivered")
  local resolved, deleted = {}, 0
  f.logic.mcDelLegDelivered = function(meta) deleted = deleted + 1; eq(meta.kind, "mc-del-leg") end
  delivered({ kind = "mc-del-leg", resolve = function(value) resolved[#resolved + 1] = value end })
  eq(deleted, 1); eq(resolved[1], true)
  delivered({ kind = "del", resolve = function(value) resolved[#resolved + 1] = value end })
  eq(resolved[2], true)
  delivered({ kind = "wipe" })
  delivered(nil)

  local c = contact("Alfa"); f.logic.contacts = { c }
  delivered({ kind = "pair-offer", contactName = "Alfa" })
  eq(#c.history, 1); eq(#f.prints, 1)
  delivered({ kind = "pair-offer", contactName = "Brak" })
  contains(f.statuses[#f.statuses].text, "Brak")
  delivered({ kind = "pair-offer" })
  delivered({ kind = "pair-accept", contactName = "Alfa" })
  eq(c.history[#c.history].kind, "success")
  delivered({ kind = "pair-accept" })
  f.logic.printGame = nil
  delivered({ kind = "pair-reject", contactName = "Alfa" })
  eq(#c.history, 3)
  delivered({ kind = "pair-reject", contactName = "Brak" })
  delivered({ kind = "pair-reject" })
  delivered({ kind = "react" })
  contains(f.statuses[#f.statuses].text, "Żądanie dostarczone")
end)

test("timeout kontrolki zachowuje historie i status kazdej akcji", function()
  local f = fixture()
  local serial = 0
  local function fire(meta)
    local callback
    serial = serial + 1
    withGlobal("tempTimer", function(_, fn) callback = fn; return serial end, function()
      f.logic.controlEcho.register("ctl:test" .. serial, meta)
    end)
    assert(type(callback) == "function")
    callback()
    callback()
  end
  local resolved = {}
  fire({ kind = "mc-del-leg", resolve = function(v) resolved[#resolved + 1] = v end })
  fire({ kind = "del", resolve = function(v) resolved[#resolved + 1] = v end })
  eq(resolved[1], false); eq(resolved[2], false); eq(#resolved, 2)
  fire({ kind = "wipe" })
  fire(nil)

  local c = contact("Alfa"); f.logic.contacts = { c }
  fire({ kind = "pair-offer", contactName = "Alfa" })
  eq(#c.history, 1); eq(c.history[1].kind, "error")
  fire({ kind = "pair-offer" })
  fire({ kind = "pair-accept", contactName = "Alfa" })
  eq(#c.history, 2)
  fire({ kind = "pair-accept" })
  fire({ kind = "pair-reject", contactName = "Alfa" })
  fire({ kind = "pair-reject" })
  fire({ kind = "react" })
  contains(f.statuses[#f.statuses].text, "Żądanie wysłane")
end)

test("blad gry obsluguje kontrolki pair i przywracanie DELETE", function()
  local f = fixture()
  local current
  setUpvalue(f.logic.handleSendError, "sendErrors", {
    matchError = function(bearer) f.lastBearer = bearer; return current end,
  })
  local discarded = {}
  setUpvalue(f.logic.handleSendError, "controlEcho", {
    discard = function(id) discarded[#discarded + 1] = id end,
  })
  eq(f.logic.handleSendError("offline", nil), false)
  eq(f.lastBearer, "szept")

  local resolved = {}
  current = { contactName = "Alfa", ctrl = "del-leg", resolve = function(v) resolved[#resolved + 1] = v end }
  eq(f.logic.handleSendError("offline", "telepatia"), true)
  eq(resolved[#resolved], false); eq(f.lastBearer, "telepatia")

  local c = contact("Alfa"); f.logic.contacts = { c }
  local failed = 0
  function c.machine:clickPairFailed() failed = failed + 1 end
  current = { contactName = "Alfa", ctrl = "pair-offer" }
  eq(f.logic.handleSendError("generic", "szept"), true)
  eq(failed, 1); eq(#c.history, 1)
  current = { contactName = "Brak", ctrl = "pair-offer" }
  eq(f.logic.handleSendError("generic", "szept"), true)
  c.machine = nil
  current = { contactName = "Alfa", ctrl = "pair-offer" }
  eq(f.logic.handleSendError("generic", "szept"), true)

  c = contact("Alfa"); f.logic.contacts = { c }
  current = { contactName = "Alfa", ctrl = "pair-accept" }
  eq(f.logic.handleSendError("generic", "szept"), true)
  eq(#c.history, 1)
  current = { contactName = "Brak", ctrl = "pair-accept" }
  eq(f.logic.handleSendError("generic", "szept"), true)

  local entry = { text = "wpis" }
  current = { contactName = "Alfa", ctrl = "del", entry = entry,
    entryRemovedByDelete = false }
  eq(f.logic.handleSendError("generic", "szept"), true)
  current = { contactName = "Brak", ctrl = "del", entry = entry,
    entryRemovedByDelete = true }
  eq(f.logic.handleSendError("generic", "szept"), true)
  current = { contactName = "Alfa", ctrl = "del", entryRemovedByDelete = true }
  eq(f.logic.handleSendError("generic", "szept"), true)

  c.history = { entry }; c.unseenCount = 0
  current = { contactName = "Alfa", ctrl = "del", entry = entry,
    entryRemovedByDelete = true, entryIndex = 1 }
  eq(f.logic.handleSendError("generic", "szept"), true)
  eq(#c.history, 1); eq(current.entryRemovedByDelete, true)

  for _, index in ipairs({ false, 0, 99 }) do
    c.history = {}
    current = { contactName = "Alfa", ctrl = "del", entry = entry,
      entryRemovedByDelete = true, entryIndex = index, msgId = "MSG" }
    eq(f.logic.handleSendError("generic", "szept"), true)
    eq(c.history[1], entry); eq(current.entryRemovedByDelete, false)
  end
  for _, ctrl in ipairs({ "wipe", "unpair", "pair-reject" }) do
    current = { contactName = "Alfa", ctrl = ctrl,
      resolve = function(v) resolved[#resolved + 1] = v end }
    eq(f.logic.handleSendError("generic", "szept"), true)
    eq(resolved[#resolved], false)
  end
  yes(#discarded >= 7)
end)

test("blad gry rozstrzyga nogi multicast i zwykle pending", function()
  local f = fixture()
  local current
  setUpvalue(f.logic.handleSendError, "sendErrors", { matchError = function() return current end })
  setUpvalue(f.logic.handleSendError, "controlEcho", { discard = function() end })
  local c = contact("Alfa"); f.logic.contacts = { c }
  local aggregated, done = 0, {}
  local plainDone, plainValue = 0, "untouched"
  f.logic.mcAggregate = function(entry) aggregated = aggregated + 1; eq(entry.text, "grupa") end
  local entry = { text = "grupa" }
  local mcLeg = { name = "Beta", status = "delivered" }
  local killed = 0
  setUpvalue(f.logic.handleSendError, "pendingSends", {
    ["Beta:MSG"] = { entry = entry, mcLeg = mcLeg, timer = 4, viewName = "Host",
      onDone = function(value) done[#done + 1] = value end },
    ["Inny:MSG"] = { entry = {} },
  })
  withGlobal("killTimer", function(id) eq(id, 4); killed = killed + 1 end, function()
    current = { contactName = "Beta", entry = entry, mcLeg = mcLeg }
    eq(f.logic.handleSendError("offline", "szept"), true)
  end)
  eq(mcLeg.status, "failed"); eq(mcLeg.reason, "offline")
  eq(aggregated, 1); eq(killed, 1); eq(done[1].name, "Beta")

  mcLeg = { name = "Beta" }
  current = { contactName = "Beta", entry = entry, mcLeg = mcLeg }
  setUpvalue(f.logic.handleSendError, "pendingSends", {
    ["Beta:MSG"] = { entry = entry, mcLeg = mcLeg },
  })
  eq(f.logic.handleSendError("nieznany", "szept"), true)
  eq(mcLeg.reason, "zła forma albo offline")

  entry = { text = "solo", status = "pending" }
  current = { contactName = "Alfa", entry = entry }
  setUpvalue(f.logic.handleSendError, "pendingSends", {
    ["Alfa:MSG"] = { entry = entry, onDone = function(value)
      plainDone = plainDone + 1; plainValue = value
    end },
  })
  eq(f.logic.handleSendError("inactive", "telepatia"), true)
  eq(entry.status, "failed"); eq(c.history[#c.history].kind, "error")
  eq(plainDone, 1); eq(plainValue, nil)

  entry = { text = "solo2" }
  current = { contactName = "Brak", entry = entry }
  setUpvalue(f.logic.handleSendError, "pendingSends", {})
  eq(f.logic.handleSendError("nieznany", "szept"), true)
  contains(f.statuses[#f.statuses].text, "sprawdź formy")
  current = { contactName = "Brak", ctrl = "react" }
  eq(f.logic.handleSendError("generic", "szept"), true)
end)

test("echo ukrywa kontrolki i pending oraz zachowuje obce ramki", function()
  local f = fixture()
  local echoCalls = {}
  setUpvalue(f.logic.handleEcho, "sendErrors", {
    matchEcho = function(value) echoCalls[#echoCalls + 1] = value end,
  })
  local notices = { values = {}, hasValue = false }
  setUpvalue(f.logic.handleEcho, "noticedEchoes", {
    add = function(id) notices.values[#notices.values + 1] = id end,
    has = function() return notices.hasValue end,
  })
  local controlMatch = false
  setUpvalue(f.logic.handleEcho, "controlEcho", {
    matchEcho = function() return controlMatch end,
  })
  eq(f.logic.handleEcho(nil, nil, nil), "keep")
  eq(echoCalls[1].bearer, "szept"); eq(echoCalls[1].recipient, "")
  eq(f.logic.handleEcho("Alfa", "zwykly tekst", "telepatia"), "keep")
  local marker = require("arkszept.wire").MARKER2
  eq(f.logic.handleEcho("Alfa", marker .. "X", "szept"), "keep-foreign")

  controlMatch = true
  eq(f.logic.handleEcho("Alfa", "  " .. string.lower(marker .. "MSG") .. "  ", "szept"), "hide")
  eq(notices.values[#notices.values], "MSG")
  controlMatch = false
  notices.hasValue = true
  eq(f.logic.handleEcho("Alfa", marker .. "MSG", "szept"), "hide")
  notices.hasValue = false
  eq(f.logic.handleEcho("Alfa", marker .. "MSG", "szept"), "keep-foreign")

  local c = contact("Alfa"); c.genitive = "alfy"; f.logic.contacts = { c }
  local entry = { status = "pending" }
  local killed, completed = 0, 0
  setUpvalue(f.logic.handleEcho, "pendingSends", {
    ["Alfa:MSG"] = { entry = entry, timer = 9, onDone = function() completed = completed + 1 end },
  })
  withGlobal("killTimer", function(id) eq(id, 9); killed = killed + 1 end, function()
    eq(f.logic.handleEcho(" alfy ", marker .. "MSG", "telepatia"), "hide")
  end)
  eq(entry.status, "delivered"); eq(killed, 1); eq(completed, 1)
  contains(f.prints[#f.prints], "alfy")

  local leg = { status = "pending" }
  setUpvalue(f.logic.handleEcho, "pendingSends", {
    ["Alfa:MSG"] = { entry = {}, mcLeg = leg },
  })
  f.logic.printGame = nil
  eq(f.logic.handleEcho("alfy", marker .. "MSG", "szept"), "hide")
  eq(leg.status, "delivered")

  setUpvalue(f.logic.handleEcho, "pendingSends", {})
  f.logic.printGame = function(text) f.prints[#f.prints + 1] = text end
  eq(f.logic.handleEcho("nikt", marker .. "NEW", "szept"), "keep-foreign")
end)

test("TTL reveal i sweep respektuja glos oraz licznik nieprzeczytanych", function()
  local f = fixture()
  f.logic.revealTimed(nil, nil)
  f.logic.revealTimed(nil, {})
  f.logic.revealTimed(nil, { revealed = true, ttlSec = 2 })
  local e = { ttlSec = 2 }
  f.logic.nowMs = function() return 1000 end
  f.logic.revealTimed(nil, e)
  eq(e.revealed, true); eq(e.expiresAt, 3000)

  f.logic.contacts = nil
  eq(f.logic.sweepExpired(0), 0)
  local c = contact(); c.history = nil
  f.logic.contacts = { c }
  eq(f.logic.sweepExpired(0), 0)
  c.unseenCount = nil
  c.history = {
    { expiresAt = 2000 },
    { expiresAt = 1000, voice = true },
    { expiresAt = 1000, payload = { 1 }, image = { path = "x" } },
    { expiresAt = 500 },
  }
  eq(f.logic.sweepExpired(1500), 2)
  eq(#c.history, 2); eq(c.unseenCount, 0)
  eq(f.logic.sweepExpired(1500), 0)
  c.history = { { expiresAt = 0 } }
  f.logic.nowMs = function() return 100 end
  eq(f.logic.sweepExpired(), 1)
end)

test("canReact sprawdza kazdy warunek sesji epoki i caps", function()
  local f = fixture()
  eq(f.logic.canReact(nil, nil), false)
  eq(f.logic.canReact(nil, {}), false)
  eq(f.logic.canReact(nil, { counter = 1, dir = "info" }), false)
  local c = contact()
  local e = { counter = 1, dir = "in" }
  eq(f.logic.canReact(nil, e), false)
  eq(f.logic.canReact({}, e), false)
  e.epoch = "obca"
  eq(f.logic.canReact(c, e), false)
  e.epoch = f.logic.epochOf(c)
  c.machine.session.active = false
  eq(f.logic.canReact(c, e), false)
  c.machine.session.active = true
  eq(f.logic.canReact(c, e), true)
  c.encryptOut = false
  eq(f.logic.canReact(c, e), false)
  c.encryptOut = true; c.machine.peerCaps = nil
  eq(f.logic.canReact(c, e), false)
  c.machine.peerCaps = 16
  eq(f.logic.canReact(c, e), true)
  e.dir = "out"
  eq(f.logic.canReact(c, e), true)
end)

test("DELETE 1 na 1 ma guardy szyfrowania transportu i jednokrotny koniec", function()
  local f = fixture()
  local done = {}
  f.logic.doDeleteRemote(nil, nil, function(v) done[#done + 1] = v end)
  f.logic.doDeleteRemote(contact(), nil, function(v) done[#done + 1] = v end)
  local c = contact(); c.machine = nil
  f.logic.doDeleteRemote(c, {}, function(v) done[#done + 1] = v end)
  eq(done[1], false); eq(done[2], false); eq(done[3], false)

  local registered, discarded = {}, {}
  setUpvalue(f.logic.doDeleteRemote, "controlEcho", {
    register = function(id, meta) registered[#registered + 1] = { id = id, meta = meta } end,
    discard = function(id) discarded[#discarded + 1] = id end,
  })
  f.logic.msgIdOfFrame = function() return "MSG" end
  c = contact(); local e = { counter = 7 }; c.history = { e }
  c.machine.session.seal = function() return { ok = false, reason = "seal" } end
  f.logic.doDeleteRemote(c, e, function(v) done[#done + 1] = v end)
  eq(done[#done], false); contains(f.statuses[#f.statuses].text, "seal")

  c.machine.session.seal = function() return { ok = true, frame = {} } end
  f.sendResult = { ok = false, reason = "send" }
  f.logic.doDeleteRemote(c, e, function(v) done[#done + 1] = v end)
  eq(done[#done], false); eq(#discarded, 1)

  f.sendResult = { ok = true }
  f.onSend = function(_, _, _, _, sentRef) sentRef.failed = true end
  f.logic.doDeleteRemote(c, e, function(v) done[#done + 1] = v end)
  eq(done[#done], false); eq(c.history[1], e)

  f.onSend = function()
    f.logic.doDeleteRemote(c, e, function() error("guard nie moze wywolac done") end)
  end
  f.logic.doDeleteRemote(c, e, function(v) done[#done + 1] = v end)
  eq(done[#done], true); eq(#c.history, 0)
  eq(#registered, 3)
  registered[3].meta.resolve(false)
  eq(done[#done], true, "pozny callback nie zmienia zakonczenia")

  c.history = {}
  f.onSend = nil
  f.logic.doDeleteRemote(c, e, nil)
  eq(f.statuses[#f.statuses].kind, "success")
end)

test("czyszczenie historii i WIPE zachowuja kolejnosc oraz negatywy", function()
  local f = fixture()
  eq(f.logic.purgeHistory(nil), false)
  eq(f.logic.purgeHistory({ history = false }), false)
  local c = contact(); c.unseenCount = 4
  c.history = { { payload = { 1 } }, { image = { path = "x" } } }
  eq(f.logic.purgeHistory(c, true), true)
  eq(#c.history, 0); eq(c.unseenCount, 4)
  c.history = { {} }; eq(f.logic.purgeHistory(c, false), true); eq(c.unseenCount, 0)

  eq(f.logic.doWipeHistory(nil), false)
  eq(f.logic.doWipeHistory({}), false)
  c = contact(); c.machine.session.active = false
  eq(f.logic.doWipeHistory(c), false)
  c.machine.session.active = true; c.dative = nil
  eq(f.logic.doWipeHistory(c), false)
  eq(#c.history, 1, "bramka form przed czyszczeniem")

  setUpvalue(f.logic.doWipeHistory, "controlEcho", { register = function() end })
  f.logic.msgIdOfFrame = function() return "MSG" end
  c = contact(); c.history = { {} }
  f.logic.onVosPurgeContact = function(name) eq(name, "Alfa"); error("IGNORED") end
  c.machine.session.seal = function() return { ok = false, reason = "sesja zamknieta" } end
  eq(f.logic.doWipeHistory(c), false); eq(#c.history, 0)
  c = contact()
  c.machine.session.seal = function() return { ok = true, frame = {} } end
  f.sendResult = { ok = false, reason = "offline" }
  eq(f.logic.doWipeHistory(c), false)
  f.sendResult = { ok = true }
  eq(f.logic.doWipeHistory(c), true)
end)

test("jawny sendText obsluguje nosniki UTF8 i odmowe transportu", function()
  local f = fixture()
  local result = f.logic.sendText(nil, "x")
  eq(result.ok, false)
  result = f.logic.sendText(contact(), "   ")
  eq(result.reason, "pusta wiadomość")
  local c = contact(); c.dative = nil
  result = f.logic.sendText(c, "x")
  contains(result.reason, "Brakuje form")

  c = contact(); c.encryptOut = false
  withModule("arkszept.utf8", { encode = function() return nil end }, nil, function()
    result = f.logic.sendText(c, "x")
    eq(result.reason, "Błąd kodowania UTF-8")
  end)
  f.consciousResult = false
  result = f.logic.sendText(c, " x  ")
  eq(result.ok, false); eq(f.calls[#f.calls].kind, "conscious")
  f.consciousResult = true
  result = f.logic.sendText(c, " x  ")
  eq(result.ok, true); eq(result.plain, true); eq(c.history[1].text, " x")

  c = contact(); c.encryptOut = false; c.bearer = "telepatia"
  result = f.logic.sendText(c, "tele")
  eq(result.ok, true); eq(c.history[1].bearer, "telepatia")
  c.genitive = ""
  result = f.logic.sendText(c, "tele2")
  eq(result.ok, false); contains(result.reason, "Brakuje form")
end)

test("szyfrowany sendText domyka TTL parse timery i bledy", function()
  local f = fixture()
  local c = contact(); c.machine = nil
  local result = f.logic.sendText(c, "x")
  contains(result.reason, "nie jest jeszcze szyfrowana")
  c = contact(); c.machine.session.active = false
  result = f.logic.sendText(c, "x")
  eq(result.ok, false)
  c = contact()
  withModule("arkszept.utf8", { encode = function() return nil end }, nil, function()
    result = f.logic.sendText(c, "x")
    eq(result.reason, "Błąd kodowania UTF-8")
  end)
  c.machine.session.seal = function() return { ok = false, reason = "seal" } end
  result = f.logic.sendText(c, "x")
  contains(result.reason, "seal")

  local pending = {}
  setUpvalue(f.logic.sendText, "pendingSends", pending)
  local wireStub = {
    pushCapped = function(history, entry) history[#history + 1] = entry end,
    parseFrame2 = function() return nil end,
    buildTextTimedInner = function(ttl) return { 5, ttl } end,
  }
  withUpvalue(f.logic.sendText, "wire", wireStub, function()
    f.logic.msgIdOfFrame = function() return "MSG" end
    c = contact(); c.machine.session.seal = function() return { ok = true, frame = {} } end
    f.sendResult = { ok = true }
    result = f.logic.sendText(c, "plain")
    eq(result.ok, true); eq(result.entry.counter, nil)

    wireStub.parseFrame2 = function() return { counter = 12 } end
    f.logic.loadTtlSec = function(name) eq(name, "Alfa"); return 3 end
    f.logic.nowMs = function() return 1000 end
    local callback
    withGlobal("tempTimer", function(_, fn) callback = fn; return 11 end, function()
      result = f.logic.sendText(c, "timed")
    end)
    eq(result.entry.counter, 12); eq(result.entry.ttlSec, 3)
    eq(result.entry.expiresAt, 4000); eq(result.entry.epoch, "000fff")
    local timeoutCalls = 0
    f.logic.onPendingTimeout = function(p) timeoutCalls = timeoutCalls + 1; eq(p.entry, result.entry) end
    callback(); eq(result.entry.status, "failed"); eq(timeoutCalls, 1)
    callback(); eq(timeoutCalls, 1)

    f.sendResult = { ok = false, reason = "offline" }
    local killed = 0
    withGlobal("tempTimer", function() return 12 end, function()
      withGlobal("killTimer", function(id) eq(id, 12); killed = killed + 1 end, function()
        result = f.logic.sendText(c, "failed")
      end)
    end)
    eq(result.ok, false); eq(result.entry.status, "failed"); eq(killed, 1)

    pending["Alfa:MSG"] = { entry = nil }
    f.sendResult = { ok = true }
    withGlobal("tempTimer", function(_, fn) callback = fn; return 13 end, function()
      result = f.logic.sendText(c, "without-entry")
    end)
    pending["Alfa:MSG"].entry = nil
    f.logic.onPendingTimeout = function(p)
      eq(p.entry, nil); timeoutCalls = timeoutCalls + 1
    end
    callback(); eq(timeoutCalls, 2)
  end)
end)


test("pomocnicze warunki domykaja puste kontakty historie i callbacki", function()
  local f = fixture()
  local c = contact(); c.dative = nil; c.machine.incoming = { 1 }
  local frame, gate = f.logic.doRejectClick(c)
  eq(frame, nil); contains(gate, "Brakuje form")

  c = contact(); c.history = {}; c.unseenCount = nil
  f.logic.deleteIncoming(c, "MSG", nil)
  c.history = { { dir = "in", msgId = "MSG", epoch = "epoka" } }
  f.logic.deleteIncoming(c, "MSG", nil)
  eq(c.history[1].kind, "deleted"); eq(c.unseenCount, 0)
  c = contact(); c.history = { { dir = "in", msgId = "MSG" } }
  f.logic.deleteIncoming(c, "MSG", "epoka")
  eq(c.history[1].kind, "deleted")
  eq(f.logic.epochOf({ machine = { fp8 = {} } }), "")

  local oldAppend = f.logic.appendHistory
  f.logic.appendHistory = function() end
  local ok, msg = f.logic.gateForms(nil, "szept", nil)
  eq(ok, false); contains(msg, "?")
  f.logic.appendHistory = oldAppend
  contains(f.logic.noticeText(contact(), { 1 }, true), "Alfa")
  contains(f.logic.noticeText(contact(), { 1 }, false), "Alfa")
  contains(f.logic.noticeText({}, { 1 }, true), "")
  contains(f.logic.noticeText({}, { 1 }, false), "")

  f.logic.contacts = nil
  eq(f.logic.findContactByName("Alfa"), nil)
  eq(f.logic.findContactCi("Alfa"), nil)
  local resolve = upvalue(f.logic.handleEcho, "resolvePendingKey")
  setUpvalue(f.logic.handleEcho, "pendingSends", {})
  eq(resolve("MSG", nil), nil)
  f.logic.contacts = {
    { name = "BezForm" },
    { name = "PusteFormy", genitive = "", dative = "" },
  }
  eq(resolve("MSG", "alfa"), nil)

  local delivered = upvalue(f.logic.controlEcho.matchEcho, "onDelivered")
  f.logic.mcDelLegDelivered = function() end
  delivered({ kind = "mc-del-leg" })
  delivered({ kind = "del" })
  local host = contact("Alfa"); f.logic.contacts = { host }; f.logic.printGame = nil
  delivered({ kind = "pair-offer", contactName = "Alfa" })
  eq(#host.history, 1)

  local serial = 0
  local function timeout(meta)
    local callback
    serial = serial + 1
    withGlobal("tempTimer", function(_, fn) callback = fn; return serial end, function()
      f.logic.controlEcho.register("ctl:helper" .. serial, meta)
    end)
    callback()
  end
  timeout({ kind = "mc-del-leg" })
  timeout({ kind = "del" })

  local current = { contactName = "Alfa", ctrl = "del-leg" }
  setUpvalue(f.logic.handleSendError, "sendErrors", { matchError = function() return current end })
  setUpvalue(f.logic.handleSendError, "controlEcho", { discard = function() end })
  setUpvalue(f.logic.handleSendError, "pendingSends", {})
  eq(f.logic.handleSendError("offline", nil), true)
  current = { contactName = "Alfa", mcLeg = { name = "Alfa", status = "pending" } }
  eq(f.logic.handleSendError("offline", nil), true)

  f.logic.doDeleteRemote(nil, nil, nil)
  f.logic.doDeleteRemote(contact(), nil, nil)
end)

test("obronne fallbacki historii echa i jawnych form zachowuja kontrakt", function()
  local f = fixture()
  local c = contact(); c.unseenCount = nil
  local entry = { counter = 1 }
  c.history = { entry }
  f.logic.removeEntry(c, entry)
  eq(#c.history, 0); eq(c.unseenCount, 0)

  c = contact(); c.history = nil
  c.machine.session.seal = function() return { ok = true, frame = {} } end
  f.logic.msgIdOfFrame = function() return "MSG" end
  setUpvalue(f.logic.doDeleteRemote, "controlEcho", {
    register = function() end, discard = function() end,
  })
  f.sendResult = { ok = false, reason = "offline" }
  f.logic.doDeleteRemote(c, entry, nil)

  c = contact(); c.history = { entry }
  f.logic.onVosPurgeContact = nil
  c.machine.session.seal = function() return { ok = false, reason = "seal" } end
  eq(f.logic.doWipeHistory(c), false)

  c = contact()
  local result = f.logic.sendText(c, nil)
  eq(result.ok, false); eq(result.reason, "pusta wiadomość")
  local oldGate = f.logic.gateForms
  f.logic.gateForms = function() return true end
  c = contact(); c.encryptOut = false; c.genitive = ""; c.bearer = "telepatia"
  result = f.logic.sendText(c, "x")
  eq(result.ok, true); contains(f.calls[#f.calls].args[1], "Alfa")
  c = contact(); c.encryptOut = false; c.dative = ""
  result = f.logic.sendText(c, "x")
  eq(result.ok, true); contains(f.calls[#f.calls].args[1], "Alfa")
  f.logic.gateForms = oldGate

  c = contact()
  f.sendResult = { ok = true }
  withModule("arkszept.utf8", { encode = function() return {} end }, nil, function()
    result = f.logic.sendText(c, "x")
  end)
  eq(result.ok, true)

  local pending = {}
  setUpvalue(f.logic.sendText, "pendingSends", pending)
  local callback
  f.logic.msgIdOfFrame = function() return "MSG" end
  f.logic.onPendingTimeout = nil
  withGlobal("tempTimer", function(_, fn) callback = fn; return 31 end, function()
    result = f.logic.sendText(c, "timeout-bez-hooka")
  end)
  f.logic.onPendingTimeout = nil
  callback(); eq(result.entry.status, "failed")

  local marker = require("arkszept.wire").MARKER2
  f.logic.contacts = {}
  f.logic.printGame = function(text) f.prints[#f.prints + 1] = text end
  setUpvalue(f.logic.handleEcho, "pendingSends", {
    ["Alfa:MSG"] = { entry = { status = "pending" } },
  })
  setUpvalue(f.logic.handleEcho, "sendErrors", { matchEcho = function() end })
  setUpvalue(f.logic.handleEcho, "controlEcho", { matchEcho = function() return false end })
  setUpvalue(f.logic.handleEcho, "noticedEchoes", { add = function() end, has = function() return false end })
  eq(f.logic.handleEcho(nil, marker .. "MSG", nil), "hide")
  contains(f.prints[#f.prints], "")
end)

test("normalizacja dopasowania i agregat multicastu maja wszystkie wyniki", function()
  local f = fixture()
  local reasonList = upvalue(f.logic.sendMulticast, "mcReasonList")
  eq(reasonList({}), "")
  eq(reasonList({ { name = "Alfa", reason = "powod" } }), "Alfa (powod)")
  eq(f.logic.mcNorm(nil), "")
  eq(f.logic.mcNorm(" ZaZółć "), " zazolc ")
  withUpvalue(f.logic.mcNorm, "MC_DIACRITICS", {}, function()
    eq(f.logic.mcNorm("Ą"), "Ą")
  end)

  eq(f.logic.mcWordMatch(nil, "alfa"), false)
  eq(f.logic.mcWordMatch("", "alfa"), false)
  eq(f.logic.mcWordMatch("alfa", nil), false)
  eq(f.logic.mcWordMatch("alfa", "xalfax alfa"), true)
  eq(f.logic.mcWordMatch("alfa", "alfa"), true)
  eq(f.logic.mcWordMatch("alfa", "alfa!"), true)
  eq(f.logic.mcWordMatch("alfa", "!alfa"), true)
  eq(f.logic.mcWordMatch("alfa", "xalfa"), false)
  eq(f.logic.mcWordMatch("alfa", "alfax"), false)

  eq(#f.logic.mcMatchContacts(nil, nil), 0)
  eq(#f.logic.mcMatchContacts({}, { nil }), 0)
  local valid = contact("Alfa")
  local contacts = {
    {}, { name = "BezMaszyny" },
    { name = "Stan", machine = { state = "oczekuje" } },
    { name = "Sesja", machine = { state = "sparowany" } },
    { name = "Nieaktywna", machine = { state = "sparowany", session = {} } },
    valid,
  }
  eq(#f.logic.mcMatchContacts(contacts, { "opis bez trafienia" }), 0)
  local matched = f.logic.mcMatchContacts(contacts, { "", "poznany Alfa i inni" })
  eq(#matched, 1); eq(matched[1], "Alfa")

  f.logic.mcAggregate(nil)
  f.logic.mcAggregate({})
  local entry = { recipients = {} }
  f.logic.mcAggregate(entry); eq(entry.status, "delivered")
  entry = { recipients = { { status = "delivered" }, { status = "pending" } } }
  f.logic.mcAggregate(entry); eq(entry.status, "pending")
  entry = { recipients = { { status = "delivered" }, { status = "failed" } } }
  f.logic.mcAggregate(entry); eq(entry.status, "failed")
  entry = { recipients = { { status = "delivered" }, { status = "delivered" } } }
  f.logic.mcAggregate(entry); eq(entry.status, "delivered")

  local textInner = upvalue(f.logic.sendMulticast, "mcTextInner")
  local timed = textInner("x", 2)
  yes(type(timed) == "table")
  withModule("arkszept.utf8", { encode = function() return nil end }, nil, function()
    eq(textInner("x", nil), nil)
  end)
  withModule("arkszept.utf8", { encode = function() return {} end }, nil, function()
    eq(#textInner("x", nil), 1)
  end)
end)

test("multicast domyka odmowy TTL seal transport i timeouty nog", function()
  local f = fixture()
  local result = f.logic.sendMulticast(nil, "x", nil)
  eq(result.ok, false); eq(result.reason, "Błąd wysyłki")
  local host = contact("Host")
  result = f.logic.sendMulticast(host, nil, nil)
  eq(result.ok, false); eq(result.reason, "pusta wiadomość")
  result = f.logic.sendMulticast(host, "x", nil)
  eq(result.ok, false); contains(result.reason, "Zaznacz")
  result = f.logic.sendMulticast(host, "x", { "Brak" })
  eq(result.ok, false); contains(result.reason, "Pominięto")

  local noMachine = contact("BezMaszyny"); noMachine.machine = nil
  local wrongState = contact("ZlyStan"); wrongState.machine.state = "oczekuje"
  local noSession = contact("BezSesji"); noSession.machine.session = nil
  local inactive = contact("Nieaktywny"); inactive.machine.session.active = false
  f.logic.contacts = { noMachine, wrongState, noSession, inactive }
  result = f.logic.sendMulticast(host, "x", { "BezMaszyny", "ZlyStan", "BezSesji", "Nieaktywny" })
  eq(result.ok, false); eq(#result.skipped, 4)

  local rc = contact("Alfa")
  f.logic.contacts = { rc }
  f.logic.loadTtlSec = function(name) eq(name, "Host"); return 2 end
  f.logic.nowMs = function() return 1000 end
  rc.machine.session.seal = function() return { ok = false, reason = "seal" } end
  result = f.logic.sendMulticast(host, " x  ", { "Alfa", "Brak" })
  eq(result.ok, true); eq(result.entry.text, " x"); eq(result.entry.ttlSec, 2)
  eq(result.entry.revealed, true); eq(result.entry.expiresAt, 3000)
  eq(result.entry.recipients[1].status, "failed")
  contains(result.entry.recipients[1].reason, "seal")

  local plain = contact("Beta"); plain.encryptOut = false
  local plainBad = contact("Gamma"); plainBad.encryptOut = false; plainBad.dative = nil
  local plainFallback = contact("Delta"); plainFallback.encryptOut = false; plainFallback.dative = ""
  f.logic.contacts = { plain, plainBad, plainFallback }
  f.logic.loadTtlSec = nil
  local oldGate = f.logic.gateForms
  f.logic.gateForms = function(c)
    if c == plainBad then return false, "zła forma" end
    return true
  end
  result = f.logic.sendMulticast(host, "plain", { "Beta", "Gamma", "Delta" })
  f.logic.gateForms = oldGate
  eq(result.ok, true); eq(result.entry.recipients[1].status, "delivered")
  eq(result.entry.recipients[2].status, "failed")
  eq(result.entry.recipients[3].status, "delivered")
  eq(result.entry.status, "failed")

  local legFn = upvalue(f.logic.sendMulticast, "sendMulticastLeg")
  local pending = {}
  setUpvalue(legFn, "pendingSends", pending)
  f.logic.msgIdOfFrame = function() return "MSG" end
  local function bareEntry(leg) return { recipients = { leg }, status = "pending" } end
  local leg = { name = "Alfa", status = "pending" }
  rc = contact("Alfa")
  rc.machine.session.seal = function() return { ok = false } end
  legFn(host, rc, bareEntry(leg), leg, {}, "szept", nil)
  eq(leg.status, "failed"); eq(leg.reason, "błąd szyfrowania")
  leg = { name = "Alfa", status = "pending" }
  rc.machine.session.seal = function() return { ok = false, reason = "seal" } end
  local advanced = {}
  legFn(host, rc, bareEntry(leg), leg, {}, "szept", function(v) advanced[#advanced + 1] = v end)
  eq(advanced[1].name, "Alfa")

  local parseResult = nil
  local wireStub = { parseFrame2 = function() return parseResult end }
  withUpvalue(legFn, "wire", wireStub, function()
    local callback
    local function prepare(name)
      leg = { name = name, status = "pending" }
      rc = contact(name)
      rc.machine.session.seal = function() return { ok = true, frame = {} } end
      return bareEntry(leg)
    end
    local entry = prepare("Alfa")
    f.sendResult = { ok = true }
    withGlobal("tempTimer", function(_, fn) callback = fn; return 41 end, function()
      legFn(host, rc, entry, leg, {}, "szept", nil)
    end)
    pending = {}
    setUpvalue(legFn, "pendingSends", pending)
    callback()

    entry = prepare("Alfa")
    withGlobal("tempTimer", function(_, fn) callback = fn; return 42 end, function()
      legFn(host, rc, entry, leg, {}, "szept", nil)
    end)
    f.logic.onPendingTimeout = nil
    callback(); eq(leg.status, "failed"); eq(leg.reason, "brak echa")

    parseResult = { type = "other", counter = 7 }
    entry = prepare("Alfa")
    local timeoutNotices, done = 0, {}
    f.logic.onPendingTimeout = function(p) timeoutNotices = timeoutNotices + 1; eq(p.mcLeg, leg) end
    withGlobal("tempTimer", function(_, fn) callback = fn; return 43 end, function()
      legFn(host, rc, entry, leg, {}, "szept", function(v) done[#done + 1] = v end)
    end)
    callback(); eq(timeoutNotices, 1); eq(done[1].name, "Alfa")

    parseResult = { type = "msg", counter = 7 }
    entry = prepare("Alfa")
    f.sendResult = { ok = false, reason = "offline" }
    withGlobal("tempTimer", function() return 44 end, function()
      withGlobal("killTimer", function() end, function()
        legFn(host, rc, entry, leg, {}, "szept", nil)
      end)
    end)
    eq(leg.status, "failed"); eq(leg.counter, 7); eq(leg.epoch, "000fff")
    leg = { name = "Alfa", status = "pending" }
    entry = bareEntry(leg)
    withGlobal("tempTimer", function() return 45 end, function()
      withGlobal("killTimer", function() end, function()
        legFn(host, rc, entry, leg, {}, "szept", function(v) advanced[#advanced + 1] = v end)
      end)
    end)
    eq(leg.status, "failed"); contains(leg.reason, "offline")
  end)
end)


test("ostatnie fallbacki pomocnicze maja jawne puste wejscia", function()
  local f = fixture()
  local resolve = upvalue(f.logic.handleEcho, "resolvePendingKey")
  local byGenitive = upvalue(resolve, "findByGenitive")
  local byDative = upvalue(resolve, "findByDative")
  f.logic.contacts = {}
  eq(#byGenitive(nil), 0); eq(#byDative(nil), 0)

  local callback
  withGlobal("tempTimer", function(_, fn) callback = fn; return 51 end, function()
    f.logic.controlEcho.register("ctl:nazwa", { kind = "mc-del-leg", contactName = "Alfa" })
  end)
  callback(); contains(f.statuses[#f.statuses].text, "Alfa")

  local c
  local oldGate = f.logic.gateForms
  f.logic.gateForms = function() return true end
  c = contact(); c.encryptOut = false; c.bearer = "telepatia"; c.genitive = nil
  eq(f.logic.sendText(c, "x").ok, true)
  c = contact(); c.encryptOut = false; c.dative = nil
  eq(f.logic.sendText(c, "x").ok, true)
  local host = contact("Host")
  local plain = contact("Plain"); plain.encryptOut = false; plain.dative = nil
  f.logic.contacts = { plain }
  local result = f.logic.sendMulticast(host, "x", { "Plain" })
  eq(result.entry.recipients[1].status, "delivered")
  f.logic.gateForms = oldGate
end)

test("reakcje lokalne i transport domykaja zmiane usuniecie oraz bledy", function()
  local f = fixture()
  local toggleLeg = upvalue(f.logic.reactionIncoming, "toggleReactionLeg")
  toggleLeg(nil, 1, "Alfa")
  local leg = {}
  toggleLeg(leg, 1, "Alfa"); eq(#leg.reactions, 1)
  toggleLeg(leg, 2, "Beta"); eq(#leg.reactions, 2)
  toggleLeg(leg, 1, "Alfa"); eq(#leg.reactions, 1); eq(leg.reactions[1].from, "Beta")
  toggleLeg(leg, 3, "Beta"); eq(leg.reactions[1].emoji, 3)

  f.logic.sendReaction(nil, nil, 1)
  f.logic.sendReaction({}, nil, 1)
  f.logic.sendReaction(contact(), nil, 1)
  f.logic.sendReaction(contact(), {}, 1)
  local c = contact(); c.machine.session.active = false
  f.logic.sendReaction(c, { counter = 1 }, 1)
  c = contact(); c.machine.session.seal = function() return { ok = false, reason = "seal" } end
  f.logic.sendReaction(c, { counter = 1, dir = "in" }, 1)
  contains(f.statuses[#f.statuses].text, "seal")
  c = contact(); f.sendResult = { ok = false, reason = "offline" }
  f.logic.msgIdOfFrame = function() return "MSG" end
  local discarded = 0
  withUpvalue(f.logic.sendReaction, "controlEcho", {
    register = function() end, discard = function() discarded = discarded + 1 end,
  }, function()
    f.logic.sendReaction(c, { counter = 1, dir = "out" }, 2)
  end)
  eq(discarded, 1); contains(f.statuses[#f.statuses].text, "offline")
end)

test("odbior reakcji rozroznia kierunek puste historie i nogi", function()
  local f = fixture()
  f.logic.reactionIncoming(nil, 1, 1)
  f.logic.reactionIncoming({}, 1, 1)
  local c = contact("Alfa"); c.machine.fp8 = nil; c.history = nil
  f.logic.reactionIncoming(c, 1, 1)
  c = contact("Alfa"); c.history = nil; f.logic.contacts = nil
  f.logic.reactionIncoming(c, 1, 1)

  c = contact("Alfa")
  local incoming = { counter = 1, epoch = "000fff", dir = "in" }
  local outgoing = { counter = 1, epoch = "000fff", dir = "out" }
  local anyDir = { counter = 3, epoch = "000fff", dir = "info" }
  c.history = { incoming, outgoing, anyDir }
  f.logic.onMulticastChanged = nil
  f.logic.reactionIncoming(c, 1, 1, "in")
  eq(incoming.reactions, nil); eq(outgoing.reactions[1].emoji, 1)
  f.logic.onMulticastChanged = function() error("IGNORED") end
  local okCall, errCall = pcall(function() f.logic.reactionIncoming(c, 2, 1, "out") end)
  eq(okCall, false); contains(errCall, "IGNORED")
  f.logic.onMulticastChanged = nil
  f.logic.reactionIncoming(c, 3, 3, "inny")
  eq(anyDir.reactions[1].emoji, 3)
  f.logic.reactionIncoming(c, 4, 99, nil)

  local host = contact("Host")
  local emptyLegs = { recipients = {} }
  local noHistory = contact("BezHistorii"); noHistory.history = nil
  local target = { counter = 7, epoch = "000fff", status = "delivered" }
  host.history = { emptyLegs, { recipients = { target } } }
  f.logic.contacts = { noHistory, host }
  f.logic.reactionIncoming(c, 4, 7)
  eq(target.reactions[1].emoji, 4)
  f.logic.reactionIncoming(c, 4, 7)
  eq(#target.reactions, 0)
end)

test("zdalne kasowanie nog ma komplet odmow i konczy sie jednokrotnie", function()
  local f = fixture()
  f.logic.mcDeleteLeg(nil, nil, nil, nil)
  f.logic.mcDeleteLeg(nil, nil, nil, function(v) eq(v, false) end)
  local host = contact("Host")
  f.logic.mcDeleteLeg(host, nil, nil, function(v) eq(v, false) end)
  f.logic.mcDeleteLeg(host, {}, nil, function(v) eq(v, false) end)
  f.logic.mcDeleteLeg(host, {}, {}, function(v) eq(v, false) end)
  f.logic.mcDeleteLeg(host, {}, { counter = 1, deleted = true }, function(v) eq(v, false) end)

  local entry = { recipients = {} }
  local leg = { name = "Alfa", counter = 1, status = "delivered" }
  f.logic.contacts = {}
  f.logic.mcDeleteLeg(host, entry, leg, function(v) eq(v, false) end)
  local rc = contact("Alfa"); f.logic.contacts = { rc }
  rc.machine = nil
  f.logic.mcDeleteLeg(host, entry, leg, function(v) eq(v, false) end)
  rc = contact("Alfa"); rc.machine.session.active = false; f.logic.contacts = { rc }
  f.logic.mcDeleteLeg(host, entry, leg, function(v) eq(v, false) end)
  rc = contact("Alfa"); rc.dative = nil; f.logic.contacts = { rc }
  f.logic.mcDeleteLeg(host, entry, leg, function(v) eq(v, false) end)
  rc = contact("Alfa"); rc.machine.session.seal = function() return { ok = false, reason = "seal" } end
  f.logic.contacts = { rc }
  f.logic.mcDeleteLeg(host, entry, leg, function(v) eq(v, false) end)

  rc = contact("Alfa"); f.logic.contacts = { rc }; f.sendResult = { ok = false, reason = "offline" }
  f.logic.msgIdOfFrame = function() return "MSG" end
  withUpvalue(f.logic.mcDeleteLeg, "controlEcho", {
    register = function() end, discard = function() end,
  }, function()
    eq(f.logic.mcDeleteLeg(host, entry, leg, nil), false)
  end)

  local done = {}
  f.sendResult = { ok = true }
  f.onSend = function(_, _, _, _, sentRef) sentRef.resolve(true) end
  withUpvalue(f.logic.mcDeleteLeg, "controlEcho", {
    register = function() end, discard = function() end,
  }, function()
    eq(f.logic.mcDeleteLeg(host, entry, leg, function(v) done[#done + 1] = v end), true)
  end)
  eq(done[1], true)
  f.onSend = nil

  f.logic.mcDeleteAll(nil, nil)
  f.logic.mcDeleteAll(host, nil)
  f.logic.mcDeleteAll(host, {})
  f.logic.mcDeleteAll(host, { recipients = {} })
  local visited = {}
  local legs = {
    { status = "pending", counter = 1 },
    { status = "delivered", deleted = true, counter = 2 },
    { status = "delivered" },
    { status = "delivered", counter = 4 },
  }
  f.logic.mcDeleteLeg = function(_, _, item, callback)
    visited[#visited + 1] = item.counter; callback()
  end
  f.logic.mcDeleteAll(host, { recipients = legs })
  eq(#visited, 1); eq(visited[1], 4)
end)

test("dostarczenie DELETE nogi obsluguje puste metadane i hosty", function()
  local f = fixture()
  f.logic.mcDelLegDelivered(nil)
  f.logic.mcDelLegDelivered({})
  f.logic.mcDelLegDelivered({ leg = {} })
  local leg = { status = "delivered" }
  local entry = { recipients = nil }
  f.logic.mcDelLegDelivered({ leg = leg, entry = entry, hostName = nil })
  eq(leg.deleted, true)
  leg = { status = "delivered" }; entry = { recipients = {} }
  f.logic.mcDelLegDelivered({ leg = leg, entry = entry, hostName = "Brak" })
  leg = { status = "delivered" }
  local other = { status = "delivered" }
  entry = { recipients = { leg, other } }
  f.logic.mcDelLegDelivered({ leg = leg, entry = entry })
  eq(entry.status, "delivered")
  other.deleted = true
  local host = contact("Host"); host.history = { entry }; f.logic.contacts = { host }
  local changed = 0
  f.logic.onMulticastChanged = function() changed = changed + 1 end
  f.logic.mcDelLegDelivered({ leg = other, entry = entry, hostName = "Host" })
  eq(#host.history, 0); eq(changed, 1)
end)


local function voiceController(plan)
  local controller = {
    preview = { durationMs = 2000, caption = "opis", sourceName = nil },
    planResult = plan,
  }
  function controller:plan(recipients, bearer, skipped)
    self.planArgs = { recipients = recipients, bearer = bearer, skipped = skipped }
    return self.planResult
  end
  function controller:encodeVariants(variants, done)
    self.encodedVariants = variants
    if self.encodeAction then return self.encodeAction(variants, done) end
    local bits = {}
    for _, variant in ipairs(variants) do bits[variant.codecId] = { bytes = { 1, 2, 3 } } end
    done(bits, nil)
    return true
  end
  function controller:cancel()
    self.cancelled = true
    self.preview = nil
    return true
  end
  return controller
end

local function oneVoicePlan(names, skipped)
  return { variants = { { codecId = 1, names = names or { "Alfa" } } }, skipped = skipped or {} }
end

local function finishVoicePending(f)
  local pending = upvalue(f.logic.handleEcho, "pendingSends")
  local keys = {}
  for key in pairs(pending) do keys[#keys + 1] = key end
  local count = 0
  for _, key in ipairs(keys) do
    local p = pending[key]
    pending[key] = nil
    p.mcLeg.status = "delivered"
    if p.onDone then p.onDone() end
    count = count + 1
  end
  return count
end

test("cooldowny i etykieta glosu obsluguja brak preferencji i hookow", function()
  local f = fixture()
  withMissingDependency("arkszept.ios", function()
    eq(f.logic.vosCooldownLeft(), 0)
  end)
  local seen = {}
  withModule("arkszept.ios", { cooldownRemaining = function(now, raw)
    seen[#seen + 1] = { now = now, raw = raw }; return 7
  end }, nil, function()
    f.logic.nowMs = function() return 100 end
    withGlobal("loadPrefs", nil, function() eq(f.logic.vosCooldownLeft(), 7) end)
    withGlobal("loadPrefs", function(key)
      eq(key, f.logic.VOS_COOLDOWN_LS_KEY); return "raw"
    end, function() eq(f.logic.vosCooldownLeft(), 7) end)
  end)
  eq(seen[1].raw, nil); eq(seen[2].raw, "raw")

  f.logic.onVosCooldownChanged = nil
  withGlobal("savePrefs", nil, function() f.logic.vosCooldownStart("mic") end)
  local saved = {}
  f.logic.nowMs = function() return 200 end
  f.logic.onVosCooldownChanged = function() error("IGNORED") end
  withGlobal("savePrefs", function(key, value)
    saved[#saved + 1] = { key = key, value = value }
    if #saved == 1 then error("IGNORED") end
  end, function()
    f.logic.vosCooldownStart("file")
    f.logic.vosCooldownStart("mic")
  end)
  eq(saved[1].value, "200"); eq(saved[2].value, "file"); eq(saved[4].value, "mic")
  eq(f.logic.voiceLabelText(nil, nil), "wiadomość głosowa (0,0 s)")
  eq(f.logic.voiceLabelText(1250, ""), "wiadomość głosowa (1,2 s)")
  eq(f.logic.voiceLabelText(2000, "opis"), "wiadomość głosowa (2,0 s) — opis")
end)

test("VoS odrzuca brak podgladu cooldown odbiorcow i pusty plan", function()
  local f = fixture()
  local host = contact("Host")
  local result = f.logic.sendVosPreview(nil, nil, nil, nil)
  eq(result.ok, false); contains(result.reason, "Brak podglądu")
  result = f.logic.sendVosPreview(host, nil, nil, nil)
  eq(result.ok, false)
  result = f.logic.sendVosPreview(host, {}, nil, nil)
  eq(result.ok, false)
  local controller = voiceController(oneVoicePlan())
  f.logic.vosCooldownLeft = function() return 1 end
  result = f.logic.sendVosPreview(host, controller, { "Alfa" }, nil)
  eq(result.ok, false); contains(result.reason, "120 s")
  f.logic.vosCooldownLeft = function() return 0 end

  f.logic.contacts = {}
  result = f.logic.sendVosPreview(host, controller, {}, nil)
  eq(result.ok, false); contains(result.reason, "Zaznacz")
  local noMachine = contact("BezMaszyny"); noMachine.machine = nil
  local wrongState = contact("ZlyStan"); wrongState.machine.state = "oczekuje"
  local inactive = contact("Nieaktywny"); inactive.machine.session.active = false
  local plain = contact("Jawny"); plain.encryptOut = false
  f.logic.contacts = { noMachine, wrongState, inactive, plain }
  result = f.logic.sendVosPreview(host, controller,
    { "Brak", "BezMaszyny", "ZlyStan", "Nieaktywny", "Jawny" }, nil)
  eq(result.ok, false); contains(result.reason, "Wszyscy odbiorcy")

  local a = contact("Alfa"); a.machine.peerCaps = nil; a.bearer = nil
  local b = contact("Beta")
  f.logic.contacts = { a, b }
  controller = voiceController(nil)
  result = f.logic.sendVosPreview(host, controller, { "Alfa" }, nil)
  eq(result.ok, false); eq(controller.planArgs.recipients[1].caps, 0)
  eq(controller.planArgs.bearer, "szept")
  controller = voiceController({ variants = nil, skipped = { { name = "Alfa", reason = "brak" } } })
  result = f.logic.sendVosPreview(host, controller, { "Alfa" }, nil)
  eq(result.ok, false); contains(result.reason, "Alfa")
  controller = voiceController({ variants = {}, skipped = {} })
  result = f.logic.sendVosPreview(host, controller, { "Alfa" }, nil)
  eq(result.ok, false)

  controller = voiceController(oneVoicePlan({ "Alfa", "Beta" }))
  controller.preview.durationMs = 10001
  result = f.logic.sendVosPreview(host, controller, { "Alfa", "Beta" }, nil)
  eq(result.ok, false); contains(result.reason, "10 s")
  controller.preview.durationMs = 2000
  f.logic.contacts = { a }
  controller = voiceController(nil)
  result = f.logic.sendVosPreview(host, controller, nil, nil)
  eq(result.ok, false, "domyslny cel to aktywny host")
end)

test("VoS przekazuje bledy startu kodowania podpisu bitstreamu i odbiorcow", function()
  local f = fixture()
  local host = contact("Host"); local rc = contact("Alfa"); f.logic.contacts = { rc }
  local controller = voiceController(oneVoicePlan())
  controller.encodeAction = function() return false, nil end
  local result = f.logic.sendVosPreview(host, controller, { "Alfa" }, nil)
  eq(result.ok, false); eq(result.reason, "Błąd przetwarzania nagrania")
  controller = voiceController(oneVoicePlan())
  controller.encodeAction = function() return false, { message = "start" } end
  result = f.logic.sendVosPreview(host, controller, { "Alfa" }, nil)
  eq(result.reason, "start")

  controller = voiceController(oneVoicePlan())
  controller.encodeAction = function(_, done) done(nil, { message = "encode" }); return true end
  local doneResults = {}
  result = f.logic.sendVosPreview(host, controller, { "Alfa" }, function(v) doneResults[#doneResults + 1] = v end)
  eq(result.ok, false); eq(doneResults[1].reason, "Błąd przetwarzania nagrania")
  controller = voiceController(oneVoicePlan())
  controller.encodeAction = function(_, done) done(nil, { message = "encode" }); return true end
  result = f.logic.sendVosPreview(host, controller, { "Alfa" }, nil)
  eq(result.ok, false)

  withModule("arkszept.utf8", { encode = function() return nil end }, nil, function()
    controller = voiceController(oneVoicePlan()); controller.preview.caption = nil
    result = f.logic.sendVosPreview(host, controller, { "Alfa" }, function(v) doneResults[#doneResults + 1] = v end)
    eq(result.reason, "Błąd kodowania podpisu UTF-8")
    controller = voiceController(oneVoicePlan())
    result = f.logic.sendVosPreview(host, controller, { "Alfa" }, nil)
    eq(result.ok, false)
  end)

  local function missingBits(bits, onDone)
    controller = voiceController(oneVoicePlan())
    controller.encodeAction = function(_, done) done(bits, nil); return true end
    return f.logic.sendVosPreview(host, controller, { "Alfa" }, onDone)
  end
  result = missingBits({}, function(v) doneResults[#doneResults + 1] = v end)
  eq(result.reason, "Brak bitstreamu wariantu głosowego")
  f.logic.readFileBytes = nil
  result = missingBits({ [1] = {} }, nil); eq(result.ok, false)
  result = missingBits({ [1] = { output = "brak" } }, nil); eq(result.ok, false)
  f.logic.readFileBytes = function() return nil end
  result = missingBits({ [1] = { output = "brak" } }, function(v) doneResults[#doneResults + 1] = v end)
  eq(result.ok, false)

  f.logic.readFileBytes = nil
  controller = voiceController(oneVoicePlan({}))
  result = f.logic.sendVosPreview(host, controller, { "Alfa" }, nil)
  eq(result.reason, "Odbiorcy niedostępni — wiadomość głosowa nie wysłana")
  controller = voiceController(oneVoicePlan({ "Brak" }))
  result = f.logic.sendVosPreview(host, controller, { "Alfa" }, function(v) doneResults[#doneResults + 1] = v end)
  eq(result.ok, false)
end)

test("VoS domyka bledy nog oraz pojedynczy i grupowy sukces", function()
  local f = fixture()
  local host = contact("Host"); local rc = contact("Alfa"); f.logic.contacts = { rc }
  f.logic.gateForms = function() return false end
  local controller = voiceController(oneVoicePlan())
  local final = {}
  f.logic.onVosPreviewChanged = function() error("IGNORED") end
  local result = f.logic.sendVosPreview(host, controller, { "Alfa" }, function(v) final[#final + 1] = v end)
  eq(result.ok, true); eq(result.entry.status, "failed")
  eq(final[#final].failed[1].reason, "zła forma"); eq(controller.cancelled, true)

  f = fixture(); host = contact("Host"); rc = contact("Alfa"); f.logic.contacts = { rc }
  controller = voiceController(oneVoicePlan())
  withMissingDependency("arkszept.vos", function()
    result = f.logic.sendVosPreview(host, controller, { "Alfa" }, nil)
  end)
  eq(result.entry.status, "failed"); contains(f.statuses[#f.statuses].text, "")

  f = fixture(); host = contact("Host"); rc = contact("Alfa"); f.logic.contacts = { rc }
  controller = voiceController(oneVoicePlan())
  local originalWire = upvalue(f.logic.sendVosPreview, "wire")
  local wireProxy = setmetatable({ buildVoiceInner = function() error("LIMIT") end }, { __index = originalWire })
  withUpvalue(f.logic.sendVosPreview, "wire", wireProxy, function()
    result = f.logic.sendVosPreview(host, controller, { "Alfa" }, nil)
  end)
  eq(result.entry.status, "failed"); eq(final[1].failed[1].reason, "zła forma")

  f = fixture(); host = contact("Host"); rc = contact("Alfa"); rc.bearer = "telepatia"; f.logic.contacts = { rc }
  controller = voiceController(oneVoicePlan())
  local cooldowns = {}
  f.logic.vosCooldownStart = function(source) cooldowns[#cooldowns + 1] = source end
  f.logic.onVosPreviewChanged = nil
  final = {}
  result = f.logic.sendVosPreview(host, controller, { "Alfa" }, function(v) final[#final + 1] = v end)
  eq(result.ok, true); eq(finishVoicePending(f), 1)
  eq(result.entry.status, "delivered"); eq(cooldowns[1], "mic"); eq(final[1].ok, true)

  f = fixture(); host = contact("Host")
  local a = contact("Alfa"); a.bearer = nil
  local b = contact("Beta"); f.logic.contacts = { a, b }
  controller = voiceController(oneVoicePlan({ "Alfa", "Beta" },
    { { name = "Pominiety", reason = "powod" } }))
  controller.preview.sourceName = "plik"
  cooldowns = {}
  f.logic.vosCooldownStart = function(source) cooldowns[#cooldowns + 1] = source end
  f.logic.onVosPreviewChanged = function() error("IGNORED") end
  result = f.logic.sendVosPreview(host, controller, { "Alfa", "Beta" }, nil)
  eq(#result.entry.recipients, 2)
  eq(finishVoicePending(f), 1); eq(finishVoicePending(f), 1)
  eq(result.entry.status, "delivered"); eq(#cooldowns, 1); eq(cooldowns[1], "file")

  f = fixture(); host = contact("Host"); rc = contact("Alfa"); f.logic.contacts = { rc }
  controller = voiceController(oneVoicePlan())
  withUpvalue(f.logic.sendVosPreview, "sendMulticastLeg", function(_, _, _, leg, _, _, advance)
    leg.status = "failed"; leg.reason = nil; advance()
  end, function()
    final = {}
    result = f.logic.sendVosPreview(host, controller, { "Alfa" }, function(v) final[#final + 1] = v end)
  end)
  eq(final[1].failed[1].reason, "niedoręczono")
end)


local function imageIosStub()
  return {
    IMAGE_CAPTION_MAX_BYTES = 100,
    IMAGE_MAX_LINES = 6,
    IOS_COOLDOWN_LS_KEY = "ios-cooldown",
    imageFits = function() return true end,
    imageLines = function() return 1 end,
  }
end

local function smallImage()
  return { format = 1, width = 10, height = 20, caption = "opis", bytes = { 1, 2, 3 } }
end

local function withImageDeps(f, utf8Stub, iosStub, wireOverrides, action)
  withModule("arkszept.utf8", utf8Stub or { encode = function() return { 1 } end }, nil, function()
    withModule("arkszept.ios", iosStub or imageIosStub(), nil, function()
      local original = upvalue(f.logic.sendImage, "wire")
      local proxy = setmetatable(wireOverrides or {}, { __index = original })
      withUpvalue(f.logic.sendImage, "wire", proxy, action)
    end)
  end)
end

test("cooldown obrazu obsluguje brak modulu preferencji i hooka", function()
  local f = fixture()
  withMissingDependency("arkszept.ios", function()
    eq(f.logic.iosCooldownLeft(), 0)
    withGlobal("savePrefs", function() end, function() f.logic.iosCooldownStart() end)
  end)
  local ios = imageIosStub()
  ios.cooldownRemaining = function(now, raw) return raw == "raw" and 9 or 8 end
  withModule("arkszept.ios", ios, nil, function()
    f.logic.nowMs = function() return 100 end
    withGlobal("loadPrefs", nil, function() eq(f.logic.iosCooldownLeft(), 8) end)
    withGlobal("loadPrefs", function(key) eq(key, "ios-cooldown"); return "raw" end,
      function() eq(f.logic.iosCooldownLeft(), 9) end)
    f.logic.onIosCooldownChanged = nil
    withGlobal("savePrefs", nil, function() f.logic.iosCooldownStart() end)
    local saved = {}
    f.logic.onIosCooldownChanged = function() error("IGNORED") end
    withGlobal("savePrefs", function(key, value)
      saved[#saved + 1] = { key = key, value = value }; error("IGNORED")
    end, function() f.logic.iosCooldownStart() end)
    eq(saved[1].key, "ios-cooldown"); eq(saved[1].value, "100")
  end)
  eq(f.logic.imageLabelText(1, 2, nil), "obraz (1×2)")
  eq(f.logic.imageLabelText(1, 2, ""), "obraz (1×2)")
  eq(f.logic.imageLabelText(1, 2, "opis"), "obraz (1×2) — opis")
end)

test("sendImage domyka wszystkie odmowy przed szyfrowaniem", function()
  local f = fixture()
  local result = f.logic.sendImage(nil, nil)
  eq(result.ok, false); eq(result.reason, "Błąd wysyłki")
  result = f.logic.sendImage(contact(), nil); eq(result.ok, false)
  local c = contact(); c.encryptOut = false
  result = f.logic.sendImage(c, smallImage()); contains(result.reason, "szyfrowania")
  c = contact(); c.machine = nil
  result = f.logic.sendImage(c, smallImage()); contains(result.reason, "Brak parowania")
  c = contact(); c.machine.session.active = false
  result = f.logic.sendImage(c, smallImage()); eq(result.ok, false)
  c = contact(); c.machine.peerCaps = nil
  result = f.logic.sendImage(c, smallImage()); contains(result.reason, "starszą")
  c.machine.peerCaps = "nie-liczba"
  result = f.logic.sendImage(c, smallImage()); eq(result.ok, false)
  c = contact(); c.machine.peerCaps = 2
  f.logic.iosCooldownLeft = function() return 61000 end
  result = f.logic.sendImage(c, smallImage()); contains(result.reason, "1:01")
  f.logic.iosCooldownLeft = function() return 0 end

  withImageDeps(f, { encode = function()
    local out = {}; for i = 1, 101 do out[i] = 1 end; return out
  end }, nil, nil, function()
    result = f.logic.sendImage(c, smallImage())
  end)
  contains(result.reason, "Podpis za długi")
  c = contact(); c.machine.peerCaps = 2; f.logic.iosCooldownLeft = function() return 0 end
  withImageDeps(f, nil, nil, nil, function()
    result = f.logic.sendImage(c, { format = 1, width = 1, height = 1, bytes = nil })
  end)
  contains(result.reason, "Pusty plik")
  withImageDeps(f, nil, nil, nil, function()
    result = f.logic.sendImage(c, { format = 1, width = 1, height = 1, bytes = {} })
  end)
  eq(result.ok, false)
  local ios = imageIosStub(); ios.imageFits = function() return false end
  withImageDeps(f, nil, ios, nil, function() result = f.logic.sendImage(c, smallImage()) end)
  contains(result.reason, "za duży")
  ios = imageIosStub(); ios.imageLines = function() return 3 end
  c.bearer = "telepatia"
  withImageDeps(f, nil, ios, nil, function() result = f.logic.sendImage(c, smallImage()) end)
  contains(result.reason, "telepatię")
end)

test("sendImage domyka TTL parse przygotowanie i odmowe seal", function()
  local f = fixture()
  local c = contact(); c.machine.peerCaps = 2
  f.logic.iosCooldownLeft = function() return 0 end
  f.logic.loadTtlSec = nil
  f.logic.msgIdOfFrame = function() return "MSG" end
  f.sendResult = { ok = true }
  local result
  withImageDeps(f, { encode = function() return nil end }, nil,
    { parseFrame2 = function() return nil end }, function()
      result = f.logic.sendImage(c, smallImage())
    end)
  eq(result.ok, true); eq(result.entry.counter, nil); eq(result.entry.image.caption, "opis")

  c = contact(); c.machine.peerCaps = 2
  f.logic.loadTtlSec = function(name) eq(name, "Alfa"); return 3 end
  f.logic.nowMs = function() return 1000 end
  local img = smallImage(); img.caption = nil
  withImageDeps(f, nil, nil, { parseFrame2 = function() return {} end }, function()
    result = f.logic.sendImage(c, img)
  end)
  eq(result.entry.ttlSec, 3); eq(result.entry.expiresAt, 4000)
  eq(result.entry.epoch, "000fff"); eq(result.entry.image.caption, "")
  withImageDeps(f, nil, nil, { parseFrame2 = function() return { counter = 0 } end }, function()
    result = f.logic.sendImage(c, smallImage())
  end)
  eq(result.entry.counter, 0)

  withImageDeps(f, nil, nil, { buildImageInner = function() error("BAD") end }, function()
    result = f.logic.sendImage(c, smallImage())
  end)
  eq(result.reason, "Błąd przygotowania obrazu")
  c.machine.session.seal = function() return { ok = false, reason = "seal" } end
  withImageDeps(f, nil, nil, nil, function() result = f.logic.sendImage(c, smallImage()) end)
  contains(result.reason, "seal")
end)

test("sendImage wykonuje timeout bez rekordu i wpisu oraz odmowe transportu", function()
  local f = fixture()
  local c = contact(); c.machine.peerCaps = 2
  f.logic.iosCooldownLeft = function() return 0 end
  f.logic.loadTtlSec = nil
  f.logic.msgIdOfFrame = function() return "MSG" end
  f.sendResult = { ok = true }
  local pending = {}
  setUpvalue(f.logic.sendImage, "pendingSends", pending)
  local callback
  local result
  withGlobal("tempTimer", function(_, fn) callback = fn; return 61 end, function()
    withImageDeps(f, nil, nil, nil, function() result = f.logic.sendImage(c, smallImage()) end)
  end)
  for key in pairs(pending) do pending[key] = nil end
  callback(); eq(result.entry.status, "pending")

  withGlobal("tempTimer", function(_, fn) callback = fn; return 62 end, function()
    withImageDeps(f, nil, nil, nil, function() result = f.logic.sendImage(c, smallImage()) end)
  end)
  for _, p in pairs(pending) do p.entry = nil end
  callback(); eq(result.entry.status, "pending")

  withGlobal("tempTimer", function(_, fn) callback = fn; return 63 end, function()
    withImageDeps(f, nil, nil, nil, function() result = f.logic.sendImage(c, smallImage()) end)
  end)
  callback(); eq(result.entry.status, "failed")

  f.sendResult = { ok = false, reason = "offline" }
  local killed = 0
  withGlobal("tempTimer", function() return 64 end, function()
    withGlobal("killTimer", function(id) eq(id, 64); killed = killed + 1 end, function()
      withImageDeps(f, nil, nil, nil, function() result = f.logic.sendImage(c, smallImage()) end)
    end)
  end)
  eq(result.ok, false); eq(result.entry.status, "failed"); eq(killed, 1)
  contains(result.reason, "offline")
end)

test("handleImage zachowuje odbior bez hooka i pusty podpis", function()
  local f = fixture()
  local c = contact(); c.desync = true
  f.logic.onImageReceived = nil
  withModule("arkszept.ios", imageIosStub(), nil, function()
    withModule("arkszept.utf8", { decode = function() return nil end }, nil, function()
      local entry = f.logic.handleImage(c, { format = 1, width = 2, height = 3,
        caption = nil, bytes = { 1 } }, 7, nil)
      eq(entry.image.caption, ""); eq(c.desync, false)
      entry = f.logic.handleImage(c, { format = 1, width = 2, height = 3,
        caption = {}, bytes = { 1 } }, 8, 6)
      eq(entry.counter, 8)
      f.logic.handleImage(c, { format = 1, width = 2, height = 3 }, 9, 7)
      contains(c.history[#c.history].text, "limit")
    end)
  end)
end)

test("sniffImage rozstrzyga PNG i wszystkie markery JPEG", function()
  local f = fixture()
  eq(f.logic.sniffImage(nil), nil)
  eq(f.logic.sniffImage({ 1, 2, 3 }), nil)
  eq(f.logic.sniffImage({ 137, 80, 78, 71 }), nil)
  local png = { 137, 80, 78, 71, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
    0, 0, 0, 2, 0, 0, 0, 3 }
  local info = f.logic.sniffImage(png)
  eq(info.format, 1); eq(info.width, 2); eq(info.height, 3)
  png[20] = 0; eq(f.logic.sniffImage(png), nil)
  png[20] = 2; png[24] = 0; eq(f.logic.sniffImage(png), nil)
  eq(f.logic.sniffImage({ 1, 2, 3, 4 }), nil)

  local function jpegWithSof(marker, width, height)
    return { 255, 216, 255, marker, 0, 17, 8,
      math.floor(height / 256), height % 256,
      math.floor(width / 256), width % 256 }
  end
  for _, marker in ipairs({ 192, 193, 194, 195, 197, 198, 199, 201, 202, 203, 205, 206, 207 }) do
    info = f.logic.sniffImage(jpegWithSof(marker, 2, 3))
    eq(info.format, 2); eq(info.width, 2); eq(info.height, 3)
  end
  eq(f.logic.sniffImage(jpegWithSof(192, 0, 3)), nil)
  eq(f.logic.sniffImage(jpegWithSof(192, 2, 0)), nil)
  eq(f.logic.sniffImage({ 255, 216, 0, 0 }), nil)
  eq(f.logic.sniffImage({ 255, 216, 0, 0, 0, 0, 0, 0, 0, 0, 0 }), nil)

  for _, marker in ipairs({ 216, 1, 208, 209, 210, 211, 212, 213, 214, 215 }) do
    local bytes = { 255, 216, 255, marker, 255, 192, 0, 17, 8, 0, 2, 0, 3 }
    info = f.logic.sniffImage(bytes)
    eq(info.format, 2); eq(info.width, 3); eq(info.height, 2)
  end
  local filled = { 255, 216, 255, 0, 255, 192, 0, 17, 8, 0, 2, 0, 3 }
  info = f.logic.sniffImage(filled); eq(info.format, 2)
  local segment = { 255, 216, 255, 224, 0, 2, 255, 192, 0, 17, 8, 0, 2, 0, 3 }
  info = f.logic.sniffImage(segment); eq(info.format, 2)
  eq(f.logic.sniffImage({ 255, 216, 255, 224, 0, 1, 0, 0, 0, 0, 0 }), nil)
  eq(f.logic.sniffImage({ 255, 216, 255, 224, 0, 0, 0, 0, 0, 0, 0 }), nil)
end)

test("ostatnie wykonalne warianty domykaja fallbacki i puste wyniki zaleznosci", function()
  local f = fixture()
  eq(f.logic.toggleReactionLocal(nil, 1, "Alfa"), nil)

  local host = contact("Host")
  local rc = contact("Alfa"); rc.bearer = nil
  f.logic.contacts = { rc }
  local seenBearer
  f.logic.gateForms = function(_, bearer) seenBearer = bearer; return true end
  f.logic.vosCooldownStart = function() end
  f.logic.onVosPreviewChanged = nil
  local controller = voiceController(oneVoicePlan())
  local result = f.logic.sendVosPreview(host, controller, { "Alfa" }, nil)
  eq(result.ok, true); eq(result.entry.bearer, "szept"); eq(seenBearer, "szept")
  eq(finishVoicePending(f), 1); eq(result.entry.status, "delivered")

  f = fixture(); host = contact("Host"); rc = contact("Alfa"); f.logic.contacts = { rc }
  controller = voiceController(oneVoicePlan())
  controller.encodeAction = function(variants, done)
    variants[1] = nil
    done({}, nil)
    return true
  end
  result = f.logic.sendVosPreview(host, controller, { "Alfa" }, nil)
  eq(result.ok, false); eq(result.reason, "Odbiorcy niedostępni — wiadomość głosowa nie wysłana")

  f = fixture()
  local c = contact(); c.machine.peerCaps = 2; c.bearer = nil
  f.logic.iosCooldownLeft = function() return 0 end
  f.logic.loadTtlSec = nil
  f.logic.msgIdOfFrame = function() return "MSG" end
  f.sendResult = { ok = true }
  withImageDeps(f, nil, nil, nil, function() result = f.logic.sendImage(c, smallImage()) end)
  eq(result.ok, true); eq(result.entry.bearer, "szept")

  f = fixture()
  local backing = contact()
  local lazy = {}
  local historyReads = 0
  setmetatable(lazy, {
    __index = function(_, key)
      if key == "history" then
        historyReads = historyReads + 1
        if historyReads == 1 then return nil end
      end
      return backing[key]
    end,
    __newindex = function(_, key, value) backing[key] = value end,
  })
  f.logic.contacts = { lazy }
  local entry = { counter = 1 }
  local current = { contactName = "Alfa", ctrl = "del", msgId = "MSG",
    entry = entry, entryRemovedByDelete = true, entryIndex = 1 }
  setUpvalue(f.logic.handleSendError, "sendErrors", { matchError = function() return current end })
  setUpvalue(f.logic.handleSendError, "controlEcho", { discard = function() end })
  setUpvalue(f.logic.handleSendError, "pendingSends", {})
  eq(f.logic.handleSendError("offline", nil), true)
  eq(backing.history[1], entry); eq(current.entryRemovedByDelete, false)
  eq(historyReads, 3)
end)

local ok, err = pcall(function()
  for _, t in ipairs(tests) do
    local testOk, testErr = pcall(t.fn)
    if not testOk then error(t.name .. ": " .. tostring(testErr), 0) end
    print("PASS logic-boundaries/" .. t.name)
  end
end)
package.loaded["arkszept.logic"] = originalLogic
package.preload["arkszept.logic"] = originalLogicPreload
package.loaded["arkszept.transport"] = originalTransport
package.loaded["arkszept.wire"] = originalWire
package.preload["arkszept.wire"] = originalWirePreload
package.preload["arkszept.transport"] = originalTransportPreload
assert(ok, err)
print("LOGIC BOUNDARIES OK: " .. #tests .. " grup")

return function() end
