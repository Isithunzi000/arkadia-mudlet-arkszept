-- Nawigacja i adaptery UI: domyslny panel, Pomoc, desynchronizacja,
-- przelaczanie kontaktow oraz callbacki adapterow. Stan zmieniaja publiczne
-- operacje produktu; asercje odczytuja widocznosc, stan i wywolania adapterow.

local stub = assert(loadfile("tests/lua/mudlet_stub.lua"))()
stub.install()
-- Bez API widgetow host nie podmienia adaptera: testuje sie produktowy
-- fallback dla trybu nietekstowego, a nie natywny adapter hosta.
_G.Geyser = nil
_G.openUserWindow = nil
-- Kazdy test startuje z wlasnym profilem; nie dziedziczy preferencji ani
-- cooldownow przez globalne adaptery pozostawione przez wczesniejsze pliki.
_G.loadPrefs = nil
_G.savePrefs = nil
_G.arkszept = { crypto = {} }
os.execute('rm -rf "' .. stub.state().config.home .. '"')

local function loadCrypto(name)
  return assert(loadfile("src/arkszept/crypto_lua/" .. name))()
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

local MODULES = { "version", "base32", "utf8", "caps", "emoji",
  "gmcp_objects", "ios", "storage", "timers", "wire", "vos", "webm",
  "transport", "wav", "vos_io", "vos_controller", "vos_receiver", "logic",
  "ios_preview", "ui", "host", "updater", "wiring" }
for _, name in ipairs(MODULES) do
  package.loaded["arkszept." .. name] = nil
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
local wire = loaded.wire
local logic = loaded.logic
local wiring = loaded.wiring
loaded.transport.init()

local repaints = {}
ui.onRepaint = function(what)
  repaints[what] = (repaints[what] or 0) + 1
end

local function contains(text, needle, message)
  assert(string.find(text, needle, 1, true) ~= nil,
    message .. ": " .. tostring(text))
end

local function mkPeer(byte, caps)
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
    caps = caps,
  }
end

local function feed(name, lines)
  for _, line in ipairs(lines) do
    assert(wiring.ingestIncomingLine(name, line, "szept"),
      "fixture: odbior ramki bez wyjatku")
  end
end

local function pairedWorld(name, peerByte, caps)
  for i = 1, 70 do wiring.stirEntropy("navigation-" .. name .. "-" .. i) end
  local c = wiring.addContact(name, string.lower(name), string.lower(name))
  local peer = mkPeer(peerByte, caps)
  local our = c.machine:clickPair()
  local offer = assert(wire.parseFrame2(our.frame))
  peer.rxOffer(offer.pub, offer.caps)
  local accepted = peer.clickAccept()
  feed(name, wire.armorPayload(accepted.frame, "AAB"))
  assert(c.machine.state == "sparowany", "fixture: kontakt sparowany")
  assert(c.machine.peerCaps == caps, "fixture: mozliwosci rozmowcy")
  return c, peer
end

local function textInner(text)
  local inner = { wire.INNER2_TEXT }
  for i = 1, #text do inner[#inner + 1] = string.byte(text, i) end
  return inner
end

local function t_default_panel()
  local c = wiring.addContact("Panelprobe", "panelprobe", "panelprobe")
  ui.switchTo(c.name)
  assert(not ui.isConversationVisible(c), "fixture: panel poczatkowo zamkniety")
  ui.togglePopup()
  assert(ui.isConversationVisible(c),
    "domyslny adapter panelu otwiera widoczna rozmowe")
  ui.togglePopup()
  assert(not ui.isConversationVisible(c),
    "domyslny adapter panelu zamyka widoczna rozmowe")

  ui.setPanelAdapter(nil)
  ui.setPanelAdapter({})
  ui.setPanelAdapter({ open = function() end })
  ui.togglePopup()
  assert(ui.isConversationVisible(c),
    "niepelne adaptery nie zastepuja dzialajacego panelu")
  ui.togglePopup()
end

