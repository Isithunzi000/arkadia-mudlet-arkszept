-- Pokrycie behawioralne wysylki multicastu z kompozera i warstw Escape.
-- Stan produktu zmieniaja publiczne operacje UI, wiring i logic. Asercje
-- wylacznie odczytuje stan, historie i render; nie ustawiaja danych produktu.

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
local logic = loaded.logic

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

local function pairedWorld(name, peerByte)
  for i = 1, 70 do wiring.stirEntropy("composer-multicast-" .. name .. "-" .. i) end
  local c = wiring.addContact(name, string.lower(name), string.lower(name))
  local peer = mkPeer(peerByte)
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

local function setComposer(text)
  _G.composerText = text
  ui.onComposerInput()
end

local function pick(name, checked)
  ui.onComposerEvent("mc-pick", { name = name, checked = checked })
end

local function t_picker_render_and_send(host, beta, gamma, unpaired)
  ui.switchTo(host.name)
  ui.onComposerEvent("do-toggle")
  assert(ui.viewState().pickerOpen, "fixture: picker otwarty")
  pick(gamma.name, true)
  pick(host.name, true)
  pick(beta.name, true)

  local html = ui.renderPicker()
  contains(html, 'data-event="mc-radio-picked" aria-checked="true"',
    "picker pokazuje aktywny tryb Wybrani")
  contains(html, "wybrano: 3 — sparowani", "picker liczy zaznaczonych odbiorcow")
  contains(html, 'data-name="' .. unpaired.name .. '" disabled',
    "niesparowany odbiorca jest nieaktywny")
  contains(ui.renderDoBtn(), "Odbiorcy: Mcprobealfa, Mcprobebeta +1",
    "przycisk odbiorcow sortuje nazwy i pokazuje liczbe ukrytych")

  local before = #host.history
  setComposer("Synthetic multicast composer")
  assert(ui.sendText() == "Synthetic multicast composer",
    "kompozer zwraca wyslany tekst multicastu")
  assert(#host.history == before + 1,
    "kompozer tworzy jeden wpis grupowy")
  local entry = host.history[#host.history]
  assert(entry.dir == "out" and entry.text == "Synthetic multicast composer"
    and entry.recipients and #entry.recipients == 3,
    "wpis grupowy zawiera wszystkie trzy nogi")
  local expected = { host.name, beta.name, gamma.name }
  for i, name in ipairs(expected) do
    assert(entry.recipients[i].name == name,
      "nogi multicastu maja deterministyczna kolejnosc")
    assert(entry.recipients[i].status == "wyslano",
      "szyfrowana noga ma wynik natychmiast po transporcie")
  end
  assert(entry.status == "wyslano",
    "pelny multicast jest wyslany bez oczekiwania na echo")
  local state = ui.viewState()
  assert(state.mcMode == "picked" and state.pickerOpen
    and state.mcPicked[host.name] and state.mcPicked[beta.name]
    and state.mcPicked[gamma.name],
    "reczna wysylka zachowuje picker i zaznaczenie")
  contains(ui.renderComposerMeta(), "linie: 1/2",
    "wysylka czysci pole kompozera")
end

local function t_empty_and_telepathy(host, beta)
  ui.resetMcState()
  ui.switchTo(host.name)
  ui.onComposerEvent("do-toggle")
  ui.onComposerEvent("mc-radio-picked")
  contains(ui.renderDoBtn(), "Odbiorcy: " .. host.name,
    "pusty Wybrani pokazuje biezacy kontakt")

  local before = #host.history
  setComposer("Synthetic empty multicast")
  assert(ui.sendText() == "Synthetic empty multicast",
    "pusty multicast przechodzi przez te sama sciezke kompozera")
  assert(#host.history == before,
    "pusty multicast nie dodaje wpisu do historii")
  contains(ui.status.text, "Zaznacz co najmniej jednego odbiorcę",
    "pusty multicast pokazuje jawny powod odmowy")

  pick(beta.name, true)
  contains(ui.renderDoBtn(), "Odbiorcy: " .. beta.name,
    "jeden wybrany odbiorca ma pelna etykiete")
  ui.toggleBearerMenu()
  ui.onBearerPick("telepatia")
  setComposer("Synthetic telepathy composer")
  assert(ui.sendText() == "Synthetic telepathy composer",
    "telepatia wysyla tekst z kompozera")
  local entry = host.history[#host.history]
  assert(entry and entry.text == "Synthetic telepathy composer"
    and entry.recipients == nil,
    "telepatia zostaje przy wysylce jeden-do-jednego")
  ui.onBearerPick("szept")
  _G.composerText = nil
  ui.onComposerInput()
end

local function closeWithEscape(layer)
  local stopped = 0
  local handled = ui.onRootKeydown({ key = "Escape", ["repeat"] = false,
    stopPropagation = function() stopped = stopped + 1 end })
  assert(handled == true and stopped == 1,
    "Escape zamyka i zatrzymuje warstwe " .. layer)
  assert(ui.viewState()[layer] == false,
    "Escape zamyka warstwe " .. layer)
end

local function t_escape_layers(host)
  ui.switchTo(host.name)
  ui.resetMcState()
  ui.onComposerEvent("do-toggle")
  local repeated = ui.onRootKeydown({ key = "Escape", ["repeat"] = true })
  assert(repeated == nil and ui.viewState().pickerOpen,
    "powtorzony Escape nie zmienia warstwy")
  closeWithEscape("pickerOpen")

  ui.onComposerEvent("emoji-toggle")
  closeWithEscape("emojiOpen")
  assert(ui.viewState().mcMode == "current",
    "zamkniecie emoji nie zmienia wyboru odbiorcow")

  ui.toggleBearerMenu()
  closeWithEscape("bearerMenuOpen")
  ui.openTtlView()
  closeWithEscape("ttlMenuOpen")
  ui.toggleMenu()
  closeWithEscape("menuOpen")
  ui.toggleMenu()
  assert(ui.viewState().menuOpen == true, "menu otwarte dla testu zamykania")
  ui.toggleMenu()
  assert(ui.viewState().menuOpen == false,
    "zamkniecie otwartego menu przyciskiem nie przechodzi przez guard formy")

  local handled = ui.onRootKeydown({ key = "A", ["repeat"] = false })
  assert(handled == false, "zwykly klawisz nie jest konsumowany przez Escape")
end

local function t_plain_leg_success(host)
  local plain = pairedWorld("Mcprobeplainok", 184)
  plain.encryptOut = false
  local result = logic.sendMulticast(host, "Synthetic plain multicast", { plain.name })
  assert(result.ok and result.entry.status == "wyslano",
    "jawna noga konczy caly multicast jako wyslano")
  assert(#result.entry.recipients == 1
    and result.entry.recipients[1].status == "wyslano"
    and result.entry.recipients[1].plain == true,
    "jawna noga zapisuje lokalny transport i znacznik plain")
  assert(ui.status.text == "", "pelny sukces czysci pasek statusu")
  local sent = stub.state().sends[#stub.state().sends]
  assert(sent.cmd == "szepnij mcprobeplainok Synthetic plain multicast"
    and sent.show == false,
    "jawna noga wysyla tekst przez gre bez wlasnego echa")
end

local function t_mixed_leg_outcomes(host, unpaired)
  local plainMissing = pairedWorld("Mcprobeplainbad", 185)
  plainMissing.encryptOut = false
  plainMissing.dative = ""
  local plainOk = pairedWorld("Mcprobeplainmix", 186)
  plainOk.encryptOut = false
  local encryptedMissing = pairedWorld("Mcprobegatebad", 187)
  encryptedMissing.dative = ""

  local result = logic.sendMulticast(host, "Synthetic mixed multicast", {
    plainMissing.name, plainOk.name, encryptedMissing.name, unpaired.name,
  })
  assert(not result.ok and #result.skipped == 1
    and result.skipped[1].reason == "niesparowany",
    "mieszany multicast zwraca jednego pominietego odbiorce")
  local legs = result.entry.recipients
  assert(not result.ok and legs[1].status == "nie-wyslano" and legs[1].reason
    and legs[2].status == "wyslano" and legs[2].plain == true
    and legs[3].status == "nie-wyslano" and legs[3].reason == "zła forma",
    "kazda noga zachowuje wlasny wynik i powod")
  assert(result.entry.status == "wyslano-czesciowo",
    "mieszane nogi daja wynik czesciowy calego wpisu")
  contains(ui.status.text, "Pominięto:",
    "status zbiorczy zawiera pominietych odbiorcow")
  contains(ui.status.text, "Nie wysłano do ",
    "status zbiorczy zawiera bledne nogi")
end

local function t_encrypted_seal_failure(host)
  local bad = pairedWorld("Mcprobesealbad", 190)
  local plain = pairedWorld("Mcprobesealnext", 191)
  plain.encryptOut = false
  local originalSeal = bad.machine.session.seal
  bad.machine.session.seal = function()
    return { ok = false, reason = "synthetic-seal" }
  end
  local ok, result = pcall(logic.sendMulticast, host, "Synthetic seal failure", {
    bad.name, plain.name,
  })
  bad.machine.session.seal = originalSeal
  assert(ok, result)
  local legs = result.entry.recipients
  assert(not result.ok and result.entry.status == "wyslano-czesciowo"
    and legs[1].status == "nie-wyslano"
    and legs[1].reason == "synthetic-seal"
    and legs[2].status == "wyslano" and legs[2].plain == true,
    "blad seal konczy tylko swoja noge i kontynuuje multicast")
  contains(ui.status.text, "Nie wysłano do ",
    "blad seal trafia do zbiorczego komunikatu")
  contains(ui.status.text, "synthetic-seal",
    "zbiorczy komunikat zachowuje powod bledu seal")
  local sent = stub.state().sends[#stub.state().sends]
  assert(sent.cmd == "szepnij mcprobesealnext Synthetic seal failure",
    "po bledzie seal transport przechodzi do kolejnej nogi")
end

local function t_invalid_utf8_leg(host)
  local contact = pairedWorld("Mcprobeutfbad", 188)
  local sendsBefore = #stub.state().sends
  local result = logic.sendMulticast(host, "Synthetic invalid UTF-8: \255", { contact.name })
  assert(not result.ok and result.entry.status == "nie-wyslano",
    "blad UTF-8 konczy noge i wpis jako nie-wyslano")
  assert(result.entry.recipients[1].status == "nie-wyslano"
    and result.entry.recipients[1].reason == "Błąd kodowania UTF-8",
    "blad UTF-8 ma jawny powod przed szyfrowaniem")
  assert(#stub.state().sends == sendsBefore,
    "blad UTF-8 nie uruchamia transportu")
  contains(ui.status.text, "Błąd kodowania UTF-8",
    "status zbiorczy pokazuje blad UTF-8")
end

local function assertAsyncFailureAggregated(result, plain, text, reason, label)
  local legs = result.entry.recipients
  assert(result.entry.status == "wyslano-czesciowo"
    and legs[1].status == "nie-wyslano" and legs[1].reason == reason
    and legs[2].status == "wyslano" and legs[2].plain == true,
    label .. " konczy tylko swoja noge i kontynuuje multicast")
  contains(ui.status.text, "Nie wysłano do ",
    label .. " trafia do zbiorczego komunikatu")
  contains(ui.status.text, reason,
    label .. " zachowuje powod w zbiorczym komunikacie")
  local sent = stub.state().sends[#stub.state().sends]
  assert(sent.cmd == "szepnij " .. string.lower(plain.name) .. " " .. text,
    label .. " nie blokuje transportu kolejnej nogi")
end

local function t_encrypted_transport_failure(host)
  local bad = pairedWorld("Mcprobetransportbad", 192)
  local plain = pairedWorld("Mcprobetransportnext", 193)
  plain.encryptOut = false
  local transport = loaded.transport
  local originalSend = transport.sendFrameLines
  transport.sendFrameLines = function()
    return { ok = false, status = "nie-wyslano", sentLines = 0,
      totalLines = 1, reason = "synthetic-transport" }
  end
  local text = "Synthetic transport failure"
  local ok, result = pcall(logic.sendMulticast, host, text, { bad.name, plain.name })
  transport.sendFrameLines = originalSend
  assert(ok, result)
  assert(not result.ok, "odrzucenie transportu jest wynikiem calej operacji")
  assertAsyncFailureAggregated(result, plain, text,
    "synthetic-transport", "blad transportu")
end

local function t_encrypted_timeout_neutral(host)
  local bad = pairedWorld("Mcprobetimeoutbad", 194)
  local plain = pairedWorld("Mcprobetimeoutnext", 195)
  plain.encryptOut = false
  local text = "Synthetic timeout success"
  local result = logic.sendMulticast(host, text, { bad.name, plain.name })
  assert(result.ok and result.entry.status == "wyslano"
    and result.entry.recipients[1].status == "wyslano"
    and result.entry.recipients[2].status == "wyslano",
    "obie nogi maja wynik przed jakimkolwiek echem")
  local sent = stub.state().sends[#stub.state().sends]
  assert(sent.cmd == "szepnij " .. string.lower(plain.name) .. " " .. text,
    "kolejna noga nie czeka na timeout poprzedniej")
  local timer = table.remove(stub.state().widgets.timers)
  assert(timer, "fixture: szyfrowana noga rejestruje timeout korelacji")
  timer.fn()
  assert(result.entry.status == "wyslano"
    and result.entry.recipients[1].status == "wyslano"
    and result.entry.recipients[1].reason == nil,
    "timeout nie zmienia wyniku ani powodu nogi")
  assert(ui.status.text == "", "timeout nie tworzy komunikatu bledu")
end

local function t_encrypted_game_error_failure(host)
  local bad = pairedWorld("Mcprobegamebad", 196)
  local plain = pairedWorld("Mcprobegamenext", 197)
  plain.encryptOut = false
  logic.sendErrors.clear()
  local text = "Synthetic game error failure"
  local result = logic.sendMulticast(host, text, { bad.name, plain.name })
  assert(result.ok, "pozny blad nie cofa pierwotnego zwrotu operacji")
  assert(logic.handleSendError("offline", "szept") == true,
    "fixture: blad gry zostal przypisany do szyfrowanej nogi")
  assertAsyncFailureAggregated(result, plain, text, "offline", "blad gry")
end

return function(only)
  assert(only == nil or only == "transport" or only == "timeout"
    or only == "gameerror", "nieznany filtr scenariusza multicastu")
  local host = pairedWorld("Mcprobealfa", 181)
  local beta = pairedWorld("Mcprobebeta", 182)
  local gamma = pairedWorld("Mcprobegamma", 183)
  local unpaired = wiring.addContact("Mcprobeomega", "mcprobeomega", "mcprobeomega")
  assert(unpaired.machine.state ~= "sparowany", "fixture: kontakt niesparowany")
  if not only then
    t_picker_render_and_send(host, beta, gamma, unpaired)
    t_empty_and_telepathy(host, beta)
    t_escape_layers(host)
    t_plain_leg_success(host)
    t_mixed_leg_outcomes(host, unpaired)
    t_encrypted_seal_failure(host)
  end
  if not only or only == "transport" then t_encrypted_transport_failure(host) end
  if not only or only == "timeout" then t_encrypted_timeout_neutral(host) end
  if not only or only == "gameerror" then t_encrypted_game_error_failure(host) end
  if not only then t_invalid_utf8_leg(host) end
end
