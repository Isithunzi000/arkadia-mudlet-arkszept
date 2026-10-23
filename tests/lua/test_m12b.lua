-- Testy M12b — porzadki UI 4.0.9/4.0.12/4.0.13 1:1 z dg:
--  * 4.0.12 (index.ts:4217-4233): "Ustawienia" na pierwszej pozycji
--    menu rozmowy (w 1-panelu stopka listy z gearem znika — z rozmowy
--    nie bylo jak wejsc w ustawienia);
--  * 4.0.9 pkt 2 (index.ts:3020-3029): ikona emoji bramkowana jak
--    Wyslij (canSend) + encOn — emoji jedzie wylacznie po szyfrze;
--    tooltipe werbatim;
--  * 4.0.13 (index.ts:3073-3079, 3199-3207): podglad ostatniego wpisu
--    w wierszu listy z maskowaniem TTL ("znikająca wiadomość") +
--    badge nieprzeczytanych nie dla aktywnej rozmowy.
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

local function openPanel()
  if not host.isOpen() then stub.feedAlias("/arkszept") end
  assert(host.isOpen(), "fixture: panel otwarty")
end

local function tooltipOf(name)
  return stub.state().widgets.tooltips[name]
end

local function clickOf(name)
  return stub.state().widgets.clicks[name]
end

-- ============ 4.0.12: Ustawienia pierwsze w menu rozmowy ============

local function t_menu_settings_first()
  assert(ui.MENU_ITEMS[1].action == "settings"
      and ui.MENU_ITEMS[1].label == "Ustawienia",
    "4.0.12: pierwsza pozycja menu = Ustawienia, jest: "
      .. tostring(ui.MENU_ITEMS[1].label))
  local c = pairedWorld("Robert", "roberta", "robertowi", 61)
  openPanel()
  ui.switchTo("Robert")
  ui.toggleMenu()
  host.repaint()
  assert(clickOf("arkszeptPanel/menu/settings") ~= nil,
    "menu maluje pozycje Ustawienia")
  stub.click("arkszeptPanel/menu/settings")
  assert(ui.viewState().settingsOpen == true,
    "klik Ustawienia w menu -> widok ustawien (dg openSettingsView)")
  ui.closeSettingsView()
  host.repaint()
end

-- ============ 4.0.9 pkt 2: gate ikony emoji ============

local function t_emoji_gate_unpaired()
  seedEntropy()
  local c = wiring.addContact("Sylwek", "sylwka", "sylwkowi")
  openPanel()
  ui.switchTo("Sylwek")
  host.repaint()
  stub.click("arkszeptPanel/comp/emoji")
  assert(ui.viewState().emojiOpen == false,
    "niesparowany: klik emoji bez efektu (dg toolEmoji.disabled)")
  assert(tooltipOf("arkszeptPanel/comp/emoji")
      == "Emoji wymagają szyfrowania — sparuj kontakt, aby używać",
    "tooltip gate niesparowany (dg werbatim), jest: "
      .. tostring(tooltipOf("arkszeptPanel/comp/emoji")))
end

local function t_emoji_gate_plain()
  local c = pairedWorld("Tadeusz", "tadeusza", "tadeuszowi", 62)
  c.encryptOut = false
  openPanel()
  ui.switchTo("Tadeusz")
  host.repaint()
  stub.click("arkszeptPanel/comp/emoji")
  assert(ui.viewState().emojiOpen == false,
    "jawny tryb: klik emoji bez efektu (dg: zwyklym szeptem emoji "
      .. "nie dojdzie)")
  assert(tooltipOf("arkszeptPanel/comp/emoji") == "Emoji działają tylko"
      .. " przy szyfrowaniu — włącz „Szyfruj szepty”",
    "tooltip gate jawny tryb (dg werbatim), jest: "
      .. tostring(tooltipOf("arkszeptPanel/comp/emoji")))
  c.encryptOut = true
  host.repaint()
  stub.click("arkszeptPanel/comp/emoji")
  assert(ui.viewState().emojiOpen == true,
    "sparowany + szyfrowanie: klik emoji otwiera panel")
  ui.onComposerEvent("emoji-toggle") -- zamknij na koniec scenariusza
  assert(tooltipOf("arkszeptPanel/comp/emoji") == "Wstaw emoji",
    "tooltip aktywny (dg werbatim), jest: "
      .. tostring(tooltipOf("arkszeptPanel/comp/emoji")))
