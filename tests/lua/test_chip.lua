-- Testy M12a — B2: chip "nowe ponizej" + semantyka nieprzeczytanych
-- 1:1 z dg 4.0.15 (index.ts:3644-3649 renderNewBelow, 3734-3775
-- appendHistory wasAtBottom, 3780-3789 onHistoryScroll/
-- applyScrollForActive, 8132-8136 klik chipa). Roznica platformowa
-- (udokumentowana): minikonsola Mudleta nie raportuje pozycji scrolla
-- — po repaint jest zawsze na dole, wiec "atBottom" = "rozmowa
-- widoczna" (aktywna + panel otwarty + zaden modal w strefie historii).
-- Harness: pelny stos modulow jak test_b5. Runner: tests/lua/run.lua.

local stub = assert(loadfile("tests/lua/mudlet_stub.lua"))()
stub.install()
_G.arkszept = { crypto = {} }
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

local wiring = loaded.wiring
local logic = loaded.logic
local wire = loaded.wire
local ui = loaded.ui
local host = loaded.host

local function mkPeer(byte)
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

local function textInner(s)
  local inner = { wire.INNER2_TEXT }
  for i = 1, #s do inner[#inner + 1] = string.byte(s, i) end
  return inner
end

local function feed(name, lines, bearer)
  for _, ln in ipairs(lines) do
    local ok = wiring.ingestIncomingLine(name, ln, bearer or "szept")
    assert(ok, "ingest bez wyjatku: " .. tostring(wiring.lastIngestError))
  end
end

local function seedEntropy()
  for i = 1, 70 do wiring.stirEntropy("test-" .. i) end
end

local function pairedWorld(name, genitive, dative, peerByte)
  seedEntropy()
  local c = wiring.addContact(name, genitive, dative)
  local peer = mkPeer(peerByte or 13)
  local our = c.machine:clickPair()
  local offer = assert(wire.parseFrame2(our.frame))
  peer.rxOffer(offer.pub, offer.caps)
  local acc = peer.clickAccept()
  feed(name, wire.armorPayload(acc.frame, "AAB"))
  assert(c.machine.state == "sparowany", "fixture: sparowany")
  return c, peer
end

local function peerText(peer, name, s, counter)
  local sealed = peer.session.seal(textInner(s))
  feed(name, wire.armorPayload(sealed.frame, wire.msgIdFromCounter(counter)))
end

local function openPanel()
  if not host.isOpen() then stub.feedAlias("/arkszept") end
  assert(host.isOpen(), "fixture: panel otwarty")
end

local function closePanel()
  if host.isOpen() then stub.feedAlias("/arkszept") end
  assert(not host.isOpen(), "fixture: panel zamkniety")
end

-- ============ B2: wiadomosc do ogladanej rozmowy nie liczy unseen ====

local function t_unseen_skip_when_viewing()
  local c, peer = pairedWorld("Marek", "marka", "markowi", 51)
  openPanel()
  ui.switchTo("Marek")
  host.repaint()
  peerText(peer, "Marek", "jestes", 0)
  assert(c.unseenCount == 0,
    "dg appendHistory: aktywna rozmowa na dole -> bez licznika, jest: "
      .. tostring(c.unseenCount))
end

-- ============ regresja: inny kontakt / zamkniety panel licza dalej ===

local function t_unseen_other_and_closed()
  local cM, peerM = pairedWorld("Norbert", "norberta", "norbertowi", 52)
  local c2, peer2 = pairedWorld("Oktawian", "oktawiana", "oktawianowi", 54)
  openPanel()
  ui.switchTo("Norbert")
  host.repaint()
  -- baza: rx accept wpisuje sie przez appendHistory (dg 1593-1607) —
  -- fixture parowania sam liczy +1, gdy rozmowy nie ogladamy (M12c-1)
  local u0 = c2.unseenCount or 0
  peerText(peer2, "Oktawian", "halo", 0)
  assert(c2.unseenCount == u0 + 1, "inny kontakt: unseen +1 (dg), jest: "
    .. tostring(c2.unseenCount) .. " (baza " .. tostring(u0) .. ")")
  -- zamkniety panel: wiadomosc do aktywnego kontaktu tez liczy (dg)
  closePanel()
  peerText(peerM, "Norbert", "druga", 0)
  assert(cM.unseenCount == 1, "zamkniety panel: unseen +1 (dg)")
end

-- ============ switchTo na otwartym panelu oznacza jako przeczytane ===

local function t_switchto_marks_read()
  local c, peer = pairedWorld("Patryk", "patryka", "patrykowi", 55)
  closePanel()
  -- baza: rx accept liczy unseen przez appendHistory (dg, M12c-1)
  local u0 = c.unseenCount or 0
  peerText(peer, "Patryk", "nie przeczytane", 0)
  peerText(peer, "Patryk", "tez nie", 1)
  assert(c.unseenCount == u0 + 2, "fixture: 2 nieprzeczytane ponad baze, jest: "
    .. tostring(c.unseenCount) .. " (baza " .. tostring(u0) .. ")")
  openPanel()
  ui.switchTo("Patryk")
  host.repaint()
  assert(c.unseenCount == 0,
    "dg applyScrollForActive: ogladanie rozmowy zeruje licznik, jest: "
      .. tostring(c.unseenCount))
end

-- ============ chip "nowe ponizej": modal kryje historie -> unseen ====

local function t_chip_modal()
  local c3, peer3 = pairedWorld("Olgierd", "olgierda", "olgierdowi", 53)
  openPanel()
  ui.switchTo("Olgierd")
  host.repaint()
  -- modal w strefie historii (Ustawienia) kryje rozmowe -> +1 (dg
  -- historyModalOpen)
  ui.openSettingsView()
  peerText(peer3, "Olgierd", "pod modalem", 0)
  assert(c3.unseenCount == 1,
    "modal kryje historie -> unseen +1 (dg), jest: " .. tostring(c3.unseenCount))
  ui.closeSettingsView()
  host.repaint()
  local chip = stub.state().widgets.byName["arkszeptPanel/hist/newbelow"]
  assert(chip ~= nil and chip.visible ~= false,
    "B2: chip 'nowe ponizej' namalowany dla aktywnej rozmowy z unseen")
  local chipEcho = stub.echoesOf("arkszeptPanel/hist/newbelow")
  assert(chipEcho[#chipEcho]
      and string.find(chipEcho[#chipEcho], "nowe poniżej", 1, true),
    "tekst chipa z dg (v nowe ponizej N), jest: "
      .. tostring(chipEcho[#chipEcho]))
  stub.click("arkszeptPanel/hist/newbelow")
  assert(c3.unseenCount == 0, "klik chipa -> oznacz przeczytane (dg)")
  host.repaint()
  local chip2 = stub.state().widgets.byName["arkszeptPanel/hist/newbelow"]
  assert(chip2 == nil or chip2.visible == false,
    "chip znika po oznaczeniu przeczytanych")
end

return function()
  t_unseen_skip_when_viewing()
  t_unseen_other_and_closed()
  t_switchto_marks_read()
  t_chip_modal()
end
