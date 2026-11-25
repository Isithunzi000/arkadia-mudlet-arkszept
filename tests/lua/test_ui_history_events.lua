-- Pokrycie behawioralne zdarzen historii: TTL, reakcje, usuwanie 1:1
-- i zdalne usuwanie nog multicastu. Wpisy oraz ich metadane powstaja
-- wylacznie przez produkt; asercje odczytuja stan, historie i render.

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
loaded.transport.init()

local function contains(text, needle, message)
  assert(string.find(text, needle, 1, true) ~= nil,
    message .. ": " .. tostring(text))
end

local function notContains(text, needle, message)
  assert(string.find(text, needle, 1, true) == nil,
    message .. ": " .. tostring(text))
end

local function withEmojiTable(replacement, callback)
  local previous = wire.REACTION_EMOJIS
  wire.REACTION_EMOJIS = replacement
  local ok, result = pcall(callback)
  wire.REACTION_EMOJIS = previous
  assert(ok, "kontrolowana podmiana emoji nie moze wyrzucac wyjatku: "
    .. tostring(result))
  assert(wire.REACTION_EMOJIS == previous, "fixture: tabela emoji przywrocona")
  return result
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

local function hasEntry(c, wanted)
  for _, entry in ipairs(c.history) do
    if entry == wanted then return true end
  end
  return false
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
    caps = 18,
  }
end

local function feed(name, lines)
  for _, line in ipairs(lines) do
    assert(wiring.ingestIncomingLine(name, line, "szept"),
      "fixture: odbior ramki bez wyjatku")
  end
end

local function pairedWorld(name, peerByte)
  for i = 1, 70 do wiring.stirEntropy("history-events-" .. name .. "-" .. i) end
  local c = wiring.addContact(name, string.lower(name), string.lower(name))
  local peer = mkPeer(peerByte)
  local our = c.machine:clickPair()
  local offer = assert(wire.parseFrame2(our.frame))
  peer.rxOffer(offer.pub, offer.caps)
  local accepted = peer.clickAccept()
  feed(name, wire.armorPayload(accepted.frame, "AAB"))
  assert(c.machine.state == "sparowany", "fixture: kontakt sparowany")
  return c, peer
end

