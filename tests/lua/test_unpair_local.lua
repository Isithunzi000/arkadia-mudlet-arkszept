-- Testy MP-08/3e — wycofanie lokalnego rozparowania (unpairLocal).
-- Norma dg 4.2.4 / www 1.7.6 (skan 2026-12-15): zero odwolan na
-- unpairLocal/unpair-local — operacja zniknela z pluginow wzorcowych.
-- Port kasuje M.doUnpairLocalClick, pozycje menu i tooltip; zdalny UNPAIR
-- (doUnpairClick: seal -> persist -> wysylka -> teardown) zostaje bez
-- zmian i jest jedyna kasacja parowania. Klasy: structural (brak sladow),
-- behavioral (menu i dispatch), positive/negative. Runner: tests/lua/run.lua.

package.path = "./src/?.lua;./src/?/init.lua;" .. package.path

local function eq(a, b, msg)
  assert(a == b, (msg or "rownosc") .. ": " .. tostring(a) .. " ~= " .. tostring(b))
end
local function yes(v, msg) assert(v, msg or "oczekiwano wartosci prawdziwej") end
local function contains(value, needle, msg)
  assert(string.find(tostring(value), needle, 1, true) ~= nil,
    (msg or "fragment") .. ": " .. tostring(value) .. " nie zawiera " .. needle)
end
local function notContains(value, needle, msg)
  assert(string.find(tostring(value), needle, 1, true) == nil,
    (msg or "brak fragmentu") .. ": " .. tostring(value) .. " zawiera " .. needle)
end

-- --- zachowane oryginaly do sprzatnia (jeden proces runnera) ---
local oldArkszept = _G.arkszept
local oldLoaded = {
  logic = package.loaded["arkszept.logic"],
  transport = package.loaded["arkszept.transport"],
  ui = package.loaded["arkszept.ui"],
  wire = package.loaded["arkszept.wire"],
}
local oldPreload = {
  logic = package.preload["arkszept.logic"],
  ui = package.preload["arkszept.ui"],
}

-- --- preambula krypto (jak w test_logic_zz_boundaries / wrap XML) ---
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

-- uchwycone przed grupami UI (uiFixture podmienia _G.arkszept)
local CRYPTO, BASE32, UTF8 = _G.arkszept.crypto, _G.arkszept.base32,
  _G.arkszept.utf8