local function t_help_and_desync()
  local c = pairedWorld("Navhelp", 61, 6)
  ui.switchTo(c.name)
  ui.togglePopup()
  assert(ui.isConversationVisible(c), "fixture: rozmowa widoczna przed Pomoca")

  ui.openHelp()
  assert(ui.helpOpen() and ui.viewState().helpOpen and ui.historyModalOpen(),
    "Pomoc otwiera warstwe modalna")
  assert(not ui.isConversationVisible(c), "Pomoc zaslania widocznosc rozmowy")
  local html = ui.renderHelp()
  contains(html, 'data-action="back"', "Pomoc ma przycisk powrotu")
  contains(html, "ArkSzept szyfruje treść", "Pomoc ma tresc normatywna")
  ui.closeHelp()
  assert(not ui.helpOpen() and ui.isConversationVisible(c),
    "zamkniecie Pomocy przywraca widoczna rozmowe")

  logic.reportDesync(c)
  assert(c.desync == true, "fixture: produkt zglosil desynchronizacje")
  ui.markRepairOk(c)
  assert(c.desync == false, "udana naprawa kasuje desynchronizacje")
  logic.reportDesync(c)
  assert(c.desync == true, "fixture: ponowna desynchronizacja")
  ui.markAcceptOk(c)
  assert(c.desync == false, "zgodna akceptacja kasuje desynchronizacje")
  ui.markRepairOk(nil)
  ui.markAcceptOk(nil)
  ui.togglePopup()
end

local function t_switch_guard()
  local first = wiring.addContact("Navguarda", "navguardy", "navguardzie")
  local second = wiring.addContact("Navguardb", "navguardb", "navguardb")
  ui.switchTo(first.name)
  ui.setInlineMode("add")
  ui.setInlineValues("add", { name = "Niezapisany", genitive = "", dative = "" })
  local result = ui.switchTo(second.name)
  assert(result == nil and ui.activeContact == first and ui.guardActive(),
    "brudny formularz blokuje zmiane kontaktu")
  local deferred = ui.guardAction()
  assert(type(deferred) == "function", "guard zachowuje odlozona zmiane kontaktu")
  ui.discardInlineChanges()
  assert(not ui.inlineDirty(), "odrzucenie zmian czysci formularz")
  ui.cancelInline()
  deferred()
  assert(ui.activeContact == second and not ui.guardActive(),
    "odlozona zmiana kontaktu wykonuje sie po odrzuceniu zmian")
  ui.cancelInline()
end

local function fakeImageIo()
  local io = { encodes = 0 }
  function io:decode(options, callback)
    if string.find(options.input, "synthetic-navigation-wire-", 1, true) then
      callback({ output = options.input .. "-preview.png",
        width = self.lastWire.width, height = self.lastWire.height })
    else
      callback({ output = "synthetic-navigation-decoded.png",
        width = 1200, height = 800 })
    end
    return true
  end
  function io:encode(options, callback)
    self.encodes = self.encodes + 1
    local bytes = {}
    for i = 1, 1000 do bytes[i] = (self.encodes + i) % 256 end
    self.lastWire = { output = "synthetic-navigation-wire-" .. self.encodes,
      bytes = bytes, width = math.min(1200, options.maxDim),
      height = math.min(800, options.maxDim), quality = options.quality,
      maxDim = options.maxDim }
    callback(self.lastWire)
    return true
  end
  function io:cancel() return true end
  function io:cleanup() return true end
  return io
end

local function t_ios_recipient_callback()
  local first = pairedWorld("Naviosalfa", 65, 6)
  local second = pairedWorld("Naviosbeta", 66, 2)
  ui.switchTo(first.name)
  local controller = loaded.ios_preview.new({
    io = fakeImageIo(),
    send = function() return { ok = true } end,
  })
  ui.setIosController(controller)
  local started, startErr = ui.iosProcessFile("synthetic-navigation.png")
  assert(started, "fixture: produktowy podglad obrazu gotowy: "
    .. tostring(startErr and startErr.message or startErr))
  assert(controller.preview and controller.preview.contact == first
    and controller.preview.format == loaded.ios.IMAGE_FORMAT_AVIF,
    "fixture: pierwszy odbiorca i format AVIF")

  local before = repaints.ios or 0
  ui.switchTo(second.name)
  assert(controller.preview.contact == second
    and controller.preview.format == loaded.ios.IMAGE_FORMAT_WEBP,
    "zmiana kontaktu przelicza rzeczywisty podglad dla nowego odbiorcy: "
      .. tostring(controller.preview.contact and controller.preview.contact.name)
      .. ", format=" .. tostring(controller.preview.format)
      .. ", aktywny=" .. tostring(ui.activeContact and ui.activeContact.name))
  assert((repaints.ios or 0) > before,
    "callback setRecipient zglasza przerysowanie warstwy IoS")
  controller:cancel("navigation-test-end")
  ui.setIosController(nil)
