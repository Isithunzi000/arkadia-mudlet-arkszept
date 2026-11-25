-- Pokrycie behawioralne dispatchera kompozera: picker multicastu, GMCP,
-- emoji oraz wszystkie zdarzenia IoS. Stan produktu zmieniaja wylacznie
-- publiczne operacje UI; asercje odczytuja viewState, render lub wynik
-- rzeczywistej operacji. Kontroler IoS jest atrapa granicy natywnej.

local stub = assert(loadfile("tests/lua/mudlet_stub.lua"))()
stub.install()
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
  "ui", "host", "updater", "wiring" }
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
  if name == "ui" then
    assert(type(m.setPanelAdapter) == "function",
      "fixture: ui udostepnia adapter panelu")
  end
  loaded[name] = m
  _G.arkszept[name] = m
end

local wiring = loaded.wiring
local wire = loaded.wire
local gmcp = loaded.gmcp_objects
local ui = loaded.ui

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
    caps = 2,
  }
end

local function pairedWorld(name, genitive, dative, peerByte)
  for i = 1, 70 do wiring.stirEntropy("composer-" .. name .. "-" .. i) end
  local c = wiring.addContact(name, genitive, dative)
  local peer = mkPeer(peerByte)
  local our = c.machine:clickPair()
  local offer = assert(wire.parseFrame2(our.frame))
  peer.rxOffer(offer.pub, offer.caps)
  local accepted = peer.clickAccept()
  for _, line in ipairs(wire.armorPayload(accepted.frame, "AAB")) do
    local ok = wiring.ingestIncomingLine(name, line, "szept")
    assert(ok, "fixture: parowanie bez wyjatku")
  end
  assert(c.machine.state == "sparowany",
    "fixture: kontakt sparowany, stan=" .. tostring(c.machine.state)
      .. ", ingest=" .. tostring(wiring.lastIngestError))
  assert(c.machine.peerCaps == 2, "fixture: rozmowca obsluguje obrazy")
  return c
end

local function withoutGmcp(event)
  local key = "arkszept.gmcp_objects"
  local oldLoaded, oldPreload = package.loaded[key], package.preload[key]
  package.loaded[key] = nil
  package.preload[key] = function() error("synthetic unavailable GMCP") end
  ui.onComposerEvent(event)
  package.loaded[key], package.preload[key] = oldLoaded, oldPreload
end

local function contains(text, needle, message)
  assert(string.find(text, needle, 1, true) ~= nil,
    message .. ": " .. tostring(text))
end

local function notContains(text, needle, message)
  assert(string.find(text, needle, 1, true) == nil,
    message .. ": " .. tostring(text))
end

