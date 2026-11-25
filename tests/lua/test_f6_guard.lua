-- Testy F6 — straznik niezapisanych zmian formularza 1:1 z norma.
-- Kontrakt: plan docs/PLAN-FALE.md (F6.0-F6.2, decyzje E1-E5).
-- Zachowania: dirty (add/edit per norma), model guardu (show/remove/
-- cancel czysci, ponowny show podmienia akcje), Zapisz (submit ->
-- akcja odlozona albo guard znika przy walidacji), Odrzuc (discard +
-- akcja), Wroc (zostaje), triggery (setInlineMode/switchTo/Escape),
-- modalBlock widzi guard. Runner: tests/lua/run.lua.

local stub = assert(loadfile("tests/lua/mudlet_stub.lua"))()
stub.install()
_G.arkszept = { crypto = {} }

local function loadCrypto(name)
  return assert(loadfile("src/arkszept/crypto_lua/"..name))()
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

os.execute('rm -rf "' .. stub.state().config.home .. '"')

local MODULES = { "version", "base32", "utf8", "caps", "emoji",
  "gmcp_objects", "ios", "storage", "timers", "wire", "vos", "webm",
  "transport", "wav", "vos_io", "vos_controller", "vos_receiver", "logic", "ui",
  "host", "updater", "wiring" }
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
local logic = loaded.logic
local wiring = loaded.wiring

local function cleanForm()
  ui.cancelInline()
  ui.removeInlineGuard()
  ui.setInlineValues(nil, nil)
end

local function withLogic(replacement, callback)
  local previous = arkszept.logic
  arkszept.logic = replacement
  local ok, result = pcall(callback)
  arkszept.logic = previous
  assert(ok, "kontrolowana podmiana logiki nie moze wyrzucac wyjatku: "
    .. tostring(result))
  assert(arkszept.logic == previous, "fixture: modul logiki przywrocony")
  return result
end

-- --- G1: dirty per norma (add: dowolne pole niepuste; edit: != zapisane) ---
local function t_dirty()
  cleanForm()
  ui.setInlineMode("edit")
  ui.activeContact = nil
  assert(ui.inlineDirty() == false,
    "edit bez aktywnego kontaktu jest zawsze czysty")
  cleanForm()
  ui.setInlineMode("add")
  ui.setInlineValues("add", { name = "  ", genitive = "", dative = "" })
  assert(ui.inlineDirty() == false, "add: puste pola = czysto (po trim)")
  ui.setInlineValues("add", { name = "", genitive = "kazika", dative = "" })
  assert(ui.inlineDirty() == true, "add: wpisane pole = brudno")
  cleanForm()
  ui.setInlineMode("edit")
  ui.activeContact = { name = "Kazik", genitive = "kazika", dative = "kazikowi" }
  ui.setInlineValues("edit", { genitive = "kazika", dative = "kazikowi" })
  assert(ui.inlineDirty() == false, "edit: wartosci zgodne z zapisanymi = czysto")
  ui.setInlineValues("edit", { genitive = " Kazika ", dative = "kazikowi" })
  assert(ui.inlineDirty() == true, "edit: zmiana = brudno (po trim+lower)")
  ui.setInlineValues("edit", { genitive = "KAZIKA", dative = "kazikowi" })
  assert(ui.inlineDirty() == false,
    "edit: roznic a tylko wielkosc = czysto po normalizacji (E5/R2)")
  ui.activeContact = nil
end

local function readUpvalue(fn, wanted)
  local i = 1
  while true do
    local name, value = debug.getupvalue(fn, i)
    if name == nil then break end
    if name == wanted then return value end
    i = i + 1
  end
  error("brak stanu produktu: " .. wanted)
end

local function t_missing_form_values()
  cleanForm()
  ui.activeContact = {}
  ui.setInlineMode("edit")
  assert(ui.inlineDirty() == false,
    "edycja bez zgloszonych i zapisanych pol jest czysta")
  ui.setInlineValues("edit", { genitive = "robocza", dative = "roboczemu" })
  assert(ui.inlineDirty() == true,
    "fixture: produkt zglosil niezapisane formy edycji")
  ui.discardInlineChanges()
  assert(ui.inlineDirty() == false,
    "odrzucenie zmian przy pustym kontakcie przywraca czysty formularz")
  local values = readUpvalue(ui.discardInlineChanges, "inlineValues")
  assert(values.name == "" and values.genitive == "" and values.dative == "",
    "odrzucenie zmian normalizuje wszystkie brakujace pola do pustych")
  ui.activeContact = nil
  cleanForm()
end

