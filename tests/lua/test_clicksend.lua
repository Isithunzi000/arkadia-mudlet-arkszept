-- Testy M7b-fix: klikniecia parowania w logice SAME wysylaja ramke na
-- drut. rp 4.0.2 1:1 — doPairClick (index.ts:4140), doAcceptClick
-- (:4185), doUnpairClick (:4230), doResetNotifyClick (:4268) kazde
-- konczy sie sendFrameLines(c, frame, msgId [, "szept"]). Port zwracal
-- ramke z logiki, a UI (ui.switchTo / M.onAction) odrzucalo wynik —
-- oferta/akceptacja nigdy nie wylatywaly z klienta (luka wykryta
-- przez scenariusz E2E M7b: tests/arkszept-ios-mudlet-www.test.mjs).
-- Runner: tests/lua/run.lua.

local function read(path)
  local f = assert(io.open(path, "rb"), "brak pliku: " .. path)
  local s = f:read("*a")
  f:close()
  return s
end

local SRC_LOGIC = read("src/arkszept/logic.lua")

local function assertIn(good, hay, what)
  assert(string.find(hay, good, 1, true), what .. " nie zawiera: " .. good)
end

local function fnBody(name)
  local i = string.find(SRC_LOGIC, "function M." .. name .. "(", 1, true)
  assert(i, "brak funkcji " .. name)
  return string.sub(SRC_LOGIC, i, i + 4000)
end

-- ============ Straznik: wszystkie cztery kliki wysylaja ramke ============

local function t_straznicy()
  -- rp: kazdy klik sam wysyla ramke (sendFrameLines w ciele, nie
  -- zwrot do UI — w rp UI nie dobiera sie do ramki kontrolnej)
  assertIn("sendFrameLines", fnBody("doPairClick"),
    "doPairClick wysyla ramke")
  assertIn("sendFrameLines", fnBody("doAcceptClick"),
    "doAcceptClick wysyla ramke")
  assertIn("sendFrameLines", fnBody("doUnpairClick"),
    "doUnpairClick wysyla ramke")
  assertIn("sendFrameLines", fnBody("doResetNotifyClick"),
    "doResetNotifyClick wysyla ramke")
  -- parowanie wylacznie szeptem (rp: forceBearer "szept" w ofercie
  -- i akceptacji — osoba na lokacji, wymaga celownika)
  local p = fnBody("doPairClick")
  assertIn('"szept"', p, "doPairClick forceBearer szept")
  local a = fnBody("doAcceptClick")
  assertIn('"szept"', a, "doAcceptClick forceBearer szept")
end

-- ============ Funkcjonalnie: ramka naprawde wylatuje przez send() ========

local wire
local sent -- nagrane komendy gry

local function loadCrypto(name)
  local chunk = assert(loadfile("src/arkszept/crypto_lua/" .. name))
  return chunk()
end

local function loadHarness()
  _G.arkszept = { crypto = {} }
  _G.arkszept.crypto.sha256 = loadCrypto("sha256.lua")
  _G.SHA256_MODULE = setmetatable({}, { __index = function(_, k)
    return _G.arkszept.crypto.sha256[k] end })
  _G.arkszept.crypto.hmac = loadCrypto("hmac.lua")
  _G.HMAC_MODULE = setmetatable({}, { __index = function(_, k)
    return _G.arkszept.crypto.hmac[k] end })
  _G.arkszept.crypto.hkdf = loadCrypto("hkdf.lua")
  _G.arkszept.crypto.aes_gcm = loadCrypto("aes_gcm.lua")
  _G.arkszept.crypto.x25519 = loadCrypto("x25519.lua")
  _G.arkszept.base32 = assert(loadfile("src/arkszept/base32.lua"))()
  _G.arkszept.utf8 = assert(loadfile("src/arkszept/utf8.lua"))()

  for _, m in ipairs({ "arkszept.wire", "arkszept.logic",
                       "arkszept.transport", "arkszept.storage",
                       "arkszept.timers", "arkszept.ui",
                       "arkszept.wiring" }) do
    package.loaded[m] = nil
  end

  wire = assert(loadfile("src/arkszept/wire.lua"))()
  package.preload["arkszept.wire"] = function() return wire end

  package.preload["arkszept.storage"] = function()
    return {
      loadContacts = function() return {} end,
      saveContacts = function() end,
      loadMachineSnapshot = function() return nil end,
      saveMachineSnapshot = function() end,
      loadTtlSec = function() return nil end,
    }
  end
  package.preload["arkszept.timers"] = function()
    return { after = function() return nil end,
             cancel = function() end, every = function() return nil end }
  end
  package.preload["arkszept.ui"] = function()
    return { renderActiveHistory = function() end }
  end
  -- transport PRAWDZIWY (sendFrameLines 1:1 rp -> EXPORT.send -> send)
  package.preload["arkszept.transport"] = function()
    return assert(loadfile("src/arkszept/transport.lua"))()
  end

  sent = {}
  _G.send = function(cmd, echoCmd) sent[#sent + 1] = tostring(cmd) end

  local logic = assert(loadfile("src/arkszept/logic.lua"))()
  return logic
end

-- deterministyczna maszyna (jak w test_ingest: skalar bez losowosci;
-- bajt rozrozniajacy NIE w priv[1] — clamp X25519 zeruje dolne 3 bity)
local function mkMachine(byte)
  local n = 0
  return wire.newContactMachine2{
    generateKeyPair = function()
      n = n + 1
      local priv = {}
      for i = 1, 32 do priv[i] = 0 end
      priv[3] = byte
      priv[2] = n
      return { priv = priv, pub = wire.x25519Base(priv) }
    end,
    persist = function() return true end,
    setTimeoutFn = function() return 1 end,
    clearTimeoutFn = function() end,
    snapshot = nil,
    caps = 0,
  }
end

local function mkContact(name, dative, machine)
  return { name = name, genitive = name:lower(), dative = dative,
           history = {}, machine = machine, desync = false }
end

local function t_pair_click_sends_offer()
  local logic = loadHarness()
  local c = mkContact("Bob", "bob", mkMachine(7))
  logic.doPairClick(c)
  assert(#sent > 0, "oferta: zero komend na drucie")
  assertIn("szepnij bob", sent[1], "oferta idzie do Boba (celownik)")
  assert(c.machine.state == "oczekuje",
    "oferta: stan maszyny = oczekuje, jest " .. tostring(c.machine.state))
end

local function t_accept_click_sends_accept()
  local logic = loadHarness()
  -- A oferuje, B widzi oferte (rxOffer) — klik Akceptuj u B wysyla ramke
  local mA, mB = mkMachine(7), mkMachine(9)
  -- po drucie leca bajty — odbiorca parsuje jak gra (wire.parseFrame2)
  local offer = assert(wire.parseFrame2(mA.clickPair().frame))
  mB.rxOffer(offer.pub, offer.caps)
  local c = mkContact("Ala", "ali", mB)
  logic.doAcceptClick(c)
  assert(#sent > 0, "akceptacja: zero komend na drucie")
  assertIn("szepnij ali", sent[1], "akceptacja idzie do Ali (celownik)")
end

return function()
  t_straznicy()
  t_pair_click_sends_offer()
  t_accept_click_sends_accept()
end