local function t_multicast_dispatch(c, other)
  ui.switchTo(c.name)
  ui.onComposerEvent("do-toggle")
  assert(ui.viewState().pickerOpen == true, "Do otwiera picker")

  ui.onComposerEvent("mc-pick")
  ui.onComposerEvent("mc-pick", {})
  assert(ui.viewState().mcMode == "current",
    "niepelny argument mc-pick nie zmienia trybu")

  ui.onComposerEvent("mc-pick", { name = other.name, checked = true })
  local state = ui.viewState()
  assert(state.mcMode == "picked" and state.mcPicked[other.name] == true,
    "mc-pick zaznacza kontakt i wybiera tryb Wybrani")
  ui.onComposerEvent("mc-pick", { name = other.name, checked = false })
  assert(ui.viewState().mcPicked[other.name] == nil,
    "mc-pick odznacza kontakt")

  gmcp.reset()
  ui.onComposerEvent("pick-team")
  state = ui.viewState()
  assert(state.mcMode == "current" and state.mcAutoNote
    and string.find(state.mcAutoNote, "Drużyna:", 1, true),
    "pusta druzyna wraca do biezacego kontaktu z notka")
  ui.onComposerEvent("mc-radio-picked")
  state = ui.viewState()
  assert(state.mcMode == "picked" and state.mcAutoNote == nil,
    "radio Wybrani czysci notke automatyczna")

  ui.onComposerEvent("pick-team")
  assert(ui.viewState().mcAutoNote ~= nil, "fixture: notka przed radio current")
  ui.onComposerEvent("mc-radio-current")
  state = ui.viewState()
  assert(state.mcMode == "current" and state.mcAutoNote == nil,
    "radio Biezacy czysci notke automatyczna")

  gmcp.applyData({
    [11] = { team = true, desc = c.name .. " oraz " .. other.name },
    [12] = { team = false, desc = "Nieznany opis" },
  })
  ui.onComposerEvent("pick-team")
  state = ui.viewState()
  assert(state.mcMode == "picked" and state.mcPicked[c.name] == true
    and state.mcPicked[other.name] == true and state.mcAutoNote == nil,
    "GMCP druzyny zaznacza wszystkich pasujacych sparowanych kontaktow")

  withoutGmcp("pick-team")
  assert(ui.viewState().mcMode == "current"
    and ui.viewState().mcAutoNote ~= nil,
    "brak modulu GMCP daje jawny pusty wynik druzyny")

  gmcp.reset()
  gmcp.applyData({
    [21] = { avatar = true, desc = c.name },
    [22] = { team = true, desc = other.name },
    [23] = { desc = c.name },
    [24] = {},
  })
  ui.onComposerEvent("pick-location")
  state = ui.viewState()
  assert(state.mcMode == "picked" and state.mcPicked[c.name] == true
    and state.mcPicked[other.name] == true,
    "lokacja pomija awatar uzytkownika i akceptuje pozostale opisy")

  gmcp.reset()
  ui.onComposerEvent("pick-location")
  assert(ui.viewState().mcMode == "current"
    and string.find(ui.viewState().mcAutoNote, "Lokacja:", 1, true),
    "pusta lokacja pokazuje notke i wraca do biezacego")
  withoutGmcp("pick-location")
  assert(ui.viewState().mcAutoNote ~= nil,
    "brak modulu GMCP daje jawny pusty wynik lokacji")

  ui.onComposerEvent("mc-radio-current")
  ui.onComposerEvent("do-toggle")
  assert(ui.viewState().pickerOpen == false, "Do zamyka picker")
end

