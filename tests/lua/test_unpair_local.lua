-- Testy MP-03/6 — lokalne usunięcie parowania i widoczność pozycji UNPAIR
-- (MP-TRANSPORT-024: „Lokalne usunięcie parowania niczego nie wysyła i jest
-- wyraźnie rozróżnione"; MP-TRANSPORT-022: zdalny UNPAIR zachowuje
-- kolejność seal → persist → wysyłka → teardown — strona negatywna lokalna
-- musi być od niego wyraźnie oddzielona). Norma: arkszept_logic.js
-- unpairLocal (osobna operacja: bez gateForms, bez ramki, bez komendy;
-- sukces = dokładny tekst historii i statusu „Parowanie usunięte lokalnie —
-- nie wysłano żadnej komendy"; c.desync = false; porażka = status błędu,
-- klucze nietknięte) oraz arkszept_panel.js renderMenu (obie pozycje
-- „Usuń parowanie" / „Usuń parowanie lokalnie" widoczne tylko gdy
-- paired || c.desync; tooltip lokalnej: „Kasuje klucze wyłącznie u Ciebie —
-- bez wysyłania komendy"). Klasy testowe: positive, negative.
-- Runner: tests/lua/run.lua.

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
if not package.loaded["arkszept.wire"] then
  package.loaded["arkszept.wire"] = assert(loadfile("src/arkszept/wire.lua"))()
end

-- ============ logika ============

local function logicFixture()
  local f = { statuses = {}, calls = {} }
  f.transport = {}
  function f.transport.sendFrameLines(...)
    f.calls[#f.calls + 1] = { kind = "frame", args = { ... } }
    return f.sendResult or
      { ok = true, status = "wyslano", sentLines = 1, totalLines = 1 }
  end
  function f.transport.sendConscious(...)
    f.calls[#f.calls + 1] = { kind = "conscious", args = { ... } }
    return true
  end
  function f.transport.send(...)
    f.calls[#f.calls + 1] = { kind = "send", args = { ... } }
    return true
  end
  package.loaded["arkszept.transport"] = f.transport
  package.loaded["arkszept.logic"] = nil
  local logic = require("arkszept.logic")
  assert(type(logic.doUnpairClick) == "function", "fixture: pelny modul logiki")
  logic.contacts = {}
  logic.setStatus = function(text, kind)
    f.statuses[#f.statuses + 1] = { text = text, kind = kind }
  end
  f.logic = logic
  return f
end

local function pairedContact()
  return {
    name = "Beta", genitive = "bety", dative = "becie",
    history = {}, unseenCount = 0, encryptOut = true, bearer = "szept",
    desync = true,
    machine = {
      state = "sparowany",
      session = { active = true },
    },
  }
end

-- positive: lokalne UNPAIR — zero transportu, zero bramek, zero entropii,
-- dokładny tekst historii i statusu, desync skasowany
local function t_local_unpair_positive()
  local f = logicFixture()
  local c = pairedContact()
  local removals = 0
  function c.machine:removePairingLocally()
    removals = removals + 1
    return { ok = true }
  end
  local gates, stirs = 0, 0
  f.logic.gateForms = function() gates = gates + 1 return true end
  f.logic.stirEntropy = function() stirs = stirs + 1 end
  local r = f.logic.doUnpairLocalClick(c)
  yes(r, "lokalne unpair zwraca sukces")
  eq(removals, 1, "teardown wywolany dokladnie raz")
  eq(#f.calls, 0, "zero jakichkolwiek wysylek (ramka ani komenda)")
  eq(gates, 0, "zero bramek form — operacja nie przygotowuje komendy")
  eq(stirs, 0, "zero mieszania entropii — bez ramki nie ma pracy crypta")
  eq(#c.history, 1, "dokladnie jeden wpis historii")
  eq(c.history[1].text, "Parowanie usunięte lokalnie — nie wysłano żadnej komendy",
    "tekst historii 1:1 z norma")
  eq(c.history[1].kind, "info", "wpis informacyjny")
  eq(c.history[1].dir, "info", "kierunek informacyjny")
  eq(f.statuses[#f.statuses].text,
    "Parowanie usunięte lokalnie — nie wysłano żadnej komendy",
    "status 1:1 z norma")
  eq(f.statuses[#f.statuses].kind, "info", "status informacyjny")
  eq(c.desync, false, "desync skasowany po sukcesie")
end

-- negative: brak kontaktu / maszyny; odmowa teardown zachowuje klucze
-- i pozwala ponowic
local function t_local_unpair_negative()
  local f = logicFixture()
  eq(f.logic.doUnpairLocalClick(nil), nil, "nil kontakt")
  eq(f.logic.doUnpairLocalClick({}), nil, "kontakt bez maszyny")
  eq(#f.statuses, 0, "odmowy wejscia bez komunikatu statusu")

  local c = pairedContact()
  function c.machine:removePairingLocally()
    return { ok = false, reason = "sesja zamknieta" }
  end
  eq(f.logic.doUnpairLocalClick(c), nil, "odmowa teardown = brak sukcesu")
  eq(c.machine.state, "sparowany", "klucze nietknięte po odmowie")
  eq(c.desync, true, "desync nietknięty po odmowie")
  eq(#c.history, 0, "porażka nie dopisuje sukcesu do historii")
  eq(#f.calls, 0, "porażka też nic nie wysyła")
  eq(f.statuses[#f.statuses].kind, "error", "status rodzaju error")
  contains(f.statuses[#f.statuses].text, "Nie usunięto parowania: ",
    "status porażki 1:1 z norma")
  contains(f.statuses[#f.statuses].text, "sesja została zamknięta",
    "powód przetłumaczony jak w zdalnym unpair")

  function c.machine:removePairingLocally() return { ok = true } end
  yes(f.logic.doUnpairLocalClick(c), "ponowienie po naprawie przechodzi")
  eq(#c.history, 1, "sukces dopisany dopiero po faktycznym teardown")
  eq(c.desync, false, "desync skasowany przy ponowieniu")
end

-- negative: zwracanie nil zamiast wyniku przez maszynę traktuj jak odmowę
local function t_local_unpair_nil_result()
  local f = logicFixture()
  local c = pairedContact()
  function c.machine:removePairingLocally() return nil end
  eq(f.logic.doUnpairLocalClick(c), nil, "nil z maszyny = brak sukcesu")
  eq(c.desync, true, "desync nietknięty")
  eq(#c.history, 0, "historia bez wpisu sukcesu")
  eq(f.statuses[#f.statuses].kind, "error", "status error przy nil")
  contains(f.statuses[#f.statuses].text, "Nie usunięto parowania: ",
    "tekst porażki bez panic")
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

-- positive: sparowany widzi obie pozycje z właściwymi tooltipami;
-- lokalna ma tooltip ją wyraźnie odróżniający od zdalnej
local function t_menu_paired_shows_both()
  local ui = uiFixture()
  local c = uiContact(true)
  local html = ui.renderContactMenu(c)
  contains(html, 'data-menu-action="unpair"', "pozycja zdalna widoczna")
  contains(html, 'data-menu-action="unpair-local"', "pozycja lokalna widoczna")
  contains(html, "Usuń parowanie lokalnie", "etykieta 1:1 z norma")
  contains(html, "Kasuje klucze wyłącznie u Ciebie — bez wysyłania komendy",
    "tooltip lokalny 1:1 z norma")
  contains(html, "Kasuje klucze szyfrowania po obu stronach",
    "tooltip zdalny bez zmian")
  -- obie pozycje oznaczone jako niebezpieczne (danger)
  local clsRemote = html:match('class="(.-)" title="[^"]*" data%-menu%-action="unpair"')
  local clsLocal = html:match('class="(.-)" title="[^"]*" data%-menu%-action="unpair%-local"')
  yes(clsRemote and string.find(clsRemote, "danger", 1, true),
    "zdalna pozycja niebezpieczna")
  yes(clsLocal and string.find(clsLocal, "danger", 1, true),
    "lokalna pozycja niebezpieczna")
end

-- negative: niesparowany bez desync nie widzi żadnej z dwóch pozycji
local function t_menu_unpaired_hides_both()
  local ui = uiFixture()
  local c = uiContact(false)
  local html = ui.renderContactMenu(c)
  notContains(html, 'data-menu-action="unpair"',
    "zdalna ukryta bez parowania")
  notContains(html, 'data-menu-action="unpair-local"',
    "lokalna ukryta bez parowania")
  -- reszta menu nietknięta
  contains(html, 'data-menu-action="settings"', "ustawienia zostaja")
  contains(html, 'data-menu-action="delete-contact"', "usuniecie kontaktu zostaje")
end

-- positive: desync bez aktywnej sesji pokazuje obie pozycje (norma:
-- paired || c.desync)
local function t_menu_desync_shows_both()
  local ui = uiFixture()
  local c = uiContact(false)
  c.desync = true
  local html = ui.renderContactMenu(c)
  contains(html, 'data-menu-action="unpair"', "desync pokazuje zdalna")
  contains(html, 'data-menu-action="unpair-local"', "desync pokazuje lokalna")
end

-- negative: strazniki widocznosci menuItemVisible — nil kontakt, braki
-- maszyny/sesji, logika niedostepna (rozwidlenia wyjatkow normy musza byc
-- osiagalne i odwracalne, nie martwe)
local function t_menu_visibility_nil_guards()
  local ui = uiFixture()
  local item = nil
  for _, it in ipairs(ui.MENU_ITEMS) do
    if it.action == "unpair-local" then item = it end
  end
  yes(item ~= nil, "fixture: pozycja lokalna istnieje")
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

-- positive/negative: onAction deleguje do logiki i zamyka SAS tylko przy sukcesie
local function t_on_action_delegates()
  local ui = uiFixture()
  local c = uiContact(true)
  ui.activeContact = c
  ui.contacts = { c }
  local called = nil
  withLogicFn(ui, {
    sessionActive = _G.arkszept.logic.sessionActive,
    doUnpairLocalClick = function(cc) called = cc return true end,
  }, function()
    ui.openSasView(c)
    eq(ui.onAction(c, "unpair-local"), true, "akcja wykonana")
    eq(called, c, "delegacja z kontaktem")
    eq(ui.viewState().sasViewOpen, false, "sukces zamyka SAS")
  end)
  withLogicFn(ui, nil, function()
    eq(ui.onAction(c, "unpair-local"), nil, "brak logiki = brak akcji")
  end)
  withLogicFn(ui, {
    sessionActive = _G.arkszept.logic.sessionActive,
    doUnpairLocalClick = function() return nil end,
  }, function()
    ui.openSasView(c)
    eq(ui.onAction(c, "unpair-local"), nil, "porażka logiki = nil")
    eq(ui.viewState().sasViewOpen, true, "porażka zostawia SAS otwarty")
    ui.closeSasView()
  end)
end

-- ============ run ============

local tests = {
  t_local_unpair_positive,
  t_local_unpair_negative,
  t_local_unpair_nil_result,
  t_menu_paired_shows_both,
  t_menu_unpaired_hides_both,
  t_menu_desync_shows_both,
  t_menu_visibility_nil_guards,
  t_on_action_delegates,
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
