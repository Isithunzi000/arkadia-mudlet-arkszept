-- Pokrycie behawioralne granic IoS: odmowy wejscia, wyniki i callbacki
-- kontrolera oraz wykrywalny fallback podgladu. Produkt zmienia stan przez
-- publiczne operacje UI i parowanie. Geyser oraz kontroler sa atrapa granicy
-- natywnej; asercje odczytuja wyniki, status i wywolania adaptera.

local stub = assert(loadfile("tests/lua/mudlet_stub.lua"))()
stub.install()
-- Preferencje globalne nie moga przenosic cooldownu miedzy plikami runnera.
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
  "ui", "host", "updater", "wiring" }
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

local wiring = loaded.wiring
local wire = loaded.wire
local logic = loaded.logic
local ui = loaded.ui
assert(type(ui.setPanelAdapter) == "function", "fixture: pelny modul UI")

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

local function pairedWorld(name, genitive, dative, peerByte, caps)
  for i = 1, 70 do wiring.stirEntropy("ios-boundary-" .. name .. "-" .. i) end
  local c = wiring.addContact(name, genitive, dative)
  local peer = mkPeer(peerByte, caps)
  local offer = assert(wire.parseFrame2(c.machine:clickPair().frame))
  peer.rxOffer(offer.pub, offer.caps)
  local accepted = peer.clickAccept()
  for _, line in ipairs(wire.armorPayload(accepted.frame, "AAB")) do
    assert(wiring.ingestIncomingLine(name, line, "szept"),
      "fixture: parowanie bez wyjatku")
  end
  assert(c.machine.state == "sparowany", "fixture: kontakt sparowany")
  assert(c.machine.peerCaps == caps, "fixture: zgodne mozliwosci rozmowcy")
  return c
end