local function lastSendArmor()
  local sends = stub.state().sends
  assert(#sends > 0, "fixture: produkt wyslal ramke")
  local armor = string.match(sends[#sends].cmd, "^szepnij %S+ (.+)$")
  assert(armor, "fixture: ostatnia komenda jest szeptem")
  return armor
end

local function echoLast(c)
  local trigger = stub.feedLine("Szepczesz do " .. c.dative .. ": " .. lastSendArmor())
  assert(trigger == "ECHO", "fixture: linia echa trafia do triggera")
end

local function sendOwn(c, text)
  ui.switchTo(c.name)
  _G.composerText = text
  ui.onComposerInput()
  assert(ui.sendText() == text, "fixture: kompozer wyslal " .. text)
  local entry = c.history[#c.history]
  assert(entry and entry.dir == "out" and entry.text == text
    and (entry.counter ~= nil or entry.recipients ~= nil),
    "fixture: wpis wlasny powstal przez produkt")
  return entry, #c.history
end

local function t_timed_reveal_and_reaction(c, peer)
  ui.switchTo(c.name)
  local sealed = peer.session.seal(wire.buildTextTimedInner(30,
    "Synthetic incoming timed history"))
  assert(sealed.ok, "fixture: przychodzaca ramka TTL zaszyfrowana")
  feed(c.name, wire.armorPayload(sealed.frame, wire.msgIdFromCounter(0)))
  local index = #c.history
  local entry = c.history[index]
  assert(entry and entry.dir == "in" and entry.ttlSec == 30
    and entry.counter == 0 and entry.expiresAt == nil,
    "fixture: przychodzacy TTL czeka na odczytanie")
  local html = ui.renderHistory(c)
  contains(html, "Znikająca wiadomość — kliknij, aby odczytać",
    "ukryty TTL ma placeholder")
  notContains(html, "Synthetic incoming timed history",
    "ukryty TTL nie renderuje tresci")
  notContains(html, 'data-event="react-toggle"',
    "ukryty TTL nie udostepnia reakcji")

  ui.onHistoryEvent(c, "msg-reveal", index)
  assert(entry.revealed == true and entry.expiresAt ~= nil,
    "msg-reveal odsłania tresc i uruchamia odliczanie")
  html = ui.renderHistory(c)
  contains(html, "Synthetic incoming timed history",
    "odsłoniety TTL renderuje tresc")
  contains(html, "zniknie za", "odsłoniety TTL renderuje odliczanie")
  contains(html, 'data-event="react-toggle"',
    "odsłoniety TTL z biezacej sesji przyjmuje reakcje")
  notContains(html, 'class="arkszept-reactions"',
    "wpis bez reakcji nie renderuje pustego rzedu reakcji")

  ui.onHistoryEvent(c, "react-toggle", index)
  assert(ui.viewState().reactPickerFor == entry,
    "react-toggle otwiera picker dla wskazanego wpisu")
  contains(ui.renderHistory(c), 'data-event="react-pick"',
    "otwarty picker renderuje wybor emoji")
  ui.onHistoryEvent(c, "react-toggle", index)
  assert(ui.viewState().reactPickerFor == nil,
    "powtorny react-toggle zamyka picker")

  local sendsBefore = #stub.state().sends
  ui.onHistoryEvent(c, "react-toggle", index)
  ui.onHistoryEvent(c, "react-pick", index, { emoji = "2" })
  assert(ui.viewState().reactPickerFor == nil,
    "react-pick zamyka picker")
  assert(#stub.state().sends == sendsBefore + 1,
    "react-pick wysyla rzeczywista ramke reakcji")
  assert(entry.reactions and #entry.reactions == 1
    and entry.reactions[1].emoji == 2 and entry.reactions[1].from == "ja",
    "react-pick zapisuje lokalna reakcje na wpisie")
  contains(ui.renderHistory(c), (wire.REACTION_EMOJIS[3] or "?") .. " ja",
    "historia renderuje dodana reakcje")
  echoLast(c)
  return entry, index
end

local function t_missing_emoji_table(c, entry, index)
  ui.switchTo(c.name)
  local html = withEmojiTable(nil, function() return ui.renderHistory(c) end)
  contains(html, 'class="arkszept-reactions"',
    "brak tabeli emoji nie usuwa rzedu istniejacych reakcji")
  contains(html, "? ja",
    "brak tabeli emoji renderuje znak zastepczy istniejacej reakcji")

  ui.onHistoryEvent(c, "react-toggle", index)
  assert(ui.viewState().reactPickerFor == entry,
    "fixture: produkt otwiera picker przed degradacja emoji")
  html = withEmojiTable(nil, function() return ui.renderHistory(c) end)
  contains(html, 'class="arkszept-react-row"',
    "brak tabeli emoji zachowuje rzad pickera")
  notContains(html, 'data-event="react-pick"',
    "brak tabeli emoji nie moze tworzyc falszywych przyciskow reakcji")
  ui.onHistoryEvent(c, "react-toggle", index)
  assert(ui.viewState().reactPickerFor == nil,
    "picker po kontrolowanej degradacji zamyka sie produktowo")
end

local function t_history_without_clock(c, entry)
  local ok, empty = pcall(ui.renderHistory, { history = {} })
  assert(ok and empty == "",
    "kontakt bez maszyny renderuje pusta historie bez wyjatku: " .. tostring(empty))
  assert(entry.expiresAt ~= nil, "fixture: produkt uruchomil odliczanie TTL")

  local seconds = math.max(0, math.ceil(entry.expiresAt / 1000))
  local expected = math.floor(seconds / 60) .. ":"
    .. string.format("%02d", seconds % 60)
  for _, html in ipairs({
    withLogic(nil, function() return ui.renderHistory(c) end),
    withLogic({}, function() return ui.renderHistory(c) end),
  }) do
    contains(html, "zniknie za " .. expected,
      "bez zegara logiki odliczanie TTL uzywa zera jako chwili biezacej")
  end
end

local function t_generated_media_and_channel(c)
  ui.switchTo(c.name)
  ui.onBearerPick("telepatia")
  local telepathy = sendOwn(c, "Synthetic telepathy history")
  assert(telepathy.bearer == "telepatia",
    "fixture: nośnik telepatii pochodzi z rzeczywistej operacji UI")
  local html = ui.renderHistory(c)
  contains(html, 'title="Nośnik: telepatia"',
    "historia oznacza nośnik telepatii")
  contains(html, "telepatia</span>",
    "historia renderuje tekst i ikone telepatii")
  ui.onBearerPick("szept")

  local result = logic.sendImage(c, { format = 1, width = 10, height = 12,
    caption = "", bytes = { 1, 2, 3, 4, 5 } })
  assert(result.ok and result.entry and result.entry.image,
    "fixture: obraz powstal przez rzeczywista operacje sendImage")
  assert(c.history[#c.history] == result.entry,
    "fixture: obraz jest ostatnim wpisem produktu")
  contains(ui.renderHistory(c), "arkszept-msg-image",
    "historia nadaje dymkowi obrazu wlasciwa klase")

  assert(result.entry.counter ~= nil and result.entry.epoch == nil,
    "fixture: obraz bez TTL ma licznik, ale nie ma epoki")
  ui.onHistoryEvent(c, "msg-del", #c.history)
  html = ui.renderHistory(c)
  contains(html, 'data-event="del-local"',
    "obraz bez epoki zachowuje usuwanie lokalne")
  notContains(html, 'data-event="del-remote"',
    "obraz bez epoki nie oferuje zdalnego usuwania")
  ui.onHistoryEvent(c, "del-cancel", #c.history)
  assert(ui.viewState().delConfirmEntry == nil,
    "anulowanie zamyka potwierdzenie obrazu bez epoki")
end

local function t_local_delete(c)
  local entry, index = sendOwn(c, "Synthetic local")
  local before = #c.history
  ui.onHistoryEvent(c, "msg-del", index)
  assert(ui.viewState().delConfirmEntry == entry,
    "msg-del otwiera potwierdzenie dla wskazanego wpisu")
  contains(ui.renderHistory(c), 'data-event="del-local"',
    "potwierdzenie oferuje usuniecie lokalne")
  ui.onHistoryEvent(c, "del-cancel", index)
  assert(ui.viewState().delConfirmEntry == nil and hasEntry(c, entry),
    "del-cancel zamyka potwierdzenie bez usuniecia")

  ui.onHistoryEvent(c, "msg-del", index)
  ui.onHistoryEvent(c, "del-local", index)
  assert(ui.viewState().delConfirmEntry == nil and not hasEntry(c, entry),
    "del-local usuwa dokladnie wskazany wpis")
  assert(#c.history == before - 1, "del-local zmniejsza historie o jeden wpis")
end

local function t_remote_delete(c)
  local entry, index = sendOwn(c, "Synthetic remote")
  echoLast(c)
  assert(entry.status == "delivered", "fixture: wpis do DELETE dostarczony")
  ui.onHistoryEvent(c, "msg-del", index)
  contains(ui.renderHistory(c), 'data-event="del-remote"',
    "potwierdzenie oferuje zdalne usuniecie 1:1")
  ui.onHistoryEvent(c, "del-remote", index)
  assert(ui.viewState().delConfirmEntry == nil and not hasEntry(c, entry),
    "del-remote uruchamia DELETE i usuwa lokalny wpis po transporcie")
  contains(ui.status.text, "Wysłano żądanie usunięcia do " .. c.name,
    "del-remote pokazuje status wyslania")
  echoLast(c)
  contains(ui.status.text, "Usunięto u rozmówcy — dostarczono do serwera",
    "echo DELETE potwierdza zdalne usuniecie")
end

local function t_delete_with_encryption_disabled(c)
  local entry, index = sendOwn(c, "Synthetic encryption-off delete")
  ui.onEncryptCheckChange(c, false)
  assert(c.encryptOut == false and entry.epoch ~= nil,
    "fixture: produkt wylaczyl szyfrowanie dla wpisu z epoka")
  ui.onHistoryEvent(c, "msg-del", index)
  local html = ui.renderHistory(c)
  contains(html, 'data-event="del-local"',
    "wylaczenie szyfrowania zachowuje usuwanie lokalne")
  notContains(html, 'data-event="del-remote"',
    "wylaczenie szyfrowania blokuje zdalne usuwanie")
  ui.onHistoryEvent(c, "del-cancel", index)
  ui.onEncryptCheckChange(c, true)
  assert(c.encryptOut == true and ui.viewState().delConfirmEntry == nil,
    "produkt przywraca szyfrowanie i zamyka potwierdzenie")
end

local function t_delete_after_unpair(c)
  ui.resetMcState()
  local _, index = sendOwn(c, "Synthetic unpaired delete")
  assert(logic.doUnpairClick(c), "fixture: produkt wykonal rozparowanie")
  assert(c.machine.state == "niesparowany" and #c.history > 0,
    "fixture: po rozparowaniu historia pozostaje niepusta")
  notContains(ui.renderHistory(c), 'data-action="pair"',
    "niesparowany kontakt z historia nie pokazuje onboardingu")

  ui.onHistoryEvent(c, "msg-del", index)
  for _, html in ipairs({
    ui.renderHistory(c),
    withLogic(nil, function() return ui.renderHistory(c) end),
    withLogic({}, function() return ui.renderHistory(c) end),
  }) do
    contains(html, 'data-event="del-local"',
      "rozparowanie zachowuje usuwanie lokalne")
    notContains(html, 'data-event="del-remote"',
      "rozparowanie blokuje zdalne usuwanie niezaleznie od zaleznosci logiki")
  end
  ui.onHistoryEvent(c, "del-cancel", index)
  assert(ui.viewState().delConfirmEntry == nil,
    "anulowanie zamyka potwierdzenie po rozparowaniu")
end

local function t_multicast_toggle_and_delete_all(host, beta)
  ui.switchTo(host.name)
  ui.resetMcState()
  ui.onComposerEvent("do-toggle")
  ui.onComposerEvent("mc-pick", { name = host.name, checked = true })
  ui.onComposerEvent("mc-pick", { name = beta.name, checked = true })
  local reactionRowsBefore = select(2, string.gsub(ui.renderHistory(host),
    'class="arkszept%-reactions"', ""))
  local entry, index = sendOwn(host, "Synthetic MC")
  assert(entry.recipients and #entry.recipients == 2,
    "fixture: multicast ma dwie nogi")
  assert(entry.recipients[1].name == host.name
    and entry.recipients[2].name == beta.name,
    "fixture: kolejnosc nog jest deterministyczna")

  echoLast(host)
  assert(entry.recipients[1].status == "delivered"
    and entry.recipients[1].counter ~= nil
    and entry.recipients[2].counter ~= nil,
    "fixture: echo pierwszej nogi uruchamia druga")
  echoLast(beta)
  assert(entry.status == "delivered"
    and entry.recipients[1].status == "delivered"
    and entry.recipients[2].status == "delivered",
    "fixture: obie nogi sa dostarczone przez produkt")
  local reactionRowsEmpty = select(2, string.gsub(ui.renderHistory(host),
    'class="arkszept%-reactions"', ""))
  assert(reactionRowsEmpty == reactionRowsBefore,
    "grupa bez reakcji nie dodaje pustego rzedu reakcji")

  ui.onHistoryEvent(host, "mc-toggle", index)
  assert(entry.mcExpanded == true, "mc-toggle rozwija statusy nog")
  contains(ui.renderHistory(host), "zwiń", "rozwiniety status ma akcje zwinięcia")
  ui.onHistoryEvent(host, "mc-toggle", index)
  assert(entry.mcExpanded == false, "powtorny mc-toggle zwija statusy")

  logic.reactionIncoming(host, 0, entry.recipients[1].counter, "out")
  logic.reactionIncoming(beta, 1, entry.recipients[2].counter, "out")
  assert(entry.recipients[1].reactions[1].from == host.name
    and entry.recipients[2].reactions[1].from == beta.name,
    "fixture: reakcje powstaly na dwoch nogach przez produkt")
  local html = ui.renderHistory(host)
  contains(html, (wire.REACTION_EMOJIS[1] or "?") .. " " .. host.name,
    "historia agreguje reakcje pierwszej nogi")
  contains(html, (wire.REACTION_EMOJIS[2] or "?") .. " " .. beta.name,
    "historia agreguje reakcje drugiej nogi")

  ui.onHistoryEvent(host, "msg-del", index)
  contains(ui.renderHistory(host), 'data-event="del-all"',
    "potwierdzenie grupowe oferuje usuniecie u wszystkich")
  local sendsBefore = #stub.state().sends
  ui.onHistoryEvent(host, "del-all", index)
  assert(ui.viewState().delConfirmEntry == nil,
    "del-all zamyka potwierdzenie")
  assert(#stub.state().sends == sendsBefore + 1,
    "del-all wysyla DELETE pierwszej dostarczonej nogi")
  assert(entry.recipients[1].deleted == nil
    and entry.recipients[2].deleted == nil and hasEntry(host, entry),
    "del-all czeka na echo pierwszego DELETE")

  echoLast(host)
  assert(entry.recipients[1].deleted == true
    and entry.recipients[2].deleted == nil and hasEntry(host, entry),
    "echo pierwszej nogi oznacza ja i uruchamia druga")
  echoLast(beta)
  assert(entry.recipients[2].deleted == true and not hasEntry(host, entry),
    "echo ostatniej nogi usuwa caly wpis grupowy")
end

local function t_multicast_delete_guards(c, other)
  ui.switchTo(c.name)
  ui.resetMcState()
  ui.onComposerEvent("do-toggle")
  ui.onComposerEvent("mc-pick", { name = c.name, checked = true })
  ui.onComposerEvent("mc-pick", { name = other.name, checked = true })
  local entry, index = sendOwn(c, "Synthetic MC session guards")
  assert(entry.recipients and #entry.recipients == 2
    and ((entry.recipients[1].name == c.name and entry.recipients[2].name == other.name)
      or (entry.recipients[1].name == other.name and entry.recipients[2].name == c.name)),
    "fixture: grupowy wpis graniczny ma wlasciwe dwie nogi")
  if entry.recipients[1].name == c.name then
    echoLast(c)
    echoLast(other)
  else
    echoLast(other)
    echoLast(c)
  end
  assert(entry.status == "delivered", "fixture: obie nogi graniczne dostarczone")

  ui.onHistoryEvent(c, "msg-del", index)
  ui.onEncryptCheckChange(c, false)
  local html = ui.renderHistory(c)
  contains(html, 'data-event="del-local"',
    "grupa bez szyfrowania zachowuje usuwanie lokalne")
  notContains(html, 'data-event="del-all"',
    "grupa bez szyfrowania blokuje usuwanie u wszystkich")
  ui.onEncryptCheckChange(c, true)
  ui.onHistoryEvent(c, "del-cancel", index)

  assert(logic.doUnpairClick(c), "fixture: produkt rozparowal nadawce grupy")
  ui.onHistoryEvent(c, "msg-del", index)
  for _, rendered in ipairs({
    ui.renderHistory(c),
    withLogic(nil, function() return ui.renderHistory(c) end),
    withLogic({}, function() return ui.renderHistory(c) end),
  }) do
    contains(rendered, 'data-event="del-local"',
      "rozparowana grupa zachowuje usuwanie lokalne")
    notContains(rendered, 'data-event="del-all"',
      "rozparowana grupa blokuje usuwanie u wszystkich niezaleznie od logiki")
  end
  ui.onHistoryEvent(c, "del-cancel", index)
end

return function()
  local host, peer = pairedWorld("Histprobealfa", 191)
  local beta = pairedWorld("Histprobebeta", 192)
  local gamma = pairedWorld("HistprobeGamma", 193)
  local timedEntry, timedIndex = t_timed_reveal_and_reaction(host, peer)
  t_history_without_clock(host, timedEntry)
  t_missing_emoji_table(host, timedEntry, timedIndex)
  t_generated_media_and_channel(host)
  t_local_delete(host)
  t_remote_delete(host)
  t_delete_with_encryption_disabled(host)
  t_multicast_toggle_and_delete_all(host, beta)
  t_delete_after_unpair(host)
  t_multicast_delete_guards(beta, gamma)
  _G.composerText = nil
  ui.onComposerInput()
end