local function t_empty_onboarding_fallbacks()
  local withoutModule = withLogic(nil, function()
    return ui.renderEmptyOnboarding({})
  end)
  local withoutFunction = withLogic({}, function()
    return ui.renderEmptyOnboarding({})
  end)
  for _, html in ipairs({ withoutModule, withoutFunction }) do
    assert(type(html) == "string", "stan pusty zwraca HTML bez logiki")
    assert(string.find(html, 'data-action="pair"', 1, true),
      "stan pusty zachowuje CTA parowania")
    assert(string.find(html, 'title="' .. ui.TOOLTIP_PAIR .. '"', 1, true),
      "bez podpowiedzi logiki stan pusty uzywa podpowiedzi domyslnej")
  end
end

-- --- G2: model guardu — show/remove/cancel, podmiana akcji ---
local function t_guard_model()
  cleanForm()
  assert(ui.guardActive() == false, "brak guardu na czysto")
  ui.showInlineGuard()
  assert(ui.guardActive() == true and ui.guardAction() == nil,
    "guard bez akcji jest widoczny i nie zwraca akcji")
  ui.removeInlineGuard()
  local ran1, ran2 = false, false
  ui.showInlineGuard(function() ran1 = true end)
  assert(ui.guardActive() == true, "show ustawia guard")
  ui.showInlineGuard(function() ran2 = true end)
  assert(ui.guardActive() == true, "ponowny show: nadal jeden guard")
  local a = ui.guardAction()
  assert(type(a) == "function", "guardAction zwraca akcje")
  a()
  assert(ran2 == true and ran1 == false, "akcja podmieniona, nie dopisana")
  ui.removeInlineGuard()
  assert(ui.guardActive() == false, "remove czysci guard")
  ui.showInlineGuard(function() ran1 = true end)
  ui.cancelInline()
  assert(ui.guardActive() == false, "cancelInline czysci guard (dg 5333-5335)")
end

-- --- G3/G4/G5: Zapisz / Odrzuc / Wroc przez guardDirtyForm + akcje ---
local function t_guard_buttons()
  -- brudna forma, walidacja przechodzi -> submit zamyka forme -> akcja
  cleanForm()
  ui.setInlineMode("add")
  ui.setInlineValues("add", { name = "Piotr", genitive = "piotra",
    dative = "piotrowi" })
  local done = false
  local blocked = ui.guardDirtyForm(function() done = true end)
  assert(blocked == true, "guardDirtyForm blokuje i pokazuje guard")
  assert(done == false, "akcja odlozona, nie wykonana")
  assert(ui.guardActive() == true, "guard widoczny")
  -- Zapisz: submit przechodzi (pola poprawne) -> forma zamknieta -> akcja
  local ok, err = ui.submitAddForm("Piotr", "piotra", "piotrowi")
  assert(ok == true, "submit z guardu przechodzi: " .. tostring(err))
  -- submitAddForm robi cancelInline -> guard czysty; akcja do wykonania
  -- przez warstwe hosta (Zapisz): po sukcesie wywoluje zachowana akcje
  if ui.guardActive() == false then
    local a = ui.guardAction()
    if a then a() end
  end
  assert(done == true, "Zapisz: akcja odlozona wykonana po sukcesie")
  assert(ui.inlineDirty() == false, "Zapisz: forma zamknieta, brak dirty")
  -- Odrzuc: brudna forma -> odrzucenie porzuca zmiany i wykonuje akcje
  cleanForm()
  ui.setInlineMode("edit")
  ui.activeContact = { name = "Kazik", genitive = "kazika", dative = "kazikowi" }
  ui.setInlineValues("edit", { genitive = "inna", dative = "kazikowi" })
  local dropped = false
  ui.guardDirtyForm(function() dropped = true end)
  local a = ui.guardAction()
  ui.discardInlineChanges()
  ui.cancelInline()
  if a then a() end
  assert(dropped == true, "Odrzuc: akcja wykonana")
  assert(ui.inlineDirty() == false, "Odrzuc: zmiany porzucone")
  ui.activeContact = nil
  -- Wroc: brudna forma zostaje, guard znika
  cleanForm()
  ui.setInlineMode("add")
  ui.setInlineValues("add", { name = "X", genitive = "", dative = "" })
  ui.guardDirtyForm(function() end)
  ui.removeInlineGuard()
  assert(ui.guardActive() == false, "Wroc: guard znikniety")
  assert(ui.inlineDirty() == true, "Wroc: forma i zmiany zostaja")
end