local function logicFixture()
  local calls = {}
  _G.arkszept = { crypto = CRYPTO, base32 = BASE32, utf8 = UTF8 }
  _G.arkszept.transport = { sendFrameLines = function(_, frame)
    calls[#calls + 1] = { frame = frame } return { ok = true } end }
  package.loaded["arkszept.transport"] = _G.arkszept.transport
  package.preload["arkszept.transport"] = function()
    return _G.arkszept.transport end
  package.loaded["arkszept.wire"] = assert(loadfile("src/arkszept/wire.lua"))()
  _G.arkszept.wire = package.loaded["arkszept.wire"]
  package.preload["arkszept.wire"] = function() return _G.arkszept.wire end
  package.loaded["arkszept.logic"] = nil
  package.preload["arkszept.logic"] = function()
    return assert(loadfile("src/arkszept/logic.lua"))() end
  local f = { calls = calls, statuses = {}, prints = {} }
  local logic = require("arkszept.logic")
  assert(type(logic.sendText) == "function", "fixture: pelny modul logiki")
  f.logic = logic
  logic.contacts = {}
  logic.setStatus = function(text, kind) f.statuses[#f.statuses + 1] = { text = text, kind = kind } end
  logic.onContactsPersist = function() f.persisted = (f.persisted or 0) + 1 end
  logic.printGame = function(text) f.prints[#f.prints + 1] = text end
  return f
end

local SRC = {
  logic = (function()
    local fh = assert(io.open("src/arkszept/logic.lua", "rb"))
    local s = fh:read("*a") fh:close() return s
  end)(),
  ui = (function()
    local fh = assert(io.open("src/arkszept/ui.lua", "rb"))
    local s = fh:read("*a") fh:close() return s
  end)(),
}

-- ============ structural: zero sladow wycofanej operacji ============

local function t_logic_no_local_unpair()
  notContains(SRC.logic, "doUnpairLocalClick",
    "logika: brak wycofanej operacji lokalnej")
  contains(SRC.logic, "function M.doUnpairClick",
    "zdalny UNPAIR zostaje w logice")
  contains(SRC.logic, "removePairingLocally",
    "teardown po stronie maszyny zostaje (uzywa go zdalny UNPAIR)")
end

local function t_ui_no_local_unpair()
  notContains(SRC.ui, '"unpair-local"', "ui: brak akcji unpair-local")
  notContains(SRC.ui, "unpair%-local", "ui: brak dispatch unpair-local")
  notContains(SRC.ui, "Usuń parowanie lokalnie", "ui: brak etykiety")
  notContains(SRC.ui, "Kasuje klucze wyłącznie u Ciebie",
    "ui: brak tooltipu lokalnego")
  contains(SRC.ui, 'action = "unpair"', "ui: pozycja zdalna zostaje")
end

-- ============ UI ============

local function uiFixture()
  _G.arkszept = { logic = {
    sessionActive = function(session)
      return type(session) == "table" and session.active == true
    end,
  } }
  package.loaded["arkszept.ui"] = nil
  local ui = require("arkszept.ui")
  assert(type(ui.renderContactMenu) == "function", "fixture: pelny modul UI")
  return ui
end

local function uiContact(active)
  return {
    name = "Gamma", genitive = "gamma", dative = "gamie",
    encryptOut = true, bearer = "szept", history = {},
    machine = { state = "sparowany", peerCaps = 2,
      session = { active = active } },
  }
end

local function withLogicFn(ui, replacement, action)
  local old = _G.arkszept.logic
  _G.arkszept.logic = replacement
  local ok, err = pcall(action)
  _G.arkszept.logic = old
  assert(ok, err)
end

-- behavioral: sparowany widzi wylacznie zdalna pozycje z tooltipiem i
-- oznaczeniem danger; sladow lokalnej brak
local function t_menu_paired_remote_only()
  local ui = uiFixture()
  local c = uiContact(true)
  local html = ui.renderContactMenu(c)
  contains(html, 'data-menu-action="unpair"', "pozycja zdalna widoczna")
  notContains(html, 'data-menu-action="unpair-local"',
    "pozycja lokalna nie istnieje")
  notContains(html, "Usuń parowanie lokalnie", "etykieta lokalna nie istnieje")
  contains(html, "Kasuje klucze szyfrowania po obu stronach",
    "tooltip zdalny 1:1 z norma")
  local clsRemote = html:match('class="(.-)" title="[^"]*" data%-menu%-action="unpair"')
  yes(clsRemote and string.find(clsRemote, "danger", 1, true),
    "zdalna pozycja niebezpieczna")
end

-- behavioral: niesparowany bez desync nie widzi zadnej pozycji unpair
local function t_menu_unpaired_hides_remote()
  local ui = uiFixture()
  local c = uiContact(false)
  local html = ui.renderContactMenu(c)
  notContains(html, 'data-menu-action="unpair"',
    "zdalna ukryta bez parowania")
  notContains(html, 'data-menu-action="unpair-local"',
    "lokalna nie istnieje")
  contains(html, 'data-menu-action="settings"', "ustawienia zostaja")
  contains(html, 'data-menu-action="delete-contact"', "usuniecie kontaktu zostaje")
end

-- behavioral: desync bez aktywnej sesji pokazuje wylacznie zdalna
local function t_menu_desync_remote_only()
  local ui = uiFixture()
  local c = uiContact(false)
  c.desync = true
  local html = ui.renderContactMenu(c)
  contains(html, 'data-menu-action="unpair"', "desync pokazuje zdalna")
  notContains(html, 'data-menu-action="unpair-local"',
    "desync nie pokazuje lokalnej (nie istnieje)")
end

-- behavioral: strazniki widocznosci pozycji zdalnej — nil kontakt, braki
-- maszyny/sesji, logika niedostepna (rozwidlenia wyjatkow normy musza byc
-- osiagalne i odwracalne, nie martwe)
local function t_menu_visibility_nil_guards_remote()
  local ui = uiFixture()
  local item = nil
  for _, it in ipairs(ui.MENU_ITEMS) do
    if it.action == "unpair" then item = it end
  end
  yes(item ~= nil, "fixture: pozycja zdalna istnieje")
  yes(item.confirm == true, "pozycja zdalna wymaga potwierdzenia")
  yes(not ui.menuItemVisible(item, nil), "nil kontakt = ukryta")
  yes(not ui.menuItemVisible(item, {}), "brak maszyny = ukryta")
  yes(not ui.menuItemVisible(item, { machine = {} }), "brak sesji = ukryta")
  local c = { machine = { session = {} } }
  withLogicFn(ui, nil, function()
    yes(not ui.menuItemVisible(item, c), "brak logiki = ukryta")
  end)
  withLogicFn(ui, {}, function()
    yes(not ui.menuItemVisible(item, c), "logika bez sessionActive = ukryta")
  end)
  withLogicFn(ui, { sessionActive = function() return false end }, function()
    yes(not ui.menuItemVisible(item, c), "sessionActive false bez desync = ukryta")
  end)
  c.desync = true
  withLogicFn(ui, nil, function()
    eq(ui.menuItemVisible(item, c), true, "desync pokazuje nawet bez logiki")
  end)
end

-- behavioral/negative: wycofana akcja nie deleguje nawet gdy logika ja
-- udostepnia (martwa nazwa z normy nie moze niczego wykonac)
local function t_on_action_withdrawn_no_delegation()
  local ui = uiFixture()
  local c = uiContact(true)
  ui.activeContact = c
  ui.contacts = { c }
  local called = 0
  withLogicFn(ui, {
    sessionActive = _G.arkszept.logic.sessionActive,
    doUnpairLocalClick = function() called = called + 1 return true end,
  }, function()
    eq(ui.onAction(c, "unpair-local"), nil, "wycofana akcja = brak wyniku")
    eq(called, 0, "zero delegacji do logiki")
  end)
end

-- positive: zdalny UNPAIR nadal dziala kontraktowo (teardown po wysylce,
-- dokladny tekst statusu) — jedyna kasacja parowania w porcie
local function t_remote_unpair_still_contract()
  local f = logicFixture()
  local c = {
    name = "Gamma", genitive = "gamma", dative = "gamie",
    history = {}, unseenCount = 0, desync = true,
    machine = {
      state = "sparowany",
      fp8 = { 0, 15, 255 },
      session = { active = true },
      clickUnpair = function()
        return { ok = true, frame = { 0x07 } }
      end,
      removePairingLocally = function()
        return { ok = true }
      end,
    },
  }
  f.logic.contacts = { c }
  local r = f.logic.doUnpairClick(c)
  yes(r, "zdalny unpair zwraca sukces")
  eq(#f.calls, 1, "dokladnie jedna wysylka ramki UNPAIR")
  eq(f.statuses[#f.statuses].text, "Parowanie usunięte", "status 1:1 z norma")
  eq(c.desync, false, "desync skasowany po sukcesie")
end

-- ============ run ============

local tests = {
  t_logic_no_local_unpair,
  t_ui_no_local_unpair,
  t_menu_paired_remote_only,
  t_menu_unpaired_hides_remote,
  t_menu_desync_remote_only,
  t_menu_visibility_nil_guards_remote,
  t_on_action_withdrawn_no_delegation,
  t_remote_unpair_still_contract,
}

return function()
  local errors = {}
  for _, t in ipairs(tests) do
    local ok, err = pcall(t)
    if not ok then errors[#errors + 1] = tostring(err) end
  end
  -- sprzatanie: przywrocenie stanu package i _G dla pozostalych plikow
  package.loaded["arkszept.logic"] = oldLoaded.logic
  package.preload["arkszept.logic"] = oldPreload.logic
  package.loaded["arkszept.transport"] = oldLoaded.transport
  package.loaded["arkszept.ui"] = oldLoaded.ui
  package.preload["arkszept.ui"] = oldPreload.ui
  package.loaded["arkszept.wire"] = oldLoaded.wire
  _G.arkszept = oldArkszept
  if #errors > 0 then
    error(table.concat(errors, "\n"), 0)
  end
  print("unpair_local: " .. #tests .. " grup OK")
end