end

local function t_contacts_and_history_adapter()
  local c, peer = pairedWorld("Navhistory", 67, 6)
  local other = wiring.addContact("Navother", "navother", "navother")
  ui.switchTo(other.name)
  local sealed = peer.session.seal(textInner("synthetic navigation message"))
  feed(c.name, wire.armorPayload(sealed.frame, wire.msgIdFromCounter(0)))
  assert((c.unseenCount or 0) > 0, "fixture: wiadomosc w tle zwieksza licznik")

  local html = ui.renderContactList()
  contains(html, c.name, "lista zawiera sparowany kontakt")
  contains(html, other.name, "lista zawiera drugi kontakt")
  contains(html, "Lista kontaktów", "lista ma etykiete dostepnosci")

  local adapter = { bottom = false, scrollCalls = 0 }
  function adapter.isAtBottom(contact)
    assert(contact == c, "adapter odczytuje aktywny kontakt")
    return adapter.bottom
  end
  function adapter.scrollToBottom(contact)
    assert(contact == c, "przewiniecie dotyczy aktywnego kontaktu")
    adapter.scrollCalls = adapter.scrollCalls + 1
    adapter.bottom = true
  end
  ui.setHistoryAdapter(adapter)
  ui.switchTo(c.name)
  assert((c.unseenCount or 0) > 0,
    "zamkniety panel nie kasuje licznika przy zmianie kontaktu")
  ui.togglePopup()
  assert(not ui.isConversationVisible(c),
    "otwarty panel poza dolem historii nie jest widoczna rozmowa")
  ui.markRead(c)
  assert(c.unseenCount == 0 and adapter.scrollCalls == 1
    and ui.isConversationVisible(c),
    "markRead przewija rzeczywisty adapter i konczy widocznosc na dole")
  ui.togglePopup()
  ui.setHistoryAdapter({})
end

local function historyPaneModel()
  assert(type(_G.scrollHistoryToTarget) == "function",
    "fixture: produkt udostepnia cel przewijania")
  local i = 1
  while true do
    local name, value = debug.getupvalue(_G.scrollHistoryToTarget, i)
    if not name then break end
    if name == "activeRootHtml" then
      local j = 1
      while true do
        local nestedName, nestedValue = debug.getupvalue(value, j)
        if not nestedName then break end
        if nestedName == "historyPane" then return nestedValue end
        j = j + 1
      end
    end
    i = i + 1
  end
  error("fixture: brak modelu metryk historii")
end

local function t_no_contact_composer()
  assert(ui.activeContact == nil, "fixture: kompozer startuje bez kontaktu")
  contains(ui.renderDoBtn(),
    '<button class="arkszept-do-btn" disabled>Odbiorcy: —</button>',
    "przycisk odbiorcow bez kontaktu jest nieaktywny i ma pusta etykiete")
  ui.onComposerEvent("do-toggle")
  assert(not ui.viewState().pickerOpen,
    "przycisk odbiorcow bez kontaktu nie otwiera pickera")
end