local function t_emoji_dispatch(c)
  ui.switchTo(c.name)
  ui.onComposerEvent("do-toggle")
  ui.onComposerEvent("emoji-toggle")
  local state = ui.viewState()
  assert(state.emojiOpen == true and state.pickerOpen == false,
    "emoji i picker sa wzajemnie rozlaczne")

  ui.onComposerEvent("emoji-search", { q = "kot" })
  local html = ui.renderPicker()
  contains(html, 'value="kot"', "wyszukiwarka emoji trafia do renderu")
  ui.onComposerEvent("emoji-search")
  html = ui.renderPicker()
  contains(html, 'value=""', "brak argumentu czysci wyszukiwanie emoji")
  notContains(html, "arkszept-emoji-recent",
    "puste preferencje nie tworza sekcji ostatnich")

  local emojiKey = "arkszept.emoji"
  local oldEmojiLoaded = package.loaded[emojiKey]
  local oldEmojiPreload = package.preload[emojiKey]
  package.loaded[emojiKey] = nil
  package.preload[emojiKey] = function() error("synthetic unavailable emoji") end
  html = ui.renderPicker()
  contains(html, 'class="arkszept-emoji-grid"></div>',
    "blad modulu emoji daje pusta siatke bez wyjatku")
  package.loaded[emojiKey] = {}
  html = ui.renderPicker()
  contains(html, 'class="arkszept-emoji-grid"></div>',
    "modul bez sekcji emoji daje pusta siatke")
  package.loaded[emojiKey] = { EMOJI_SECTIONS = {
    { name = "Pusta sekcja" },
    { name = "Sekcja syntetyczna", items = {
      { ch = "A" }, { ch = "B", name = "Beta" },
    } },
  } }
  html = ui.renderPicker()
  contains(html, 'data-ch="A" title="A"',
    "brak nazwy emoji uzywa znaku jako etykiety")
  contains(html, 'data-ch="B" title="Beta"', "sekcje emoji renderuja nazwe")
  notContains(html, "Pusta sekcja", "sekcja bez elementow nie ma naglowka")
  ui.onComposerEvent("emoji-search", { q = "  BETA  " })
  html = ui.renderPicker()
  contains(html, 'data-ch="B"', "szukanie przycina biale znaki i ignoruje wielkosc")
  notContains(html, 'data-ch="A"', "szukanie odrzuca element bez pasujacej nazwy")
  notContains(html, "arkszept-emoji-recent",
    "sekcja ostatnich znika przy aktywnym zapytaniu")
  ui.onComposerEvent("emoji-search", { q = "brak" })
  html = ui.renderPicker()
  contains(html, 'class="arkszept-emoji-grid"></div>',
    "zapytanie bez trafien daje pusta siatke")
  package.loaded[emojiKey] = oldEmojiLoaded
  package.preload[emojiKey] = oldEmojiPreload
  ui.onComposerEvent("emoji-search")

  local originalLoad = _G.loadPrefs
  local originalSave = _G.savePrefs
  _G.loadPrefs = nil
  html = ui.renderPicker()
  contains(html, "arkszept-emoji-panel",
    "brak adaptera odczytu nie zamyka panelu emoji")
  notContains(html, "arkszept-emoji-recent",
    "brak adaptera odczytu daje pusta liste ostatnich")
  _G.loadPrefs = function() error("synthetic emoji prefs read") end
  html = ui.renderPicker()
  notContains(html, "arkszept-emoji-recent",
    "wyjatek odczytu preferencji jest izolowany")
  _G.loadPrefs = function() return "synthetic invalid prefs" end
  html = ui.renderPicker()
  notContains(html, "arkszept-emoji-recent",
    "nieprawidlowy typ preferencji daje pusta liste")
  _G.loadPrefs = function() return { "😀", 42, false, "🚀" } end
  html = ui.renderPicker()
  contains(html, 'data-ch="😀"', "ostatnie emoji renderuja lancuchy")
  contains(html, 'data-ch="🚀"', "filtr zachowuje kolejne poprawne emoji")
  notContains(html, 'data-ch="42"', "filtr odrzuca wartosci niebedace lancuchami")
  _G.loadPrefs = originalLoad

  _G.composerText = ""
  ui.onComposerInput()
  local historyBefore = #c.history
  _G.savePrefs = nil
  ui.onComposerEvent("emoji-pick", { ch = "🚀" })
  _G.savePrefs = originalSave
  assert(ui.viewState().emojiOpen and #c.history == historyBefore,
    "brak adaptera zapisu nie przerywa wstawiania ani nie wysyla")

  local chars = { "😀", "😃", "😄", "😁", "😆", "😅", "😂", "🙂",
    "🙃", "😉", "😊", "😇", "🥰", "😍", "🤩", "😘", "😋" }
  for _, ch in ipairs(chars) do ui.onComposerEvent("emoji-pick", { ch = ch }) end
  local recent = loadPrefs("arkszept.emoji_recent")
  assert(type(recent) == "table" and #recent == 16
    and recent[1] == "😋" and recent[16] == "😃",
    "ostatnie emoji maja limit 16 i porzadek od najnowszego")
  ui.onComposerEvent("emoji-pick", { ch = "😍" })
  recent = loadPrefs("arkszept.emoji_recent")
  local occurrences = 0
  for _, ch in ipairs(recent) do if ch == "😍" then occurrences = occurrences + 1 end end
  assert(#recent == 16 and recent[1] == "😍" and recent[16] == "😃"
    and occurrences == 1, "ponowny wybor przenosi emoji bez duplikatu")
  html = ui.renderPicker()
  contains(html, "arkszept-emoji-recent", "ostatnie emoji maja wlasna sekcje")
  contains(html, 'data-event="emoji-pick" data-ch="😍"',
    "sekcja ostatnich renderuje rzeczywisty przycisk wyboru")

  _G.composerText = "A"
  ui.onComposerInput()
  ui.onComposerEvent("emoji-pick")
  ui.onComposerEvent("emoji-pick", {})
  ui.onComposerEvent("emoji-pick", { ch = "😀" })
  local sent = ui.sendText()
  assert(sent == "A😀", "emoji wchodzi do tekstu bez samodzielnej wysylki")
  local entry = c.history[#c.history]
  assert(entry and entry.text == "A😀" and entry.dir == "out",
    "dopiero jawne Wyslij przekazuje tekst z emoji do produktu")
  recent = loadPrefs("arkszept.emoji_recent")
  assert(type(recent) == "table" and recent[1] == "😀",
    "wybrany znak trafia do ostatnich emoji")
  _G.composerText = nil
  ui.onComposerEvent("emoji-toggle")
  assert(ui.viewState().emojiOpen == false, "emoji-toggle zamyka panel")
end

local function imageController()
  local controller = {
    status = "idle",
    encoding = false,
    grayRecalc = false,
    preview = { gray = false, caption = "" },
    calls = {},
    sendMode = "ok",
  }
  local function record(self, name, value)
    self.calls[#self.calls + 1] = { name = name, value = value }
  end
  function controller:startFile(contact, path, callback)
    record(self, "file", { contact = contact, path = path,
      callback = type(callback) })
    return true
  end
  function controller:startClipboard(contact, callback)
    record(self, "clipboard", { contact = contact, callback = type(callback) })
    return true
  end
  function controller:setGray(value, callback)
    record(self, "gray", { value = value, callback = type(callback) })
    self.preview = self.preview or {}
    self.preview.gray = value
    return true
  end
  function controller:setCaption(value, callback)
    record(self, "caption", { value = value, callback = type(callback) })
    self.preview = self.preview or {}
    self.preview.caption = value
    return true
  end
  function controller:send()
    record(self, "send")
    if self.sendMode == "reason" then
      return { ok = false, reason = "Synthetic image rejection" }
    end
    if self.sendMode == "error" then
      return nil, { message = "Synthetic image transport error" }
    end
    return { ok = true }
  end
  function controller:finishSend()
    record(self, "finish")
    return true
  end
  function controller:cancel(reason)
    record(self, "cancel", reason)
    return true
  end
  return controller
end

local function lastCall(controller, name)
  for i = #controller.calls, 1, -1 do
    if controller.calls[i].name == name then return controller.calls[i] end
  end
  return nil
end

local function callCount(controller, name)
  local n = 0
  for _, call in ipairs(controller.calls) do
    if call.name == name then n = n + 1 end
  end
  return n
end

local function t_image_dispatch(c)
  ui.switchTo(c.name)
  ui.setIosController(nil)
  ui.onComposerEvent("img-pick")
  assert(ui.viewState().imgPathOpen == true, "ikona obrazu otwiera sciezke")
  ui.onComposerEvent("img-pick")
  assert(ui.viewState().imgPathOpen == false,
    "zamkniecie bez kontrolera jest bezpieczne")

  local controller = imageController()
  ui.setIosController(controller)
  ui.onComposerEvent("do-toggle")
  ui.onComposerEvent("emoji-toggle")
  ui.onComposerEvent("emoji-search", { q = "kot" })
  ui.onComposerEvent("img-pick")
  local state = ui.viewState()
  assert(state.imgPathOpen == true and state.pickerOpen == false
    and state.emojiOpen == false, "obraz zamyka pozostale warstwy kompozera")
  assert(string.find(ui.renderPicker(), 'value=""', 1, true) == nil,
    "zamkniety panel emoji nie jest renderowany")

  ui.onComposerEvent("img-path", { text = "/tmp/synthetic-a.png" })
  assert(string.find(ui.renderComposerMeta(), 'value="/tmp/synthetic-a.png"', 1, true),
    "argument tabelaryczny zapisuje sciezke")
  ui.onComposerEvent("img-path", {})
  assert(string.find(ui.renderComposerMeta(), 'value=""', 1, true),
    "pusty argument tabelaryczny czysci sciezke")
  ui.onComposerEvent("img-path", "/tmp/synthetic-b.png")
  assert(string.find(ui.renderComposerMeta(), 'value="/tmp/synthetic-b.png"', 1, true),
    "argument tekstowy zapisuje sciezke")
  ui.onComposerEvent("img-path")
  assert(string.find(ui.renderComposerMeta(), 'value=""', 1, true),
    "brak argumentu czysci sciezke")

  ui.onComposerEvent("img-path", "/tmp/synthetic-final.png")
  ui.onComposerEvent("img-send")
  local call = lastCall(controller, "file")
  assert(call and call.value.contact == c
    and call.value.path == "/tmp/synthetic-final.png"
    and call.value.callback == "function",
    "img-send uruchamia przetwarzanie wskazanego pliku dla aktywnego kontaktu")
  ui.onComposerEvent("img-clipboard")
  call = lastCall(controller, "clipboard")
  assert(call and call.value.contact == c and call.value.callback == "function",
    "img-clipboard uruchamia ten sam pipeline dla schowka")

  ui.onComposerEvent("img-gray")
  assert(lastCall(controller, "gray").value.value == true,
    "gray=false przelacza podglad na skale szarosci")
  ui.onComposerEvent("img-gray")
  assert(lastCall(controller, "gray").value.value == false,
    "gray=true przelacza podglad na kolor")
  controller.preview = nil
  ui.onComposerEvent("img-gray")
  assert(lastCall(controller, "gray").value.value == true,
    "brak podgladu traktuje gray jako false")
  local grayCalls = callCount(controller, "gray")
  ui.setIosController(nil)
  ui.onComposerEvent("img-gray")
  ui.setIosController(controller)
  assert(callCount(controller, "gray") == grayCalls,
    "brak kontrolera nie wywoluje operacji gray")

  ui.onComposerEvent("img-caption")
  assert(lastCall(controller, "caption").value.value == "",
    "brak podpisu przekazuje pusty tekst")
  ui.onComposerEvent("img-caption", {})
  assert(lastCall(controller, "caption").value.value == "",
    "pusty argument podpisu przekazuje pusty tekst")
  ui.onComposerEvent("img-caption", { text = "Podpis testowy" })
  assert(lastCall(controller, "caption").value.value == "Podpis testowy",
    "podpis trafia do kontrolera podgladu")

  ui.onComposerEvent("img-send-preview")
  assert(callCount(controller, "send") == 1
    and callCount(controller, "finish") == 1
    and ui.viewState().imgPathOpen == false,
    "pomyslna wysylka podgladu konczy pipeline i zamyka sciezke")
  assert(string.find(ui.renderComposerMeta(), "arkszept-img-path-row", 1, true) == nil,
    "po wyslaniu znika wiersz sciezki")

  ui.onComposerEvent("img-pick")
  controller.sendMode = "reason"
  ui.onComposerEvent("img-send-preview")
  assert(ui.status.text == "Synthetic image rejection"
    and ui.viewState().imgPathOpen == true,
    "odmowa wysylki pokazuje powod i zachowuje podglad")
  controller.sendMode = "error"
  ui.onComposerEvent("img-send-preview")
  assert(ui.status.text == "Synthetic image transport error",
    "blad wysylki pokazuje komunikat kontrolera")

  ui.onComposerEvent("img-cancel")
  assert(lastCall(controller, "cancel").value == "user",
    "anulowanie podgladu przekazuje powod user")
  ui.onComposerEvent("img-pick")
  assert(lastCall(controller, "cancel").value == "close",
    "zamkniecie wiersza obrazu anuluje prace z powodem close")

  local cancels = callCount(controller, "cancel")
  ui.setIosController(nil)
  ui.onComposerEvent("img-cancel")
  assert(ui.cancelIosPreview() == false,
    "anulowanie bez kontrolera zwraca false")
  ui.setIosController(controller)
  assert(callCount(controller, "cancel") == cancels,
    "anulowanie bez kontrolera nie wywoluje atrap")

  local before = ui.viewState()
  ui.onComposerEvent("unknown-composer-event")
  local after = ui.viewState()
  assert(before.pickerOpen == after.pickerOpen
    and before.emojiOpen == after.emojiOpen
    and before.imgPathOpen == after.imgPathOpen
    and before.mcMode == after.mcMode,
    "nieznane zdarzenie nie zmienia stanu kompozera")
end

return function()
  local c = pairedWorld("Probealfa", "probealfy", "probealfie", 170)
  local other = pairedWorld("Probebeta", "probebety", "probebecie", 171)
  t_multicast_dispatch(c, other)
  t_emoji_dispatch(c)
  t_image_dispatch(c, other)
end