-- --- G6: triggery — setInlineMode / switchTo / Escape ---
local function t_triggers()
  -- setInlineMode z brudnym formem -> guard zamiast przełączenia
  cleanForm()
  ui.setInlineMode("edit")
  ui.activeContact = { name = "Kazik", genitive = "kazika", dative = "kazikowi" }
  ui.setInlineValues("edit", { genitive = "zmienione", dative = "kazikowi" })
  ui.setInlineMode("add")
  assert(ui.guardActive() == true, "setInlineMode: brudno -> guard")
  ui.removeInlineGuard()
  ui.setInlineValues("edit", { genitive = "kazika", dative = "kazikowi" })
  ui.setInlineMode("add")
  assert(ui.inlineDirty() == false, "setInlineMode: czysto -> przełączenie")
  assert(ui.guardActive() == false, "setInlineMode: czysto -> bez guardu")
  -- switchTo z brudnym formem -> guard
  ui.setInlineValues("add", { name = "Nowy", genitive = "", dative = "" })
  local switched = false
  ui.contacts[#ui.contacts + 1] = { name = "Ala", genitive = "ali",
    dative = "ali", history = {}, machine = nil }
  local realSwitch = ui.switchTo
  ui.switchTo("Ala", false)
  assert(ui.guardActive() == true, "switchTo: brudno -> guard")
  assert(ui.activeContact and ui.activeContact.name ~= "Ala"
    or ui.activeContact == nil, "switchTo: guard blokuje przełączenie")
  ui.removeInlineGuard()
  ui.setInlineValues("add", { name = "", genitive = "", dative = "" })
  ui.switchTo("Ala", false)
  assert(ui.activeContact and ui.activeContact.name == "Ala",
    "switchTo: czysto -> przełączenie")
  -- Escape: brudno -> guard; czysto -> cancelInline
  ui.setInlineMode("edit")
  ui.activeContact = { name = "Kazik", genitive = "kazika", dative = "kazikowi" }
  ui.setInlineValues("edit", { genitive = "x", dative = "kazikowi" })
  local handled = ui.onRootKeydown({ key = "Escape" })
  assert(handled == true, "Escape: brudny formularz obsłużony")
  assert(ui.guardActive() == true, "Escape: brudno -> guard")
  ui.removeInlineGuard()
  ui.setInlineValues("edit", { genitive = "kazika", dative = "kazikowi" })
  handled = ui.onRootKeydown({ key = "Escape" })
  assert(handled == true, "Escape: czysty formularz obsłużony")
  assert(ui.guardActive() == false, "Escape: czysto -> bez guardu")
  ui.activeContact = nil
end

-- --- G7: modalBlock widzi guard (hak z Fali 4, dg 2295 / www 4050) ---
local function t_modal_block()
  cleanForm()
  assert(ui.modalBlock() == false, "modalBlock bez guardu")
  ui.setInlineMode("add")
  ui.setInlineValues("add", { name = "X", genitive = "", dative = "" })
  ui.guardDirtyForm(function() end)
  assert(ui.modalBlock() == true, "modalBlock z guardem = true")
  ui.removeInlineGuard()
  ui.cancelInline()
  assert(ui.modalBlock() == false, "modalBlock po zamknieciu = false")
end

local function assertContains(text, fragment, message)
  assert(string.find(tostring(text), fragment, 1, true) ~= nil,
    (message or "brak fragmentu") .. ": " .. fragment .. "; tekst=" .. tostring(text))
end

