-- Brzegi wykonania UI: rzadkie wejscia publiczne oraz kontrolowane
-- podmiany zaleznosci. Kazdy strażnik ma osobna asercje zachowania.
return function()
package.path = "./src/?.lua;./src/?/init.lua;" .. package.path

local oldArkszept = _G.arkszept
local oldLoadedUi = package.loaded["arkszept.ui"]
local initialLogic = {
  sessionActive = function(session)
    return type(session) == "table" and session.active == true
  end,
}
_G.arkszept = { logic = initialLogic }
package.loaded["arkszept.ui"] = nil
local previousHook, previousMask, previousCount = debug.gethook()
local capturedHideIfEmpty = nil
debug.sethook(function()
  local info = debug.getinfo(2, "fS")
  local suffix = "arkszept/ui.lua"
  if info and string.sub(info.short_src, -#suffix) == suffix then
    -- chwyt po kontrakcie wywolania, nie po numerze linii: podczas
    -- ladowania modulu tylko hideIfEmpty dostaje pojedynczy {empty=true}
    local _, arg1 = debug.getlocal(2, 1)
    if type(arg1) == "table" and rawget(arg1, "empty") == true
        and rawget(arg1, "visible") == nil then
      capturedHideIfEmpty = info.func
    end
  end
end, "c")
local ui = require("arkszept.ui")
debug.sethook(previousHook, previousMask, previousCount)
assert(type(ui.renderHistory) == "function", "fixture: pelny modul UI")
assert(type(capturedHideIfEmpty) == "function", "fixture: lokalny hideIfEmpty")

local tests = {}
local function test(name, fn) tests[#tests + 1] = { name = name, fn = fn } end
local function eq(actual, expected, message)
  assert(actual == expected, (message or "rownosc") .. ": "
    .. tostring(actual) .. " ~= " .. tostring(expected))
end
local function contains(text, needle, message)
  assert(string.find(text, needle, 1, true) ~= nil,
    (message or "fragment") .. ": " .. tostring(text))
end
local function notContains(text, needle, message)
  assert(string.find(text, needle, 1, true) == nil,
    (message or "brak fragmentu") .. ": " .. tostring(text))
end
local function getUpvalue(fn, wanted)
  for index = 1, 100 do
    local name, value = debug.getupvalue(fn, index)
    if not name then break end
    if name == wanted then return value, index end
  end
  error("brak upvalue " .. wanted)
end
local function withUpvalue(fn, wanted, replacement, action)
  local old, index = getUpvalue(fn, wanted)
  debug.setupvalue(fn, index, replacement)
  local ok, err = pcall(action)
  debug.setupvalue(fn, index, old)
  assert(ok, err)
end
local function withLogic(replacement, action)
  local old = _G.arkszept.logic
  _G.arkszept.logic = replacement
  local ok, err = pcall(action)
  _G.arkszept.logic = old
  assert(ok, err)
end
local function withGlobal(name, replacement, action)
  local old = _G[name]
  _G[name] = replacement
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
local function contact(name)
  return {
    name = name or "Branchcontact", genitive = "branchcontact", dative = "branchcontact",
    encryptOut = true, bearer = "szept", history = {},
    machine = { state = "sparowany", peerCaps = 2, session = { active = true } },
  }
end
local function resetSurface(c)
  ui.cancelInline()
  ui.closeMenu()
  ui.closeSettingsView()
  ui.closeTtlView()
  ui.closeHelp()
  if ui.viewState().sasViewOpen then ui.closeSasView() end
  if ui.viewState().pickerOpen then ui.onComposerEvent("do-toggle") end
  if ui.viewState().emojiOpen then ui.onComposerEvent("emoji-toggle") end
  if ui.viewState().bearerMenuOpen then ui.toggleBearerMenu() end
  if ui.viewState().imgPathOpen then ui.onComposerEvent("img-pick") end
  ui.resetMcState()
  ui.setIosController(nil)
  ui.setVosController(nil)
  ui.setVosReceiver(nil)
  ui.activeContact = c
  ui.contacts = c and { c } or {}
  ui.onContactsPersist = nil
  ui.status.text, ui.status.title = "", ""
end

test("zdalne usuwanie rozroznia kazdy strażnik sesji", function()
  local canDeleteRemote = getUpvalue(ui.renderHistory, "canDeleteRemote")
  local c, entry = contact(), { epoch = 7 }
  eq(canDeleteRemote(nil, entry), false, "brak kontaktu")
  eq(canDeleteRemote(c, nil), false, "brak wpisu")
  local withoutMachine = contact()
  withoutMachine.machine = nil
  eq(canDeleteRemote(withoutMachine, entry), false, "brak maszyny")
  eq(canDeleteRemote(c, {}), false, "brak epoki")
  withLogic({ epochOf = function() return 8 end }, function()
    eq(canDeleteRemote(c, entry), false, "obca epoka")
  end)
  withLogic({ epochOf = function() return 7 end, sessionActive = function() return false end }, function()
    c.machine.session.active = false
    eq(canDeleteRemote(c, entry), false, "nieaktywna sesja")
    c.machine.session.active = true
    eq(canDeleteRemote(c, entry), true, "aktywna sesja i zgodna epoka")
    c.encryptOut = false
    eq(canDeleteRemote(c, entry), false, "DELETE nie moze byc jawny")
  end)
  c.machine.session = nil
  withLogic(nil, function()
    eq(canDeleteRemote(c, entry), false, "brak sesji")
  end)
end)

test("historia obsluguje puste reakcje i braki opcjonalnych pol", function()
  local renderReactionsRow = getUpvalue(ui.renderHistory, "renderReactionsRow")
  eq(renderReactionsRow(contact(), { recipients = {} }), "", "zero nog")
  eq(renderReactionsRow(contact(), { recipients = { { reactions = {} } } }), "",
    "zero reakcji w nodze")
  local sparse = { { emoji = 0, from = "A" }, { emoji = 1, from = "B" } }
  sparse[1] = nil
  eq(renderReactionsRow(contact(), { reactions = sparse }), '<div class="arkszept-reactions"></div>',
    "rzadka lista reakcji")
  local c = contact()
  c.machine = nil
  local entry = { dir = "out", counter = 1, epoch = 1, expiresAt = 9000 }
  c.history = { entry, { dir = "in", recipients = {} } }
  withLogic({ nowMs = function() return 1000 end }, function()
    ui.onHistoryEvent(c, "msg-del", 1)
    local html = ui.renderHistory(c)
    contains(html, "zniknie za 0:08", "odliczanie bez TTL")
    notContains(html, "Usuń u obu stron", "brak maszyny blokuje DELETE")
    contains(html, "Rozwiń statusy per odbiorca", "pusty multicast ma status")
  end)
  ui.onHistoryEvent(c, "del-cancel", 1)
  local rendered, renderErr = pcall(ui.renderHistory, nil)
  eq(rendered, false, "nil kontaktu jest odrzucany przed pętla historii")
  assert(type(renderErr) == "string", "blad braku kontaktu jest wartoscia")
end)

test("SAS i akcje sa bezpieczne bez kontaktu maszyny i logiki", function()
  ui.confirmSas(nil)
  ui.confirmSas({})
  local verified = 0
  local c = contact()
  c.machine.markVerified = function() verified = verified + 1 end
  ui.confirmSas(c)
  eq(verified, 1, "markVerified wywolane")
  c.machine.markVerified = nil
  ui.confirmSas(c)
  eq(ui.status.text, "Kontakt oznaczony jako zweryfikowany", "status bez adaptera")
  withLogic(nil, function()
    for _, action in ipairs({ "pair", "accept", "reject", "cancel-offer", "reset-notify" }) do
      eq(ui.onAction(c, action), nil, "brak logiki: " .. action)
    end
  end)
  local calls = {}
  withLogic({
    sessionActive = initialLogic.sessionActive,
    doPairClick = function() calls.pair = true return true end,
    doAcceptClick = function() calls.accept = true return true end,
    doRejectClick = function() calls.reject = true return true end,
    doCancelPairOfferClick = function() calls.cancel = true return true end,
    doUnpairClick = function() calls.unpair = true return true end,
    doResetNotifyClick = function() calls.reset = true return true end,
  }, function()
    resetSurface(c)
    ui.openSasView(c)
    eq(ui.onAction(c, "unpair"), true, "unpair wykonany")
    eq(ui.viewState().sasViewOpen, false, "unpair zamyka SAS")
    ui.openSasView(c)
    eq(ui.onAction(c, "reset-notify"), true, "reset wykonany")
    eq(ui.viewState().sasViewOpen, false, "reset zamyka SAS")
    ui.onAction(c, "pair"); ui.onAction(c, "accept")
    ui.onAction(c, "reject"); ui.onAction(c, "cancel-offer")
  end)
  eq(calls.pair and calls.accept and calls.reject and calls.cancel, true,
    "wszystkie delegacje wykonane")
  eq(ui.onAction(c, "unknown"), nil, "nieznana akcja")
end)

test("adaptery scrolla i budzet prob maja deterministyczne fallbacki", function()
  eq(capturedHideIfEmpty(nil), nil, "hideIfEmpty bez hosta")
  local hiddenHost = { empty = true, visible = true }
  capturedHideIfEmpty(hiddenHost)
  eq(hiddenHost.visible, false, "pusty host jest chowany")
  local nonemptyHost = { empty = false, visible = true }
  capturedHideIfEmpty(nonemptyHost)
  eq(nonemptyHost.visible, true, "niepusty host pozostaje widoczny")
  resetSurface(contact())
  ui.setHistoryAdapter({})
  ui.setHistoryAdapter(nil)
  ui.setHistoryAdapter("invalid")
  local c = ui.activeContact
  c.unseenCount = 4
  ui.markRead(c)
  eq(c.unseenCount, 0, "niepelny adapter nie blokuje markRead")

  -- MP-05/1: funkcje scrolla sa lokalne w module (nie global); fixture
  -- dochodzi do nich przez upvalue funkcji eksportowanych (1:1 z poprzednim
  -- zachowaniem, bez globalnego _G).
  local applyScrollForActive = getUpvalue(ui.closeSasView, "applyScrollForActive")
  local scheduleForPane = getUpvalue(ui.togglePopup, "scheduleInitialScroll")
  local pane = getUpvalue(getUpvalue(scheduleForPane, "scrollHeight"), "historyPane")
  local oldHeight, oldHtml, oldTop = pane.scrollHeight, pane.html, pane.scrollTop
  pane.scrollHeight, pane.html = nil, nil
  applyScrollForActive()
  eq(pane.scrollTop, 0, "brak pomiaru i HTML daje zero")
  pane.scrollHeight, pane.html = 75, "arkszept-empty"
  applyScrollForActive()
  eq(pane.scrollTop, 0, "empty czytany od gory")
  pane.html = "wiadomosc"
  applyScrollForActive()
  eq(pane.scrollTop, 75, "wiadomosci przewijane na dol")

  local scheduleInitialScroll = getUpvalue(ui.togglePopup, "scheduleInitialScroll")
  pane.scrollHeight = 0
  local scheduled, callback = 0, nil
  withGlobal("tempTimer", function(_, fn)
    scheduled = scheduled + 1
    callback = fn
  end, function()
    scheduleInitialScroll()
    eq(scheduled, 1, "pierwsza probe odlozono")
    for _ = 1, 30 do
      local current = callback
      callback = nil
      current()
    end
    eq(scheduled, 30, "budzet nie planuje ponad 30 prob")
    eq(callback, nil, "ostatnia proba konczy scheduler")
  end)
  pane.scrollHeight, pane.html, pane.scrollTop = oldHeight, oldHtml, oldTop
end)

test("layout i timeout historii obsluguja brakujace dane", function()
  local root = getUpvalue(ui.applyLayout, "root")
  local oldWidth, oldHeight = root.width, root.height
  root.width, root.height = nil, nil
  ui.applyLayout()
  eq(ui.dataset.layout, "single", "brak szerokosci")
  eq(ui.dataset.compact, true, "brak wysokosci")
  root.width, root.height = 640, 300
  ui.applyLayout()
  eq(ui.dataset.layout, "two", "prog dwoch paneli")
  eq(ui.dataset.compact, false, "wysoki panel")
  root.width, root.height = oldWidth, oldHeight

  local target = contact("Pendingtarget")
  ui.activeContact = nil
  ui.contacts = { target }
  assert(type(initialLogic.onPendingTimeout) == "function", "fixture: hook timeoutu")
  initialLogic.findContactByName = nil
  initialLogic.onPendingTimeout({ contactName = target.name })
  initialLogic.findContactByName = function(name)
    return name == target.name and target or nil
  end
  initialLogic.onPendingTimeout({ contactName = target.name })
  eq(target.unseenCount, 1, "brak licznika startuje od zera")
  target.unseenCount = 4
  initialLogic.onPendingTimeout({ contactName = target.name })
  eq(target.unseenCount, 5, "istniejacy licznik rosnie")
  ui.activeContact = target
  initialLogic.onPendingTimeout({ contactName = target.name })
  eq(target.unseenCount, 5, "widoczny kontakt nie liczy niewidzianych")
  ui.activeContact = nil
end)

test("przelaczanie i lista kontaktow zachowuja puste stany", function()
  resetSurface(nil)
  eq(ui.switchTo("Missing"), nil, "pusta lista kontaktow")
  local c = contact("Switchtarget")
  c.unseenCount = 6
  c.scrollTop = "not-a-number"
  ui.contacts = { c }
  ui.setPanelAdapter({ open = function() end, close = function() end,
    isOpen = function() return true end })
  eq(ui.switchTo(c.name), c, "kontakt odnaleziony")
  eq(c.unseenCount, 0, "otwarty dol czysci licznik")
  c.unseenCount = 3
  c.scrollTop = 12
  ui.switchTo(c.name)
  eq(c.unseenCount, 3, "starsza historia zachowuje licznik")
  withUpvalue(ui.switchTo, "panel", nil, function()
    eq(ui.switchTo(c.name), c, "brak adaptera panelu")
  end)
  withUpvalue(ui.switchTo, "panel", {}, function()
    eq(ui.switchTo(c.name), c, "niepelny adapter panelu")
  end)

  ui.activeContact = c
  withLogic(nil, function()
    notContains(ui.renderContactList(), "arkszept-ico-ttl", "brak logiki TTL")
  end)
  withLogic({}, function()
    notContains(ui.renderContactList(), "arkszept-ico-ttl", "brak loadTtlSec")
  end)
  withLogic({ loadTtlSec = function() return 30 end }, function()
    contains(ui.renderContactList(), "arkszept-ico-ttl", "TTL na liscie")
  end)
  ui.contacts = {}
  ui.onMuteToggle("Missing")
  ui.contacts = { c }
  ui.onContactsPersist = nil
  local muted = c.voiceMuted
  ui.onMuteToggle(c.name)
  eq(c.voiceMuted, not muted, "mute bez hooka persist")
end)

test("przyciski menu TTL i kompozer maja jawne fallbacki", function()
  local makeButton = getUpvalue(ui.renderComposerRow, "makeButton")
  eq(makeButton("x", nil, nil), '<button class="x"></button>', "pusty przycisk")
  local c = contact()
  resetSurface(c)
  local items = {}
  for index, item in ipairs(ui.MENU_ITEMS) do items[index] = item; ui.MENU_ITEMS[index] = nil end
  local emptyMenu = ui.renderContactMenu(c)
  for index, item in ipairs(items) do ui.MENU_ITEMS[index] = item end
  notContains(emptyMenu, "data-menu-action", "pusty rejestr menu")

  ui.activeContact = nil
  ui.onEncryptCheckChange(c, true)
  eq(c.encryptOut, true, "checkbox bez aktywnego kontaktu")
  withLogic(nil, function()
    eq(ui.renderTtlChip(), "", "brak kontaktu i logiki")
    ui.activeContact = c
    eq(ui.renderTtlChip(), "", "brak logiki TTL")
    contains(ui.renderTtlView(c), "Wyłączone", "domyslny preset")
  end)
  withLogic({}, function()
    eq(ui.renderTtlChip(), "", "brak loadTtlSec")
    contains(ui.renderTtlView(c), "Wyłączone", "brak loadFn")
  end)
  withLogic({ loadTtlSec = function() return 120 end }, function()
    contains(ui.renderTtlChip(), "arkszept-ttl-chip", "aktywny chip TTL")
    contains(ui.renderTtlView(c), "2 minuty", "wczytany preset")
  end)
  local presets = {}
  for index, preset in ipairs(ui.TTL_PRESETS) do
    presets[index] = preset; ui.TTL_PRESETS[index] = nil
  end
  local emptyTtl = ui.renderTtlView(c)
  for index, preset in ipairs(presets) do ui.TTL_PRESETS[index] = preset end
  notContains(emptyTtl, "data-ttl", "pusta lista presetow")

  ui.activeContact = nil
  contains(ui.renderComposerTools(), 'title="Wyślij obraz"', "obraz bez kontaktu")
  contains(ui.renderComposerRow(nil), "wybierz czas", "TTL bez kontaktu")
  c.encryptOut = false
  ui.activeContact = c
  contains(ui.renderComposerTools(), "Obrazy wymagają szyfrowania", "bramka obrazu")
  contains(ui.renderComposerRow(c), "Znikające wiadomości wymagają szyfrowania",
    "bramka TTL")
  c.encryptOut = true
  ui.toggleBearerMenu()
  contains(ui.renderBearerChip(), 'aria-expanded="true"', "otwarte menu nosnika")
  ui.activeContact = nil
  eq(ui.renderBearerMenu(), "", "otwarte menu bez kontaktu")
  ui.toggleBearerMenu()
end)

test("licznik multicast i picker akceptuja brak logiki i kontaktow", function()
  resetSurface(nil)
  withLogic(nil, function()
    contains(ui.renderLineCounter(0, false), "linie: 1/2", "domyslny limit linii")
  end)
  withLogic({ TELEPATHY_MAX_LINES = 1 }, function()
    contains(ui.renderLineCounter(10000, false), "arkszept-danger-text", "przekroczony limit")
  end)
  contains(ui.renderDoBtn(), "Odbiorcy: —", "brak kontaktu w etykiecie")
  ui.activeContact = contact("Currentcontact")

  withLogic(nil, function()
    ui.contacts = nil
    ui.mcAutoSelect({}, "brak dopasowania")
    contains(ui.viewState().mcAutoNote, "Brak dopasowania", "notka bez logiki")
  end)
  withLogic({ contacts = { contact("Pickercontact") } }, function()
    ui.mcAutoSelect({ "Pickercontact" }, "brak dopasowania")
    eq(ui.viewState().mcMode, "current", "brak mcMatchContacts")
  end)
  withLogic({ contacts = {}, mcMatchContacts = function() return { "A", "B", "C" } end }, function()
    ui.mcAutoSelect({ "A" }, "brak dopasowania")
    eq(ui.viewState().mcMode, "picked", "dopasowania z logiki")
    contains(ui.renderDoBtn(), "+1", "skrocona etykieta trzech odbiorcow")
  end)

  local c = contact()
  resetSurface(c)
  ui.contacts = nil
  withLogic(nil, function()
    ui.onComposerEvent("do-toggle")
    contains(ui.renderPicker(), "arkszept-pick-list", "pusta lista pickera")
  end)
  ui.contacts = { { name = "Nomachine", history = {} } }
  withLogic({}, function()
    contains(ui.renderPicker(), 'data-name="Nomachine" disabled', "brak maszyny")
  end)
  ui.onComposerEvent("do-toggle")
end)

test("emoji obsluguje puste pole i niepoprawna liste ostatnich", function()
  local renderEmojiPanel = getUpvalue(ui.renderPicker, "renderEmojiPanel")
  local c = contact()
  resetSurface(nil)
  ui.onComposerEvent("emoji-toggle")
  eq(ui.viewState().emojiOpen, false, "brak kontaktu blokuje otwarcie")
  resetSurface(c)
  withGlobal("loadPrefs", function() return {} end, function()
    withGlobal("savePrefs", function() end, function()
      ui.onComposerEvent("emoji-toggle")
      contains(renderEmojiPanel(), "arkszept-emoji-grid", "panel bez recent")
      local textarea = getUpvalue(ui.onComposerInput, "textarea")
      local oldText = textarea.text
      textarea.text = nil
      contains(ui.renderComposerMeta(), "linie: 1/2", "meta bez tekstu")
      ui.onComposerEvent("emoji-pick", { ch = "🙂" })
      eq(textarea.text, "🙂", "emoji w pustym polu")
      textarea.text = oldText
      withUpvalue(renderEmojiPanel, "emojiQuery", nil, function()
        contains(renderEmojiPanel(), 'value=""/>', "brak zapytania")
      end)
      local sparse = { "first", "second" }
      sparse[1] = nil
      withUpvalue(renderEmojiPanel, "loadEmojiRecent", function() return sparse end,
        function()
          contains(renderEmojiPanel(), "arkszept-emoji-recent", "rzadkie recent")
        end)
    end)
  end)
  ui.activeContact = nil
  ui.onComposerEvent("emoji-toggle")
  eq(ui.viewState().emojiOpen, false, "zamkniecie bez kontaktu")
end)

test("IoS rozroznia niekompletna sesje i mozliwosci rozmowcy", function()
  local c = contact()
  resetSurface(c)
  local controller = { startFile = function() return true end }
  ui.setIosController(controller)
  withLogic(nil, function()
    c.machine = nil
    local started, err = ui.iosProcessFile("x.png")
    eq(started, nil); eq(err, "Obrazy wymagają sparowania kontaktu", "brak maszyny")
    c.machine = { state = "sparowany", session = { active = function() return false end } }
    started, err = ui.iosProcessFile("x.png")
    eq(started, nil); eq(err, "Obrazy wymagają sparowania kontaktu", "funkcja active=false")
    c.machine = { state = "sparowany", peerCaps = "invalid",
      session = { active = function() return true end } }
    started, err = ui.iosProcessFile("x.png")
    eq(started, nil); eq(err, "Rozmówca nie obsługuje obrazów", "niepoprawne caps")
    c.machine = { state = "sparowany", peerCaps = 2,
      session = { active = function() return true end } }
    eq(ui.iosProcessFile("x.png"), true, "funkcja active=true")
  end)
  ui.setIosController(nil)
end)

test("status multicast i warstwy modalne obsluguja puste zbiory", function()
  local c = contact()
  local empty = ui.buildMcStatus(c, {}, 1)
  contains(empty, "arkszept-mc-status", "brak recipients")
  local expanded = ui.buildMcStatus(c, { recipients = {}, mcExpanded = true }, 1)
  contains(expanded, "arkszept-mc-status", "zero nog w rozwinieciu")
  notContains(expanded, "arkszept-mc-row", "brak wierszy nog")

  resetSurface(c)
  local entry = { dir = "out", text = "x", counter = 1, epoch = 1 }
  c.history = { entry }
  eq(ui.modalBlock(), false, "brak warstw")
  ui.onHistoryEvent(c, "react-toggle", 1)
  eq(ui.modalBlock(), true, "picker reakcji")
  ui.onHistoryEvent(c, "react-toggle", 1)
  ui.onHistoryEvent(c, "msg-del", 1)
  eq(ui.modalBlock(), true, "potwierdzenie wpisu")
  ui.onHistoryEvent(c, "del-cancel", 1)
  ui.onComposerEvent("img-pick")
  eq(ui.modalBlock(), true, "sciezka obrazu")
  ui.onComposerEvent("img-pick")
  eq(ui.modalBlock(), false, "warstwy zamkniete")
end)

test("VoS obsluguje puste cele i kazdy strażnik nagrywania", function()
  local startVosRecording = getUpvalue(ui.vosToggleRecording, "startVosRecording")
  local finishVosRecording = getUpvalue(ui.vosToggleRecording, "finishVosRecording")
  local vosTargets = getUpvalue(startVosRecording, "vosTargets")
  local currentVosLadderPlan = getUpvalue(startVosRecording, "currentVosLadderPlan")
  resetSurface(nil)
  local names, mode = vosTargets()
  eq(#names, 0, "brak kontaktu nie ma celow")
  eq(mode, "solo", "puste cele sa trybem solo")
  eq(currentVosLadderPlan("mic"), nil, "puste cele nie maja planu drabinki")
  local findFirstOpusEligible = getUpvalue(currentVosLadderPlan, "findFirstOpusEligible")
  assert(findFirstOpusEligible, "helper uprawnien Opus niedostepny")
  local lgEmpty = { findContactByName = function() return nil end }
  eq(findFirstOpusEligible(lgEmpty, {}), false, "pusta lista celow = brak uprawnien")

  local c = contact()
  resetSurface(c)
  ui.onComposerEvent("mc-radio-picked")
  c.bearer = nil
  names, mode = vosTargets()
  eq(names[1], c.name, "domyslny nosnik")
  eq(mode, "solo", "pusty wybor nie tworzy multicastu")
  c.bearer = "telepatia"
  withLogic(nil, function()
    local plan = currentVosLadderPlan("mic")
    eq(plan.capMs, 15460, "telepatia bez logiki: fallback 2 linie (15 460 ms)")
  end)
  withLogic({}, function()
    local plan = currentVosLadderPlan("mic")
    eq(plan.capMs, 15460, "telepatia bez jawnego limitu uzywa dwoch linii")
  end)
  withLogic({ TELEPATHY_MAX_LINES = 1 }, function()
    local plan = currentVosLadderPlan("mic")
    eq(plan.capMs, 7680, "jawny limit 1 linii: budzet 2 305 B")
  end)
  c.bearer = "szept"
  ui.onComposerEvent("mc-radio-current")

  local calls = { starts = {}, finishes = {} }
  local controller = {}
  function controller:startRecording(options, done)
    calls.starts[#calls.starts + 1] = options
    done({ session = "synthetic" }, nil)
    return "session"
  end
  function controller:finishRecording(reason, done)
    calls.finishes[#calls.finishes + 1] = reason
    done({ preview = true }, nil)
    return true
  end
  ui.setVosController(controller)
  eq(startVosRecording({}), true, "start z pustymi opcjami")
  eq(calls.starts[1].ptt, false, "domyslne opcje startu")
  eq(calls.starts[1].bind, "F5", "domyslny bind")
  eq(finishVosRecording("stop"), true, "finish z jawnym powodem")
  eq(calls.finishes[1], "stop", "domyslny powod zakonczenia")
  eq(finishVosRecording("stop"), false, "finish bez aktywnego nagrywania")
  withUpvalue(finishVosRecording, "vosRecording", true, function()
    withUpvalue(finishVosRecording, "vosController", nil, function()
      eq(finishVosRecording("stop"), false, "finish bez kontrolera")
    end)
  end)

  local bad = {}
  function bad:startRecording(_, done)
    done(nil, "synthetic start failure")
    return nil, { message = "start rejected" }
  end
  ui.setVosController(bad)
  local started, startErr = startVosRecording({})
  eq(started, nil, "callback bledu startu")
  eq(startErr, "synthetic start failure", "tekstowy blad jest zachowany")
  eq(ui.status.text, "synthetic start failure", "status bledu startu")
  eq(ui.viewState().vosRecording, false, "blad startu zdejmuje flage")

  ui.setVosController(nil)
  started = ui.vosPttDown("F5", false)
  eq(started, nil, "PTT bez kontrolera")
  eq(ui.viewState().vosPttActive, false, "nieudany PTT nie zostaje aktywny")
  ui.onWindowBlur()
  eq(ui.viewState().vosRecording, false, "blur bez nagrywania")

  ui.setVosController(controller)
  eq(ui.vosPttDown("F5", false), true, "PTT startuje")
  eq(ui.viewState().vosPttActive, true, "PTT zapisuje aktywny klawisz")
  eq(ui.vosPttUp("F6"), false, "inny klawisz nie konczy nagrywania")
  eq(ui.viewState().vosRecording, true, "inny klawisz zachowuje nagrywanie")
  eq(ui.vosPttUp("F5"), true, "wlasciwy klawisz konczy nagrywanie")
  eq(calls.finishes[#calls.finishes], "keyup", "keyup konczy nagrywanie")
  eq(ui.viewState().vosPttActive, false, "keyup zdejmuje PTT")
  eq(ui.vosPttDown("F5", false), true, "PTT startuje przed blur")
  ui.onWindowBlur()
  eq(calls.finishes[#calls.finishes], "blur", "blur konczy nagrywanie")
  eq(ui.viewState().vosPttActive, false, "blur zdejmuje PTT")
end)

test("Escape zamyka kazda warstwe bez opcjonalnego stopPropagation", function()
  local c = contact()
  local layers = {
    { open = function() ui.toggleMenu() end, flag = "menuOpen" },
    { open = function() ui.toggleBearerMenu() end, flag = "bearerMenuOpen" },
    { open = function() ui.openTtlView() end, flag = "ttlMenuOpen" },
    { open = function() ui.onComposerEvent("do-toggle") end, flag = "pickerOpen" },
    { open = function() ui.onComposerEvent("emoji-toggle") end, flag = "emojiOpen" },
  }
  for _, layer in ipairs(layers) do
    resetSurface(c)
    layer.open()
    eq(ui.viewState()[layer.flag], true, "fixture otwiera " .. layer.flag)
    eq(ui.onRootKeydown({ key = "Escape" }), true, "Escape obsluzony: " .. layer.flag)
    eq(ui.viewState()[layer.flag], false, "Escape zamyka " .. layer.flag)
  end
  resetSurface(c)
  ui.setInlineMode("add")
  eq(ui.onRootKeydown({ key = "Escape" }), true, "Escape dla formularza")
  eq(ui.viewState().inlineMode, nil, "czysty formularz zamkniety")
  resetSurface(c)
  eq(ui.onRootKeydown({ key = "Escape" }), false, "Escape bez warstwy")
end)

test("wysylka rozroznia brak logiki kontaktu i trybu multicast", function()
  local c = contact()
  resetSurface(c)
  local textarea = getUpvalue(ui.onComposerInput, "textarea")
  local multicastCalls, textCalls = 0, 0
  ui.onComposerEvent("mc-radio-picked")
  textarea.text = "without-logic"
  withLogic(nil, function()
    eq(ui.sendText(), "without-logic", "multicast bez logiki")
  end)
  ui.activeContact = nil
  textarea.text = "without-contact"
  withLogic({ sendMulticast = function() multicastCalls = multicastCalls + 1 end }, function()
    eq(ui.sendText(), "without-contact", "multicast bez kontaktu")
  end)
  ui.activeContact = c
  ui.onComposerEvent("mc-radio-current")
  textarea.text = "current"
  withLogic({ sendMulticast = function() multicastCalls = multicastCalls + 1 end }, function()
    eq(ui.sendText(), "current", "biezacy kontakt omija multicast")
  end)
  eq(multicastCalls, 0, "zadna niepoprawna wysylka multicast")

  textarea.text = "single-no-logic"
  withLogic(nil, function() eq(ui.sendText(), "single-no-logic", "pojedyncza bez logiki") end)
  textarea.text = "single-no-function"
  withLogic({}, function() eq(ui.sendText(), "single-no-function", "pojedyncza bez funkcji") end)
  ui.activeContact = nil
  textarea.text = "single-no-contact"
  withLogic({ sendText = function() textCalls = textCalls + 1 end }, function()
    eq(ui.sendText(), "single-no-contact", "pojedyncza bez kontaktu")
  end)
  eq(textCalls, 0, "brak wysylki bez kontaktu")

  withLogic(nil, function() eq(ui.sendMulticast("x"), nil, "sendMulticast bez logiki") end)
  withLogic({}, function() eq(ui.sendMulticast("x"), nil, "sendMulticast bez funkcji") end)
  withLogic({ sendMulticast = function() multicastCalls = multicastCalls + 1 end }, function()
    eq(ui.sendMulticast("x"), nil, "sendMulticast bez kontaktu")
  end)
  eq(multicastCalls, 0, "strażniki multicastu sa szczelne")

  resetSurface(c)
  ui.onComposerEvent("mc-pick", { name = c.name, checked = true })
  textarea.text = "valid-multicast"
  local validMulticast = nil
  withLogic({ sendMulticast = function(host, text, names)
    validMulticast = { host = host, text = text, names = names }
  end }, function()
    eq(ui.sendText(), "valid-multicast", "poprawny multicast")
  end)
  assert(validMulticast and validMulticast.host == c
    and validMulticast.text == "valid-multicast"
    and validMulticast.names[1] == c.name, "multicast trafia do logiki")
  resetSurface(c)
  textarea.text = "valid-single"
  local validSingle = nil
  withLogic({ sendText = function(host, text) validSingle = { host = host, text = text } end }, function()
    eq(ui.sendText(), "valid-single", "poprawna wysylka pojedyncza")
  end)
  assert(validSingle and validSingle.host == c and validSingle.text == "valid-single",
    "tekst trafia do logiki")

  resetSurface(c)
  ui.openSasView(nil)
  eq(ui.viewState().sasViewOpen, true, "SAS uzywa aktywnego kontaktu")
  ui.closeSasView()
  resetSurface(nil)
  eq(ui.onShieldClick(nil), nil, "tarcza bez kontaktu")
  eq(ui.onShieldClick({}), nil, "tarcza bez maszyny")
end)

test("zdarzenia historii zachowuja wpis przy brakujacej logice", function()
  local c = contact()
  resetSurface(c)
  local entry = { dir = "in", text = "history", epoch = 1 }
  c.history = { entry }
  withLogic(nil, function()
    for _, event in ipairs({ "msg-reveal", "del-local", "del-remote", "react-pick", "del-all" }) do
      eq(ui.onHistoryEvent(c, event, 1), nil, "brak logiki: " .. event)
      eq(c.history[1], entry, "wpis zachowany: " .. event)
    end
  end)
  ui.onHistoryEvent(nil, "msg-reveal", 1)
  ui.onHistoryEvent({}, "msg-reveal", 1)
  ui.onHistoryEvent(c, "msg-reveal", "invalid")
  ui.onHistoryEvent(c, "del-all", "invalid")

  local reactions = {}
  withLogic({ sendReaction = function(_, _, emoji)
    reactions[#reactions + 1] = emoji
  end }, function()
    ui.onHistoryEvent(c, "react-pick", 1)
    ui.onHistoryEvent(c, "react-pick", 1, {})
    ui.onHistoryEvent(c, "react-pick", 1, { emoji = "invalid" })
    ui.onHistoryEvent(c, "react-pick", 1, { emoji = "2" })
  end)
  eq(#reactions, 4, "cztery reakcje")
  eq(reactions[1], 0, "brak arg daje emoji zero")
  eq(reactions[2], 0, "brak pola daje emoji zero")
  eq(reactions[3], 0, "niepoprawne emoji daje zero")
  eq(reactions[4], 2, "poprawne emoji")
end)

test("kontrakt widoku obsluguje braki kontaktu adapterow i logiki", function()
  eq(ui.contactPreview(nil), "—", "podglad bez kontaktu")
  eq(ui.contactPreview({}), "—", "podglad bez historii")
  eq(ui.contactPreview({ history = {} }), "—", "podglad pustej historii")
  eq(ui.contactPreview({ history = { {} } }), "• • •", "podglad bez tekstu")

  local c = contact()
  resetSurface(c)
  eq(ui.isConversationVisible(nil), false, "widocznosc bez kontaktu")
  ui.activeContact = nil
  eq(ui.isConversationVisible(c), false, "widocznosc innego kontaktu")
  ui.activeContact = c
  withUpvalue(ui.isConversationVisible, "panel", nil, function()
    eq(ui.isConversationVisible(c), false, "widocznosc bez panelu")
  end)
  withUpvalue(ui.isConversationVisible, "panel", {}, function()
    eq(ui.isConversationVisible(c), false, "widocznosc bez isOpen")
  end)

  c.unseenCount = 7
  withUpvalue(ui.markRead, "historyAdapter", nil, function()
    ui.markRead(c)
  end)
  eq(c.unseenCount, 0, "markRead bez adaptera")
  c.unseenCount = 5
  withUpvalue(ui.markRead, "historyAdapter", {}, function()
    ui.markRead(c)
  end)
  eq(c.unseenCount, 0, "markRead bez scrollToBottom")
  eq(ui.markRead(nil), nil, "markRead bez kontaktu")

  ui.setIosController(nil)
  ui.setVosController(nil)
  withLogic(nil, function()
    local state = ui.viewState()
    eq(state.iosPreparing, false, "IoS bez kontrolera")
    eq(state.iosEncoding, false, "encoding bez kontrolera")
    eq(state.iosGrayRecalc, false, "gray bez kontrolera")
    eq(state.vosCooldownLeft, 0, "cooldown bez logiki")
  end)
  withLogic({}, function()
    eq(ui.viewState().vosCooldownLeft, 0, "cooldown bez funkcji")
  end)
  withLogic({ vosCooldownLeft = function() return nil end }, function()
    eq(ui.viewState().vosCooldownLeft, 0, "cooldown nil")
  end)
  ui.setIosController({ status = "processing", encoding = true, grayRecalc = true })
  local activeIos = ui.viewState()
  eq(activeIos.iosPreparing, true, "aktywne przetwarzanie IoS")
  eq(activeIos.iosEncoding, true, "aktywne kodowanie IoS")
  eq(activeIos.iosGrayRecalc, true, "aktywne przeliczenie gray IoS")
  ui.setIosController(nil)
end)

test("pozycja menu bez tooltipu dostaje pusty title i renderuje sie", function()
  -- MP-09 F4: MENU_ITEMS jest rejestrem 1:1 z dg, ale render jest
  -- defensywny — pozycja bez wpisu w MENU_TOOLTIPS nie wywala sklejania.
  local c = contact()
  resetSurface(c)
  ui.MENU_ITEMS[#ui.MENU_ITEMS + 1] = { action = "custom-x", label = "Testowa" }
  local html = ui.renderContactMenu(c)
  ui.MENU_ITEMS[#ui.MENU_ITEMS] = nil
  contains(html, 'data-menu-action="custom-x">Testowa</button>',
    "pozycja renderowana bez title")
  notContains(html, 'data-menu-action="custom-x" title=',
    "brak pustego atrybutu title")
  contains(html, 'title="Ustawienia" data-menu-action="settings"',
    "pozycje z tooltipem bez zmian")
end)

test("formularze i usuwanie zachowuja dane przy awarii modulow", function()
  local okFields = ui.validateContactFields({})
  eq(okFields, true, "pusta lista pol")
  local ok, validationErr = ui.submitAddForm(nil, nil, nil)
  eq(ok, false, "puste imie")
  contains(validationErr, "Uzupełnij", "walidacja pustych pol")

  local added = {}
  local wiringStub = {}
  function wiringStub.addContact(name, genitive, dative)
    local c = contact(name)
    c.genitive, c.dative = genitive, dative
    added[#added + 1] = c
    ui.contacts[#ui.contacts + 1] = c
    return c
  end
  resetSurface(nil)
  withModule("arkszept.wiring", wiringStub, nil, function()
    withLogic(nil, function()
      local submitted, err = ui.submitAddForm(" Newcontact ", " Newcontact ", " Newcontact ")
      eq(submitted, true, "dodanie bez logiki")
      eq(err, nil, "brak bledu dodania")
    end)
    withLogic({}, function()
      eq(ui.submitAddForm("Othercontact", "Othercontact", "Othercontact"), true,
        "dodanie bez findContactCi")
    end)
  end)
  eq(#added, 2, "oba kontakty dodane")
  eq(added[1].name, "Newcontact", "normalizacja nazwy")
  eq(added[1].genitive, "newcontact", "normalizacja dopelniacza")

  local edited = contact("Editcontact")
  withModule("arkszept.storage", nil, function() error("synthetic storage unavailable") end,
    function()
      eq(ui.submitEditForm(edited, "Failureform", "Failureform"), true,
        "edycja przy bledzie require")
    end)
  eq(edited.genitive, "failureform", "blad storage nie cofa modelu")
  withModule("arkszept.storage", {}, nil, function()
    eq(ui.submitEditForm(edited, "Emptyform", "Emptyform"), true,
      "edycja bez saveContacts")
  end)
  local saved = 0
  withModule("arkszept.storage", { saveContacts = function() saved = saved + 1 end }, nil,
    function()
      eq(ui.submitEditForm(edited, "Savedform", "Savedform"), true, "edycja z zapisem")
    end)
  eq(saved, 1, "saveContacts wywolane")
  eq(ui.submitEditForm(nil, "A", "A"), false, "edycja bez kontaktu")

  resetSurface(nil)
  eq(ui.deleteActiveContact(), nil, "usuwanie bez kontaktu")
  local c = contact("Deletecontact")
  resetSurface(c)
  withModule("arkszept.wiring", nil, function() error("synthetic wiring unavailable") end,
    function() eq(ui.deleteActiveContact(), nil, "usuwanie przy bledzie require") end)
  withModule("arkszept.wiring", {}, nil, function()
    eq(ui.deleteActiveContact(), nil, "usuwanie bez deleteContact")
  end)
  local deleted = nil
  withModule("arkszept.wiring", { deleteContact = function(name) deleted = name end }, nil,
    function() ui.deleteActiveContact() end)
  eq(deleted, c.name, "deleteContact wywolane")
end)

local ok, err = pcall(function()
  for _, item in ipairs(tests) do
    print("UI BRANCH: " .. item.name)
    item.fn()
  end
end)
package.loaded["arkszept.ui"] = oldLoadedUi
_G.arkszept = oldArkszept
assert(ok, err)
print(string.format("UI BRANCH BOUNDARIES OK: %d grup", #tests))
end
