-- Pokrycie behawioralne warstw widoku: SAS, formularze, Escape, TTL,
-- zdalne usuwanie, status multicastu i bramka bindu glosowego.
-- Stan produktu zmieniaja publiczne operacje UI, wiring i logic.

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
  loaded[name] = m
  _G.arkszept[name] = m
end

local ui = loaded.ui
local wire = loaded.wire
local wiring = loaded.wiring

local function contains(text, needle, message)
  assert(string.find(text, needle, 1, true) ~= nil,
    message .. ": " .. tostring(text))
end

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

local function pairedWorld()
  local name = "Widokprobe"
  for i = 1, 70 do wiring.stirEntropy("view-layer-" .. i) end
  local c = wiring.addContact(name, "widokprobe", "widokprobe")
  local peer = mkPeer(113)
  local our = c.machine:clickPair()
  local offer = assert(wire.parseFrame2(our.frame))
  peer.rxOffer(offer.pub, offer.caps)
  local accepted = peer.clickAccept()
  for _, line in ipairs(wire.armorPayload(accepted.frame, "AAB")) do
    assert(wiring.ingestIncomingLine(name, line, "szept"),
      "fixture: parowanie bez wyjatku")
  end
  assert(c.machine.state == "sparowany", "fixture: kontakt sparowany")
  return c
end

local function discardAndRunDeferred()
  local deferred = ui.guardAction()
  assert(type(deferred) == "function", "guard zachowuje odlozona akcje")
  ui.discardInlineChanges()
  ui.cancelInline()
  deferred()
end

local function t_sas_view(c)
  ui.switchTo(c.name)
  ui.openSasView(c)
  local html = ui.renderSasView(c)
  contains(html, wire.sasFromFp8(c.machine.fp8),
    "widok SAS formatuje rzeczywisty odcisk maszyny")
  contains(html, "Porównaj kod z rozmówcą", "SAS ma podpis przed weryfikacja")
  ui.confirmSas(c)
  contains(ui.renderSasView(c), "Kod bezpieczeństwa zweryfikowany.",
    "SAS ma podpis po weryfikacji")
  contains(ui.renderSasView(nil), "........",
    "SAS bez kontaktu ma bezpieczny pusty odcisk")
  ui.closeSasView()
  assert(ui.viewState().sasViewOpen == false, "widok SAS mozna zamknac")
end

local function t_inline_layout_and_deferred(c)
  ui.switchTo(c.name)
  ui.setInlineMode("edit")
  ui.setInlineValues("edit", { genitive = c.genitive, dative = c.dative })
  contains(ui.renderHistory(c), 'data-mode="edit"',
    "historia renderuje pelny formularz edycji")
  ui.setInlineValues("edit", { genitive = "zmienione", dative = c.dative })
  ui.setInlineMode("add")
  assert(ui.guardActive() and ui.viewState().inlineMode == "edit",
    "brudna edycja blokuje zmiane formularza")
  discardAndRunDeferred()
  assert(ui.viewState().inlineMode == "add",
    "odrzucenie wykonuje odlozona zmiane formularza")
  ui.cancelInline()

  ui.applyLayout()
  assert(ui.dataset.layout == "single" and ui.dataset.compact == true,
    "domyslny pomiar stosuje uklad pojedynczy i kompaktowy")

  ui.setInlineMode("add")
  ui.setInlineValues("add", { name = "Unsaved" })
  assert(ui.onRootKeydown({ key = "Escape", ["repeat"] = false }) == true,
    "Escape obsluguje brudny formularz")
  assert(ui.guardActive(), "Escape pokazuje guard dla brudnego formularza")
  discardAndRunDeferred()
  assert(ui.viewState().inlineMode == nil,
    "odrzucenie zamyka formularz przed odlozona akcja Escape")
end

local function t_shield_guard(c)
  ui.switchTo(c.name)
  ui.closeSasView()
  ui.setInlineMode("add")
  ui.setInlineValues("add", { name = "Unsaved" })
  ui.onShieldClick(c)
  assert(ui.guardActive() and not ui.sasViewOpen(),
    "brudny formularz blokuje otwarcie SAS")
  discardAndRunDeferred()
  assert(ui.sasViewOpen(), "odrzucenie wykonuje odlozone otwarcie SAS")
  ui.onShieldClick(c)
  assert(not ui.sasViewOpen(), "ponowna tarcza zamyka SAS")
end