end

-- ============ 4.0.13: podglad w wierszu listy + maska TTL ============

local function t_preview_mask()
  assert(type(ui.contactPreview) == "function", "contactPreview istnieje")
  seedEntropy()
  local c = wiring.addContact("Wieslaw", "wieslawa", "wieslawowi")
  -- pusta historia -> "—"
  assert(ui.contactPreview(c) == "—", "pusta historia -> —")
  -- zwykly wpis: pierwsza linia
  logic.appendHistory(c, { kind = "msg", dir = "in",
    text = "pierwsza linia\ndruga linia", ts = os.time() })
  assert(ui.contactPreview(c) == "pierwsza linia",
    "podglad = pierwsza linia ostatniego wpisu (dg)")
  -- wpis bez tekstu -> "• • •"
  logic.appendHistory(c, { kind = "msg", dir = "in", ts = os.time() })
  assert(ui.contactPreview(c) == "• • •", "wpis bez tekstu -> • • • (dg)")
  -- wpis TTL: maskowanie tresci (4.0.13)
  logic.appendHistory(c, { kind = "msg", dir = "in", text = "tajne",
    ttlSec = 60, ts = os.time() })
  assert(ui.contactPreview(c) == "znikająca wiadomość",
    "TTL: podglad maskowany (dg), jest: " .. tostring(ui.contactPreview(c)))
  -- host maluje podglad w wierszu listy (dwa panele: lista + rozmowa)
  openPanel()
  host.setWidthMode("szeroka")
  ui.switchTo("Wieslaw")
  host.repaint()
  local found = false
  for name, _ in pairs(stub.state().widgets.echoes) do
    if string.find(name, "/list/") and string.find(name, "/prev$") then
      local e = stub.echoesOf(name)
      if e[#e] == "znikająca wiadomość" then found = true end
    end
  end
  assert(found, "host maluje podglad z maska TTL w wierszu listy")
end

-- ============ 4.0.13: badge nie dla aktywnej rozmowy ============

local function t_badge_active_skip()
  local cA = pairedWorld("Zbyszek", "zbyszka", "zbyszkowi", 64)
  local cB = pairedWorld("Anatol", "anatola", "anatolowi", 65)
  openPanel()
  host.setWidthMode("szeroka")
  ui.switchTo("Zbyszek")
  -- forcuj liczniki po switchTo (switchTo zeruje na otwartym panelu)
  cA.unseenCount = 3
  cB.unseenCount = 2
  host.repaint()
  local badgeActive, badgeOther = false, false
  for name, rec in pairs(stub.state().widgets.byName) do
    -- tylko WIDOCZNE badge'e: host chowa stara etykiete przez hideZone
    -- przy kazdym repaint (tekst w slocie zostaje — dg przemalowuje DOM)
    if rec.visible ~= false
        and string.find(name, "/list/") and string.find(name, "/badge$") then
      local e = stub.echoesOf(name)
      if e[#e] == "3" then badgeActive = true end
      if e[#e] == "2" then badgeOther = true end
    end
  end
  assert(not badgeActive,
    "dg: aktywna rozmowa nie dostaje badge'a")
  assert(badgeOther, "dg: nieaktywna rozmowa z unseen ma badge")
end

return function()
  t_menu_settings_first()
  t_emoji_gate_unpaired()
  t_emoji_gate_plain()
  t_preview_mask()
  t_badge_active_skip()
end