local function t_scroll_list_timeout_and_note()
  local c = pairedWorld("Navcoverage", 68, 6)
  ui.switchTo(c.name)
  ui.onBearerPick("telepatia")
  contains(ui.renderContactList(),
    '<span class="arkszept-pill arkszept-pill-tele">telepatia</span>',
    "lista kontaktow pokazuje pigulke telepatii dla sparowanego kontaktu")

  _G.composerText = "Synthetic active timeout"
  ui.onComposerInput()
  local timers = stub.state().widgets.timers
  local timerCount = #timers
  assert(ui.sendText() == "Synthetic active timeout",
    "fixture: produkt przyjal szyfrowana wiadomosc")
  local entry = c.history[#c.history]
  assert(entry and entry.status == "wyslano" and #timers == timerCount + 1,
    "fixture: transport domknal wpis, a korelacja echa ma timer")
  local historyRepaints = repaints.history or 0
  timers[#timers].fn()
  assert(entry.status == "wyslano", "timeout echa nie zmienia wyniku transportu")
  assert((repaints.history or 0) == historyRepaints,
    "neutralny timeout nie wymusza semantycznego przerysowania")
  _G.composerText = nil
  ui.onComposerInput()
  ui.onBearerPick("szept")

  local pane = historyPaneModel()
  local saved = { scrollHeight = pane.scrollHeight, scrollTop = pane.scrollTop,
    html = pane.html }
  pane.scrollHeight = 480
  pane.scrollTop = 37
  pane.html = '<div class="arkszept-empty">Synthetic onboarding</div>'
  assert(not ui.isConversationVisible(c), "fixture: panel jest zamkniety")
  ui.togglePopup()
  assert(pane.scrollTop == 0,
    "pierwsze przewiniecie pustego stanu ustawia gore historii")
  ui.togglePopup()

  pane.scrollHeight = 0
  pane.scrollTop = 0
  pane.html = '<div class="arkszept-msg-own">Synthetic history</div>'
  timerCount = #timers
  ui.togglePopup()
  assert(#timers == timerCount + 1,
    "brak metryk historii odklada przewiniecie przez produktowy timer")
  pane.scrollHeight = 320
  timers[#timers].fn()
  assert(pane.scrollTop == 320,
    "odroczone przewiniecie ustawia dol niepustej historii")
  ui.togglePopup()
  pane.scrollHeight, pane.scrollTop, pane.html =
    saved.scrollHeight, saved.scrollTop, saved.html

  ui.onComposerEvent("do-toggle")
  loaded.gmcp_objects.reset()
  ui.onComposerEvent("pick-team")
  contains(ui.renderPicker(),
    'class="arkszept-picker-note">Drużyna: brak sparowanych kontaktów do zaznaczenia',
    "picker renderuje notke pustego automatycznego wyboru")
  ui.onComposerEvent("mc-radio-current")
  ui.onComposerEvent("do-toggle")
end

local function loadUiWithout(dependency)
  local uiKey = "arkszept.ui"
  local dependencyKey = "arkszept." .. dependency
  local oldUi = package.loaded[uiKey]
  local oldDependency = package.loaded[dependencyKey]
  local oldPreload = package.preload[dependencyKey]
  package.loaded[uiKey] = nil
  package.loaded[dependencyKey] = nil
  package.preload[dependencyKey] = function()
    error("synthetic unavailable " .. dependency)
  end
  local ok, result = pcall(require, uiKey)
  package.loaded[uiKey] = oldUi
  package.loaded[dependencyKey] = oldDependency
  package.preload[dependencyKey] = oldPreload
  assert(ok, "ladowanie UI bez " .. dependency .. " nie moze wyrzucac wyjatku: "
    .. tostring(result))
  assert(type(result) == "table" and result._error ==
    "arkszept.ui: brak arkszept." .. dependency,
    "brak " .. dependency .. " zwraca jawny blad zaleznosci UI")
  local key, value = next(result)
  assert(key == "_error" and next(result, key) == nil and value ~= nil,
    "blad " .. dependency .. " nie zwraca czesciowo zbudowanego UI")
  assert(package.loaded[uiKey] == ui
    and package.loaded[dependencyKey] == oldDependency
    and package.preload[dependencyKey] == oldPreload,
    "fixture: moduly przywrócone po awarii " .. dependency)
end

local function t_dependency_load_errors()
  loadUiWithout("wire")
  loadUiWithout("vos")
  assert(type(ui.renderContactList) == "function"
    and ui.activeContact.name == "Navcoverage",
    "awarie ladowania w izolowanych require nie zmieniaja aktywnego UI")
end

return function()
  t_no_contact_composer()
  t_default_panel()
  t_help_and_desync()
  t_switch_guard()
  t_ios_recipient_callback()
  t_contacts_and_history_adapter()
  t_scroll_list_timeout_and_note()
  t_dependency_load_errors()
end