local function t_timed_delete(c)
  ui.switchTo(c.name)
  ui.onTtlPresetClick(c, "30")
  _G.composerText = "Synthetic timed view"
  ui.onComposerInput()
  assert(ui.sendText() == "Synthetic timed view", "fixture: wyslano tekst TTL")
  local index = #c.history
  local entry = c.history[index]
  assert(entry and entry.dir == "out" and entry.counter and entry.expiresAt,
    "fixture: wpis wychodzacy ma licznik ramki i wygasanie")
  contains(ui.renderHistory(c), "zniknie za",
    "historia renderuje odliczanie dla wpisu TTL")
  ui.onHistoryEvent(c, "msg-del", index)
  contains(ui.renderHistory(c), 'data-event="del-remote"',
    "aktywna szyfrowana sesja umozliwia zdalne usuniecie")
  ui.onHistoryEvent(c, "del-cancel", index)
  assert(ui.viewState().delConfirmEntry == nil,
    "anulowanie zamyka potwierdzenie usuniecia")
  ui.onTtlPresetClick(c, "0")
  _G.composerText = nil
  ui.onComposerInput()
end

local function t_multicast_status()
  local entry = {
    mcExpanded = false,
    recipients = {
      { name = "SyntheticA", status = "wyslano" },
      { name = "SyntheticB", status = "pending" },
      { name = "SyntheticC", status = "nie-wyslano", reason = "synthetic reason" },
      { name = "SyntheticD", status = "wyslano-czesciowo", reason = "partial reason" },
    },
  }
  local html = ui.buildMcStatus(nil, entry, 1)
  contains(html, "✓ wysłano: SyntheticA", "status zbiera wyslane nogi")
  contains(html, "⏳ SyntheticB", "status zbiera oczekujace nogi")
  contains(html, "✗ SyntheticC", "status zbiera niewyslane nogi")
  assert(string.find(html, "✗ SyntheticD", 1, true) == nil,
    "zwiniety agregat nie wypisuje nog czesciowych jako osobnej listy")
  assert(string.find(html, "synthetic reason", 1, true) == nil,
    "zwiniety status nie rozwija powodow")
  entry.mcExpanded = true
  entry.recipients[1].deleted = true
  entry.recipients[1].plain = true
  html = ui.buildMcStatus(nil, entry, 2)
  contains(html, "— wysłano żądanie usunięcia", "rozwiniecie pokazuje wynik DELETE")
  contains(html, "(jawnie)", "rozwiniecie oznacza jawna noge")
  contains(html, "synthetic reason", "rozwiniecie pokazuje powod niepowodzenia")
  contains(html, "✗ SyntheticD — partial reason",
    "rozwiniecie pokazuje czesciowy wynik i jego powod")
end

local function t_voice_bind_gate()
  local controller = wiring.vosController
  ui.setVosController(nil)
  local result, err = ui.voiceBindToggle()
  assert(result == nil and err == "Nagrywanie głosowe nie jest dostępne",
    "bind glosowy uzywa wspolnej bramki dostepnosci")
  assert(ui.status.text == err, "bramka bindu ustawia status")
  ui.setVosController(controller)
end

local function t_unpair_action_and_unknown(c)
  ui.switchTo(c.name)
  ui.openSasView(c)
  local logicAdapter = _G.arkszept.logic
  _G.arkszept.logic = nil
  assert(ui.onAction(c, "unpair") == nil,
    "rozparowanie bez adaptera logiki zwraca nil")
  assert(ui.sasViewOpen(),
    "brak adaptera logiki nie zamyka widoku SAS")
  _G.arkszept.logic = logicAdapter

  assert(ui.onAction(nil, "unpair") == nil,
    "rozparowanie bez kontaktu jest odrzucone")
  assert(ui.sasViewOpen(),
    "odmowa rozparowania nie zamyka widoku SAS")

  local status = ui.status.text
  assert(ui.onAction(c, "synthetic-unknown-action") == nil,
    "nieznana akcja panelu zwraca nil")
  assert(ui.sasViewOpen() and c.machine.state == "sparowany"
    and ui.status.text == status,
    "nieznana akcja panelu nie zmienia widoku, parowania ani statusu")

  local result = ui.onAction(c, "unpair")
  assert(result, "udane rozparowanie zwraca ramke produktu")
  assert(not ui.sasViewOpen(), "udane rozparowanie zamyka widok SAS")
  assert(c.machine.state == "niesparowany",
    "udane rozparowanie kasuje aktywna sesje przez produkt")
end

return function()
  local c = pairedWorld()
  t_sas_view(c)
  t_inline_layout_and_deferred(c)
  t_shield_guard(c)
  t_timed_delete(c)
  t_multicast_status()
  t_voice_bind_gate()
  t_unpair_action_and_unknown(c)
end