local function newController()
  local controller = {
    calls = {}, fileResult = true, clipboardResult = true,
    preview = {}, sendResult = { ok = true },
  }
  local function record(self, name, value)
    self.calls[#self.calls + 1] = { name = name, value = value }
  end
  function controller:startFile(contact, path, callback)
    record(self, "file", { contact = contact, path = path, callback = callback })
    return self.fileResult, self.fileErr
  end
  function controller:startClipboard(contact, callback)
    record(self, "clipboard", { contact = contact, callback = callback })
    return self.clipboardResult, self.clipboardErr
  end
  function controller:setGray(value, callback)
    record(self, "gray", { value = value, callback = callback })
    return true
  end
  function controller:setCaption(value, callback)
    record(self, "caption", { value = value, callback = callback })
    return true
  end
  function controller:send()
    record(self, "send")
    return self.sendResult, self.sendErr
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

local function t_entry_guards(controller)
  assert(ui.activeContact == nil, "fixture: brak aktywnego kontaktu")
  ui.setIosController(nil)
  local result, err = ui.iosProcessFile("synthetic.png")
  assert(result == nil and err == "Przetwarzanie obrazów nie jest dostępne"
    and ui.status.text == err, "brak kontrolera ma jawny komunikat")

  ui.setIosController(controller)
  result, err = ui.iosProcessFile("synthetic.png")
  assert(result == nil and err == "Wybierz kontakt przed przygotowaniem obrazu",
    "kontroler nie zastepuje wyboru kontaktu")

  logic.iosCooldownStart()
  result, err = ui.iosClipboard()
  assert(result == nil and err == "Obraz można wysyłać co 120 s — odczekaj",
    "cooldown jest sprawdzany przed operacja natywna")
  assert(lastCall(controller, "clipboard") == nil,
    "cooldown nie uruchamia przetwarzania")
  stub.setClock(stub.state().config.clock + 121)

  local c = pairedWorld("Probegamma", "probegammy", "probegammie", 180, 2)
  ui.switchTo(c.name)
  ui.onEncryptCheckChange(c, false)
  result, err = ui.iosProcessFile("synthetic.png")
  assert(result == nil and string.find(err, "wymagają szyfrowania", 1, true),
    "jawne szepty blokuja obraz")
  ui.onEncryptCheckChange(c, true)

  local unpaired = wiring.addContact("Probedelta", "probedelty", "probedelcie")
  ui.switchTo(unpaired.name)
  result, err = ui.iosClipboard()
  assert(result == nil and err == "Obrazy wymagają sparowania kontaktu",
    "niesparowany kontakt nie uruchamia schowka")

  local noCaps = pairedWorld("Probeepsilon", "probeepsilony", "probeepsilonie", 181, 0)
  ui.switchTo(noCaps.name)
  result, err = ui.iosProcessFile("synthetic.png")
  assert(result == nil and err == "Rozmówca nie obsługuje obrazów",
    "brak bitu obrazu ma osobny komunikat")

  ui.switchTo(c.name)
  result, err = ui.iosProcessFile("synthetic-ok.png")
  local call = lastCall(controller, "file")
  assert(result == true and err == nil and call.value.contact == c
    and call.value.path == "synthetic-ok.png",
    "pelne wejscie uruchamia rzeczywista operacje kontrolera")

  local realLogic = _G.arkszept.logic
  local function withLogic(replacement)
    _G.arkszept.logic = replacement
    local started = ui.iosProcessFile("synthetic-logic-boundary.png")
    _G.arkszept.logic = realLogic
    assert(started == true, "opcjonalna zaleznosc logic nie blokuje IoS")
  end
  withLogic(nil)
  withLogic({})
  withLogic({ iosCooldownLeft = function() return nil end })
  return c
end

local function t_operation_results(controller)
  local call = lastCall(controller, "file")
  call.value.callback(nil, { message = "Synthetic file callback" })
  assert(ui.status.text == "Synthetic file callback",
    "callback pliku przekazuje komunikat bledu")
  call.value.callback(nil, "Synthetic file text")
  assert(ui.status.text == "Synthetic file text",
    "callback pliku akceptuje blad tekstowy")
  ui.onVoiceAutoplayChange(true)
  local before = ui.status.text
  call.value.callback(nil, nil)
  assert(ui.status.text == before, "pomyslny callback nie zmienia statusu")

  local results = {
    { err = { message = "Synthetic start object" }, expected = "Synthetic start object" },
    { err = "Synthetic start text", expected = "Synthetic start text" },
    { err = nil, expected = "Błąd obrazu" },
  }
  for _, case in ipairs(results) do
    controller.fileResult, controller.fileErr = false, case.err
    local result, err = ui.iosProcessFile("synthetic-rejected.png")
    assert(result == false and err == case.err and ui.status.text == case.expected,
      "odmowa startFile zachowuje wynik i pokazuje wlasciwy komunikat")
  end

  controller.fileResult = true
  local result = ui.iosClipboard()
  call = lastCall(controller, "clipboard")
  assert(result == true, "schowek przechodzi przez ten sam kontrakt")
  call.value.callback(nil, { message = "Synthetic clipboard callback" })
  assert(ui.status.text == "Synthetic clipboard callback",
    "callback schowka przekazuje komunikat")
  call.value.callback(nil, "Synthetic clipboard text")
  assert(ui.status.text == "Synthetic clipboard text",
    "callback schowka akceptuje tekst")
  ui.onVoiceAutoplayChange(true)
  local beforeClipboard = ui.status.text
  call.value.callback(nil, nil)
  assert(ui.status.text == beforeClipboard,
    "pomyslny callback schowka nie zmienia statusu")

  local clipboardResults = {
    { err = { message = "Synthetic clipboard object" }, expected = "Synthetic clipboard object" },
    { err = "Synthetic clipboard start", expected = "Synthetic clipboard start" },
    { err = nil, expected = "Błąd schowka" },
  }
  for _, case in ipairs(clipboardResults) do
    controller.clipboardResult, controller.clipboardErr = false, case.err
    result = ui.iosClipboard()
    assert(result == false and ui.status.text == case.expected,
      "odmowa schowka pokazuje wlasciwy komunikat")
  end

  ui.setIosController(nil)
  local gray, grayErr = ui.iosSetGray(true)
  local caption, captionErr = ui.iosSetCaption("x")
  assert(gray == nil and grayErr == "Brak kontrolera IoS",
    "gray bez kontrolera ma wynik negatywny")
  assert(caption == nil and captionErr.message == "Brak kontrolera IoS",
    "caption bez kontrolera ma wynik negatywny")
  assert(ui.cancelIosPreview() == false, "cancel bez kontrolera zwraca false")
  assert(ui.sendIosPreview() == nil, "wysylka bez kontrolera jest odrzucona")

  ui.setIosController(controller)
  controller.preview = nil
  local send, sendErr = ui.sendIosPreview()
  assert(send == nil and sendErr == "Brak podglądu IoS",
    "wysylka bez podgladu jest odrzucona")

  assert(ui.iosSetGray(true) == true, "gray przechodzi do kontrolera")
  call = lastCall(controller, "gray")
  assert(call.value.value == true, "gray normalizuje wartosc logiczna")
  call.value.callback(nil, { message = "Synthetic gray callback" })
  assert(ui.status.text == "Synthetic gray callback",
    "callback gray pokazuje blad")
  call.value.callback(nil, "Synthetic gray text")
  assert(ui.status.text == "Synthetic gray text", "callback gray akceptuje tekst")
  ui.onVoiceAutoplayChange(true)
  local beforeGray = ui.status.text
  call.value.callback(nil, nil)
  assert(ui.status.text == beforeGray, "pomyslny callback gray nie zmienia statusu")

  assert(ui.iosSetCaption("Synthetic caption") == true,
    "caption przechodzi do kontrolera")
  call = lastCall(controller, "caption")
  assert(call.value.value == "Synthetic caption", "caption zachowuje tekst")
  call.value.callback(nil, { message = "Synthetic caption callback" })
  assert(ui.status.text == "Synthetic caption callback",
    "callback caption pokazuje blad")
  call.value.callback(nil, "Synthetic caption text")
  assert(ui.status.text == "Synthetic caption text", "callback caption akceptuje tekst")
  ui.onVoiceAutoplayChange(true)
  local beforeCaption = ui.status.text
  call.value.callback(nil, nil)
  assert(ui.status.text == beforeCaption,
    "pomyslny callback caption nie zmienia statusu")

  controller.preview = {}
  controller.sendResult, controller.sendErr = nil, "Synthetic send text"
  send = ui.sendIosPreview()
  assert(send == nil and ui.status.text == "Synthetic send text",
    "tekstowy blad wysylki zachowuje komunikat")
  controller.sendResult, controller.sendErr = nil, nil
  send = ui.sendIosPreview()
  assert(send == nil and ui.status.text == "Nie udało się wysłać obrazu",
    "brak wyniku wysylki ma stabilny komunikat")

  controller.sendResult, controller.sendErr = { ok = true }, nil
  local finishes = callCount(controller, "finish")
  send = ui.sendIosPreview()
  assert(send.ok == true and callCount(controller, "finish") == finishes + 1,
    "pomyslna wysylka konczy podglad")
  assert(ui.cancelIosPreview() == true and lastCall(controller, "cancel").value == "user",
    "anulowanie przechodzi przez kontroler z powodem user")
end

local function t_image_label()
  local entry = { image = { width = 320, height = 200 } }
  _G.Geyser = nil
  ui.rewindImageLabels()
  assert(ui.showImageEntry(entry, "synthetic-no-geyser.png") == true,
    "brak powierzchni zachowuje wpis bez bledu dekodowania")

  local newMode = "error"
  local label = { name = "arkszeptImage", mode = "ok", showCalls = 0, hideCalls = 0 }
  function label:setBackgroundImage(path)
    self.lastPath = path
    if self.mode == "error" then error("synthetic image setter") end
    if self.mode == "false" then return false end
    if self.mode == "nil" then return nil end
    return true
  end
  function label:show()
    self.showCalls = self.showCalls + 1
    if self.mode == "show-error" then error("synthetic image show") end
  end
  function label:hide()
    self.hideCalls = self.hideCalls + 1
    if self.mode == "hide-error" then error("synthetic image hide") end
  end
  _G.Geyser = { Label = { new = function()
    if newMode == "error" then error("synthetic label constructor") end
    if newMode == "nil" then return nil end
    return label
  end } }

  assert(ui.showImageEntry(entry, "synthetic-constructor-error.png") == true,
    "wyjatek konstruktora labela nie odrzuca wpisu")
  newMode = "nil"
  assert(ui.showImageEntry(entry, "synthetic-constructor-nil.png") == true,
    "brak labela nie odrzuca wpisu")

  newMode = "ok"
  label.mode = "error"
  assert(ui.showImageEntry(entry, "synthetic-setter-error.png") == false,
    "wyjatek ustawienia tla jest wykrywalnym fallbackiem")
  label.mode = "false"
  assert(ui.showImageEntry(entry, "synthetic-setter-false.png") == false,
    "odmowa ustawienia tla jest wykrywalnym fallbackiem")

  label.mode = "nil"
  _G.getLabelSizeHint = nil
  assert(ui.showImageEntry(entry, "synthetic-no-size-hint.png") == true
    and ui.currentImagePath == "synthetic-no-size-hint.png",
    "brak API rozmiaru nie blokuje podgladu")
  assert(label.lastPath == "synthetic-no-size-hint.png" and label.showCalls == 1,
    "podglad uzywa wskazanej sciezki i pokazuje label")

  _G.getLabelSizeHint = function() return 320, 200 end
  assert(ui.showImageEntry({ image = { width = 320 } }, "synthetic-no-height.png") == true,
    "brak wysokosci pomija kontrole rozmiaru")
  assert(ui.showImageEntry({ image = { height = 200 } }, "synthetic-no-width.png") == true,
    "brak szerokosci pomija kontrole rozmiaru")
  assert(ui.showImageEntry({}, "synthetic-no-image-meta.png") == true,
    "brak metadanych pomija kontrole rozmiaru")

  local shown = label.showCalls
  _G.getLabelSizeHint = function() return 1, 1 end
  assert(ui.showImageEntry(entry, "synthetic-mismatch.png") == false
    and label.showCalls == shown, "niezgodny rozmiar wykrywa brak dekodera")

  newMode = "error"
  label.mode = "show-error"
  _G.getLabelSizeHint = function() return 320, 200 end
  assert(ui.showImageEntry(entry, "synthetic-show-error.png") == true
    and ui.currentImagePath == "synthetic-show-error.png",
    "istniejacy label jest uzyty ponownie, a blad show jest izolowany")

  label.mode = "ok"
  local show = label.show
  label.show = nil
  assert(ui.showImageEntry(entry, "synthetic-no-show.png") == true
    and ui.currentImagePath == "synthetic-no-show.png",
    "label bez operacji show zachowuje poprawny podglad")
  label.show = show
  ui.rewindImageLabels()
  assert(label.hideCalls == 1 and ui.currentImagePath == nil,
    "teardown ukrywa label i zwalnia sciezke")
  label.mode = "hide-error"
  assert(ui.rewindImageLabels() == nil and label.hideCalls == 2
    and ui.currentImagePath == nil, "teardown izoluje blad hide")

  local hide = label.hide
  label.hide = nil
  assert(ui.rewindImageLabels() == nil, "teardown akceptuje label bez hide")
  label.hide = hide
end

local function t_ios_cd_render()
  -- Pokrycie modelowe natywnej sciezki odliczania IoS (MP-PARITY-064..077):
  -- iosCdText (format m:ss, pusty tekst przy <= 0) oraz galaz cd
  -- kompozera w hoście — zamiast ikony etykieta imgcd z odliczaniem
  -- (norma: cdTxt zamiast ikony; natywnie weryfikowane --ui-batch-cd).
  assert(ui.iosCdText(nil) == "", "iosCdText nil = pusty tekst")
  assert(ui.iosCdText(-5) == "", "iosCdText ujemne = pusty tekst")
  assert(ui.iosCdText(0) == "", "iosCdText zero = pusty tekst")
  assert(ui.iosCdText(500) == "0:01", "iosCdText zaokragla w gore")
  assert(ui.iosCdText(60000) == "1:00", "iosCdText pelna minuta")
  assert(ui.iosCdText(65000) == "1:05", "iosCdText minuty i sekundy")
  local c = pairedWorld("Probetau", "probetau", "probetau", 182, 2)
  ui.switchTo(c.name)
  local host = loaded.host
  local realLeft = logic.iosCooldownLeft
  logic.iosCooldownLeft = function() return 65000 end
  host.open()
  host.repaint()
  logic.iosCooldownLeft = realLeft
  local saw = false
  for _, e in ipairs(stub.echoesOf("arkszeptPanel/comp/imgcd")) do
    if e == "1:05" then saw = true end
  end
  assert(saw, "etykieta imgcd dostaje tekst odliczania 1:05")
  local im = stub.state().widgets.byName["arkszeptPanel/comp/img"]
  local imcd = stub.state().widgets.byName["arkszeptPanel/comp/imgcd"]
  assert(im and im.visible == false, "ikona ukryta podczas odliczania")
  assert(imcd and imcd.visible == true, "etykieta cd widoczna")
end

return function()
  local controller = newController()
  t_entry_guards(controller)
  t_operation_results(controller)
  t_image_label()
  t_ios_cd_render()
end