local function t_contact_forms()
  cleanForm()
  local ok, err = ui.submitAddForm(" ", " ", " ")
  assert(ok == false, "puste formy nie dodaja kontaktu")
  assertContains(err, "Uzupełnij: Imię, Dopełniacz, Celownik",
    "walidacja wypisuje wszystkie brakujace pola")

  ok, err = ui.submitAddForm("Zły1", "dopełniacz", "cel ownik")
  assert(ok == false, "nieASCII i znaki przestankowe sa odrzucane")
  for _, label in ipairs({ "Imię", "Dopełniacz", "Celownik" }) do
    assertContains(err, label .. ": tylko litery", "walidacja pola " .. label)
  end
  ok, err = ui.submitAddForm("", "abc def", "")
  assert(ok == false)
  assertContains(err, "Uzupełnij: Imię, Celownik", "walidacja mieszana: braki")
  assertContains(err, "Dopełniacz: tylko litery", "walidacja mieszana: znaki")

  local existing = wiring.addContact("Formprobe", "formprobe", "formprobe")
  local other = wiring.addContact("Formother", "formother", "formother")
  local contactCount = #ui.contacts
  ui.switchTo(other.name)
  ui.setInlineMode("add")
  ok, err = ui.submitAddForm(" formprobe ", "FORMPROBE", "FORMPROBE")
  assert(ok == true, "istniejacy kontakt przelacza zamiast duplikowac: " .. tostring(err))
  assert(ui.activeContact == existing, "logic znajduje istniejacy kontakt")
  assert(ui.viewState().inlineMode == nil, "przelaczenie zamyka formularz")
  assertContains(ui.status.text, "Kontakt już jest na liście", "status duplikatu")
  assert(#ui.contacts == contactCount, "duplikat nie powieksza listy")

  ui.switchTo(other.name)
  ui.setInlineMode("add")
  local originalFind = logic.findContactCi
  logic.findContactCi = nil
  ok, err = ui.submitAddForm("FORMPROBE", "formprobe", "formprobe")
  logic.findContactCi = originalFind
  assert(ok == true, "fallback listy znajduje kontakt: " .. tostring(err))
  assert(ui.activeContact == existing, "fallback przelacza na ten sam kontakt")
  assert(#ui.contacts == contactCount, "fallback nie tworzy duplikatu")

  cleanForm()
  local loadedWiring = package.loaded["arkszept.wiring"]
  package.loaded["arkszept.wiring"] = {}
  ok, err = ui.submitAddForm("Formabsent", "formabsent", "formabsent")
  package.loaded["arkszept.wiring"] = loadedWiring
  assert(ok == false and err == "Wewnętrzny błąd: moduł kontaktów niedostępny",
    "pusty modul kontaktow ma jawny blad")
  assert(logic.findContactCi("Formabsent") == nil, "bledny modul nie zapisuje kontaktu")

  local preloadedWiring = package.preload["arkszept.wiring"]
  package.loaded["arkszept.wiring"] = nil
  package.preload["arkszept.wiring"] = function() error("synthetic unavailable wiring") end
  ok, err = ui.submitAddForm("Formerror", "formerror", "formerror")
  package.preload["arkszept.wiring"] = preloadedWiring
  package.loaded["arkszept.wiring"] = loadedWiring
  assert(ok == false and err == "Wewnętrzny błąd: moduł kontaktów niedostępny",
    "blad ladowania modulu kontaktow ma jawny blad")
  assert(logic.findContactCi("Formerror") == nil, "blad ladowania nie zapisuje kontaktu")

  ok, err = ui.submitEditForm(nil, "formprobe", "formprobe")
  assert(ok == false and err == "Brak aktywnego kontaktu", "edycja wymaga kontaktu")
  ok, err = ui.submitEditForm(existing, "", "formprobe")
  assert(ok == false, "edycja odrzuca brak dopelniacza")
  assertContains(err, "Uzupełnij: Dopełniacz", "edycja wskazuje brakujace pole")
  ui.setInlineMode("edit")
  ok, err = ui.submitEditForm(existing, " Formgen ", " FORMDAT ")
  assert(ok == true, "edycja zapisuje poprawne formy: " .. tostring(err))
  assert(existing.genitive == "formgen" and existing.dative == "formdat",
    "edycja normalizuje zapisane formy")
  assert(ui.viewState().inlineMode == nil, "edycja zamyka formularz")
  assertContains(ui.status.text, "Zapisano formy kontaktu dla Formprobe",
    "edycja ma status zapisu")
  cleanForm()
end

local function t_escape_visible_guard()
  cleanForm()
  ui.setInlineMode("add")
  ui.setInlineValues("add", { name = "Niezapisany", genitive = "", dative = "" })
  local stops = 0
  local event = { key = "Escape", ["repeat"] = false,
    stopPropagation = function() stops = stops + 1 end }
  assert(ui.onRootKeydown(event) == true and ui.guardActive(),
    "pierwszy Escape pokazuje guard")
  assert(ui.onRootKeydown(event) == true and not ui.guardActive(),
    "Escape przy widocznym guardzie dziala jak Wroc")
  assert(ui.viewState().inlineMode == "add" and ui.inlineDirty(),
    "Wroc zachowuje formularz i niezapisane dane")
  assert(ui.onRootKeydown(event) == true and ui.guardActive(),
    "kolejny Escape ponownie pokazuje guard")
  assert(stops == 3, "kazdy obsluzony Escape zatrzymuje propagacje")
  cleanForm()
end

return function()
  t_dirty()
  t_missing_form_values()
  t_empty_onboarding_fallbacks()
  t_guard_model()
  t_guard_buttons()
  t_triggers()
  t_modal_block()
  t_contact_forms()
  t_escape_visible_guard()
end
