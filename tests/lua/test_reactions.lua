-- Testy M6c — reakcje (U6c) + mute (U6a) + emoji (U7c) + C2 zdalne
-- kasowanie nóg multicastu + U8d Escape z panelem emoji. Port: rp
-- tests/test_ui.py TestU6Static (reactions 1) + TestU7EmojiStatic (2) +
-- TestU8dEscapeLayers (emoji_escape 1) + C2 (mcDeleteLeg/mcDeleteAll).
-- Runner: tests/lua/run.lua. Adaptacje (M4-D6) per przypadek.

local function read(path)
  local f = assert(io.open(path, "rb"), "brak pliku: " .. path)
  local s = f:read("*a")
  f:close()
  return s
end

local SRC = {
  ui = read("src/arkszept/ui.lua"),
  logic = read("src/arkszept/logic.lua"),
  wire = read("src/arkszept/wire.lua"),
  wiring = read("src/arkszept/wiring.lua"),
}

local function assertIn(good, hay, what)
  assert(string.find(hay, good, 1, true), what .. " nie zawiera: " .. good)
end
local function assertNotIn(bad, hay, what)
  assert(not string.find(hay, bad, 1, true),
    what .. " nadal zawiera: " .. bad)
end

local function fnBody(src, name)
  local i = string.find(src, "function " .. name .. "(", 1, true)
  if not i then
    i = string.find(src, "function M." .. name .. "(", 1, true)
  end
  assert(i, "brak funkcji " .. name)
  return string.sub(src, i, i + 4000)
end

-- ============ U6c: reakcje (straznik rp TestU6Static.test_reactions) ============

local function t_u6_reactions()
  for _, s in ipairs({ "arkszept-react-btn", "arkszept-react-pick",
                       "arkszept-reactions" }) do
    assertIn(s, SRC.ui, "reakcje (ui)")
  end
  for _, s in ipairs({ "REACTION_EMOJIS" }) do
    assertIn(s, SRC.ui, "reakcje (ui, paleta)")
  end
  for _, s in ipairs({ "function M.sendReaction",
                       "function M.toggleReactionLocal",
                       "function M.reactionIncoming" }) do
    assertIn(s, SRC.logic, "reakcje (logika)")
  end
  -- U7a: reakcje = ramki szyfrowane — bramka encryptOut (rp canReact)
  local body = fnBody(SRC.logic, "M.canReact")
  assertIn("encryptOut", body, "canReact (bramka szyfrowania)")
end

-- ============ U6a: wyciszenie glosowek (straznik rp test_muted_section) ============

local function t_u6a_mute()
  for _, s in ipairs({ "arkszept-mute-toggle", "speaker-off",
                       "aria-pressed" }) do
    assertIn(s, SRC.ui, "mute")
  end
  -- W3c: tooltip = nazwa funkcji + stan + akcja (AUTOPLAY_TIP_PREFIX
  -- zdefiniowany w ui.lua od fali W3e)
  local i = assert(string.find(SRC.ui, "arkszept-mute-toggle", 1, true),
    "brak arkszept-mute-toggle")
  local frag = string.sub(SRC.ui, i - 400, i + 800)
  assertIn("AUTOPLAY_TIP_PREFIX", frag, "mute (tooltip AUTOPLAY_TIP_PREFIX)")
  -- resztki odrzuconej sekcji U6a (decyzja ownera: ikona, nie sekcja)
  assertNotIn("arkszept-muted-list", SRC.ui, "mute")
  assertNotIn('"Wycisz głos"', SRC.ui, "mute")
  assertNotIn("arkszept-pill-mute", SRC.ui, "mute (stary placeholder)")
end

-- ============ U7c: emoji picker (straznik rp TestU7EmojiStatic) ============

local function t_u7_emoji()
  for _, s in ipairs({ "arkszept-tool-emoji", "arkszept-emoji-panel",
                       "arkszept-emoji-search", "arkszept-emoji-recent",
                       "arkszept-emoji-item", "arkszept.emoji_recent",
                       "EMOJI_SECTIONS" }) do
    assertIn(s, SRC.ui, "emoji")
  end
  -- wstawianie na kursorze: port trzyma pola selectionStart/End na
  -- stubie textarea (adapter podmienia na DOM); brak = koniec pola
  local body = fnBody(SRC.ui, "insertEmoji")
  assertIn("selectionStart", body, "emoji (kursor)")
  -- LS rp -> prefs adaptera Mudleta (ten sam loadPrefs co W3e)
  assertIn("loadPrefs", SRC.ui, "emoji (recent odczyt)")
  assertIn("savePrefs", SRC.ui, "emoji (recent zapis)")
end

local function t_u7_emoji_zestaw()
  -- kuratorski zestaw 1:1 z rp emoji.js: modul danych, >60 pozycji,
  -- unikalne, ⚔️ i ❤️ obecne (straznik rp test_zestaw_spojny)
  local ok, emoji = pcall(function()
    return assert(loadfile("src/arkszept/emoji.lua"))()
  end)
  assert(ok and emoji and emoji.EMOJI_SECTIONS,
    "brak modulu src/arkszept/emoji.lua z EMOJI_SECTIONS")
  local chars, seen = {}, {}
  for _, sec in ipairs(emoji.EMOJI_SECTIONS) do
    assert(sec.name and sec.items, "emoji: sekcja bez name/items")
    for _, it in ipairs(sec.items) do
      assert(it.ch and it.name, "emoji: item bez ch/name")
      chars[#chars + 1] = it.ch
      assert(not seen[it.ch], "emoji: duplikat " .. it.ch)
      seen[it.ch] = true
    end
  end
  assert(#chars > 60, "emoji: zestaw kuratorski >= 60, jest " .. #chars)
  assertIn("⚔️", table.concat(chars, ""), "emoji (⚔️)")
  assertIn("❤️", table.concat(chars, ""), "emoji (❤️)")
end

-- ============ U8d: Escape zamyka panel emoji ze stopPropagation ============

local function t_u8d_emoji_escape()
  local body = fnBody(SRC.ui, "onRootKeydown")
  local i = assert(string.find(body, "emojiOpen", 1, true),
    "handler klawiatury nie zna panelu emoji")
  local frag = string.sub(body, i, i + 300)
  assertIn("emojiOpen = false", frag, "Escape nie zamyka panelu emoji")
  -- MP-04/3: stopPropagation idzie przez wspólny consume() handlera
  -- (gałąź zamyka jedną warstwę i konsumuje klawisz jak w normie).
  assertIn("stopPropagation", body, "Escape nie stopuje propagacji")
  assertIn("consume()", frag, "gałąź emoji konsumuje klawisz")
end

-- ============ C2: zdalne kasowanie nóg multicastu ============

local function t_c2_mcdelete()
  for _, s in ipairs({ "function M.mcDeleteLeg", "function M.mcDeleteAll",
                       "function M.mcDelLegSent" }) do
    assertIn(s, SRC.logic, "C2 (logika)")
  end
  local leg = fnBody(SRC.logic, "M.mcDeleteLeg")
  assertIn("mc-del-leg", leg, "mcDeleteLeg (rejestr echa)")
  assertIn("buildDeleteInner", leg, "mcDeleteLeg (ramka DELETE)")
  assertIn("gateForms", leg, "mcDeleteLeg (bramka form)")
  assertIn("mcDelLegSent", leg, "mcDeleteLeg (wynik po transporcie)")
  -- kolejka szeregowa jak wysylka: noga N+1 po rozstrzygnieciu nogi N
  local all = fnBody(SRC.logic, "M.mcDeleteAll")
  assertIn("mcDeleteLeg", all, "mcDeleteAll (petla po nogach)")
  assertIn('l.status == "wyslano"', all, "mcDeleteAll (tylko wyslane nogi)")
  assertIn("not l.deleted", all, "mcDeleteAll (pomijaj usuniete)")
  local del = fnBody(SRC.logic, "M.mcDelLegSent")
  assertIn("leg.deleted = true", del, "mcDelLegSent (oznaczenie)")
  assertIn("removeEntry", del, "mcDelLegSent (wpis znika gdy wszystkie)")
  assertIn('l.status ~= "nie-wyslano"', del, "mcDelLegSent (niewyslana nie blokuje)")
  -- echo kontrolne mc-del-leg jest wylacznie techniczna korelacja
  local i = assert(string.find(SRC.logic, '"mc-del-leg"', 1, true),
    "brak galezi mc-del-leg w controlEcho")
  local frag = string.sub(SRC.logic, i, i + 400)
  assertNotIn("mcDelLegSent", frag, "controlEcho delivered nie moze oznaczac nogi")
  assertNotIn("mcDelLegDelivered", SRC.logic, "stary model DELETE po echu")
  -- UI: przycisk w potwierdzeniu usuwania wpisu grupowego
  assertIn("Usuń u wszystkich odbiorców", SRC.ui, "C2 (przycisk)")
  assertIn('data-event="del-all"', SRC.ui, "C2 (event)")
  -- dispatch zdarzenia
  local he = fnBody(SRC.ui, "onHistoryEvent")
  assertIn("del-all", he, "onHistoryEvent (del-all)")
  assertIn("mcDeleteAll", he, "onHistoryEvent (mcDeleteAll)")
end

-- ============ Funkcyjnie: toggle reakcji, reactionIncoming, C2 ============

local sent = {}
local logic

local function loadLogic()
  sent = {} -- kazdy scenariusz ma izolowana historie transportu
  -- runner nie czysci package.loaded miedzy suitami: swieze stuby
  -- (wczesniejsza test_ios zostawia swoje w package.loaded)
  for _, m in ipairs({ "arkszept.utf8", "arkszept.ios", "arkszept.wire",
                       "arkszept.transport", "arkszept.logic" }) do
    package.loaded[m] = nil
  end
  package.preload["arkszept.utf8"] = function()
    return assert(loadfile("src/arkszept/utf8.lua"))()
  end
  package.preload["arkszept.wire"] = function()
    local w = assert(loadfile("src/arkszept/wire.lua"))()
    w.parseFrame2 = function() return { type = "msg", counter = 42 } end
    return w
  end
  package.preload["arkszept.transport"] = function()
    return {
      sendFrameLines = function(rc, frame, msgId, forceBearer, sentRef)
        sent[#sent + 1] = { name = rc.name, msgId = msgId }
        if sentRef and sentRef.sendErrors then
          sentRef.sendErrors.register(sentRef, {
            bearer = forceBearer or rc.bearer or "szept",
            recipient = rc.dative,
            payload = msgId .. ":" .. tostring(#sent),
          })
        end
        return { ok = true, status = "wyslano", sentLines = 1, totalLines = 1 }
      end,
      send = function() return { ok = true } end,
    }
  end
  -- scalaj, nie nadpisuj: inne pliki testowe moga juz miec crypto/base32
  _G.arkszept = _G.arkszept or {}
  _G.arkszept.utf8 = require("arkszept.utf8")
  logic = assert(loadfile("src/arkszept/logic.lua"))()
  return logic
end

local function mkContact(name)
  return {
    name = name,
    dative = name, genitive = name,
    encryptOut = true,
    history = {},
    unseenCount = 0,
    machine = {
      state = "sparowany",
      fp8 = { 0xab },
      session = {
        active = true,
        seal = function() return { ok = true, frame = { 9 } } end,
      },
    },
  }
end

local function t_toggle_semantyka()
  local lg = loadLogic()
  local e = {}
  lg.toggleReactionLocal(e, 2, "ja") -- nowa
  assert(#e.reactions == 1 and e.reactions[1].emoji == 2, "toggle: nowa reakcja")
  lg.toggleReactionLocal(e, 2, "ja") -- ta sama = zdejmij
  assert(#e.reactions == 0, "toggle: ta sama emoji zdejmuje")
  lg.toggleReactionLocal(e, 1, "ja")
  lg.toggleReactionLocal(e, 3, "ja") -- inna = zamien
  assert(#e.reactions == 1 and e.reactions[1].emoji == 3, "toggle: zamiana")
  lg.toggleReactionLocal(e, 4, "Legolas") -- druga osoba = dopisz
  assert(#e.reactions == 2, "toggle: per-from osobno")
end

local function t_reaction_incoming_1na1_i_noga()
  local lg = loadLogic()
  local peer = mkContact("Peer")
  peer.history[1] = { counter = 5, epoch = "ab", dir = "in" }
  lg.reactionIncoming(peer, 3, 5)
  local r = peer.history[1].reactions
  assert(r and #r == 1 and r[1].emoji == 3 and r[1].from == "Peer",
    "reactionIncoming 1:1")
  -- zly counter = cicho (idempotentne)
  lg.reactionIncoming(peer, 3, 99)
  assert(#peer.history[1].reactions == 1, "reactionIncoming: brak wpisu cicho")
  -- C3: multicast — lookup trafia w NOGE (counter+epoch per noga)
  local host = mkContact("Host")
  host.history[1] = { dir = "out", text = "x", status = "wyslano",
    recipients = { { name = "Peer", status = "wyslano", counter = 7,
                     epoch = "ab" } } }
  lg.contacts = { host, peer }
  lg.reactionIncoming(peer, 1, 7)
  local leg = host.history[1].recipients[1]
  assert(leg.reactions and #leg.reactions == 1 and leg.reactions[1].emoji == 1,
    "reactionIncoming: noga multicastu")
end

local function t_send_reaction_przenosi_kierunek()
  local lg = loadLogic()
  local peer = mkContact("Peer")
  local sealedInner
  peer.machine.session.seal = function(inner)
    sealedInner = inner
    return { ok = true, frame = { 9 } }
  end
  local entry = { counter = 5, epoch = "ab", dir = "in" }
  lg.sendReaction(peer, entry, 2)
  assert(sealedInner and #sealedInner == 7 and sealedInner[7] == 1,
    "wysylka reakcji musi przenosic kierunek wpisu przychodzacego")

  entry.dir = "out"
  lg.sendReaction(peer, entry, 2)
  assert(sealedInner and #sealedInner == 7 and sealedInner[7] == 0,
    "wysylka reakcji musi przenosic kierunek wlasnego wpisu")
end

local function t_reakcje_respektuja_aktywnosc_sesji()
  local lg = loadLogic()
  local active = mkContact("Aktywny")
  local inactive = mkContact("Nieaktywny")
  active.machine.peerCaps = 16
  inactive.machine.peerCaps = 16
  active.machine.session.active = function() return true end
  inactive.machine.session.active = function() return false end

  local activeEntry = { counter = 5, epoch = lg.epochOf(active), dir = "in" }
  local inactiveEntry = { counter = 6, epoch = lg.epochOf(inactive), dir = "in" }
  assert(lg.canReact(active, activeEntry) == true,
    "fixture: aktywna sesja funkcyjna dopuszcza reakcje")
  lg.sendReaction(inactive, inactiveEntry, 2)
  assert(#sent == 0 and inactiveEntry.reactions == nil,
    "wysylka reakcji po rozparowaniu nie zmienia wpisu ani transportu")
  assert(lg.canReact(inactive, inactiveEntry) == false,
    "nieaktywna sesja funkcyjna blokuje reakcje")

  lg.sendReaction(active, activeEntry, 2)
  assert(#sent == 1 and activeEntry.reactions
    and activeEntry.reactions[1].emoji == 2,
    "aktywna sesja funkcyjna zachowuje wysylke reakcji")
end

local function t_wiring_przekazuje_kierunek()
  assertIn("logic.reactionIncoming(contact, r.emoji, r.counter, r.dir)", SRC.wiring,
    "odbior przez sesje")
  assertIn("logic.reactionIncoming(c, frame.emoji, frame.counter, frame.dir)", SRC.wiring,
    "odbior ramki")
end

local function t_reaction_incoming_kierunek_przy_kolizji()
  local lg = loadLogic()
  local peer = mkContact("Peer")
  local outgoing = { counter = 5, epoch = "ab", dir = "out" }
  local incoming = { counter = 5, epoch = "ab", dir = "in" }
  peer.history = { outgoing, incoming }

  lg.reactionIncoming(peer, 3, 5, "out")
  assert(outgoing.reactions == nil,
    "reakcja na wpis przychodzacy nadawcy nie moze trafic we wlasny wpis odbiorcy")
  assert(incoming.reactions and #incoming.reactions == 1
    and incoming.reactions[1].emoji == 3,
    "reakcja nadawcy musi trafic w jego wpis przychodzacy u odbiorcy")

  peer.history = { incoming, outgoing }
  lg.reactionIncoming(peer, 4, 5, "in")
  assert(outgoing.reactions and #outgoing.reactions == 1
    and outgoing.reactions[1].emoji == 4,
    "reakcja odbiorcy musi trafic we wlasny wpis nadawcy")
  assert(#incoming.reactions == 1,
    "drugi kierunek nie moze zmienic reakcji na wpisie przychodzacym")
end

local function t_reakcja_na_zwyklym_tekscie_bez_ttl()
  local lg = loadLogic()
  local peer = mkContact("Peer")
  local sent = lg.sendText(peer, "zwykly tekst bez TTL")
  assert(sent and sent.ok and sent.entry, "fixture: szyfrowany tekst wyslany")
  assert(sent.entry.counter == 42, "fixture: counter z ramki")
  assert(sent.entry.epoch == "ab",
    "zwykly tekst bez TTL musi zachowac epoke dla reakcji")
  lg.reactionIncoming(peer, 3, 42)
  local reactions = sent.entry.reactions
  assert(reactions and #reactions == 1 and reactions[1].emoji == 3
    and reactions[1].from == "Peer",
    "reakcja WWW trafia do zwyklego wpisu bez TTL")
end

local function t_blad_transportu_trafia_do_najstarszej_wysylki()
  local lg = loadLogic()
  local peer = mkContact("Peer")
  lg.contacts = { peer }
  local first = lg.sendText(peer, "pierwsza")
  local second = lg.sendText(peer, "druga")
  assert(first and first.ok and second and second.ok, "fixture: dwie wysylki")
  assert(first.entry.status == "wyslano" and second.entry.status == "wyslano",
    "fixture: obie wiadomosci maja wynik po transporcie")
  -- Pierwsza ramka zostala utracona. Pozniejszy blad bez adresata musi
  -- rozstrzygnac najstarsza komende tego samego nosnika, nie ostatnia.
  assert(lg.handleSendError("generic", "szept") == true, "blad przypisany")
  assert(first.entry.status == "nie-wyslano",
    "blad musi oznaczyc pierwsza, najstarsza komende")
  assert(second.entry.status == "wyslano",
    "pozniejsza wiadomosc nie moze zostac oznaczona jako niewyslana")
  assert(#peer.history == 3 and peer.history[3].kind == "error",
    "komunikat bledu musi trafic do historii wlasciwego kontaktu")
end

local function t_rejestr_bledow_wysylki_kontrakt()
  local w = require("arkszept.wire")
  assert(type(w.newSendErrorTracker) == "function",
    "brak rejestru korelacji bledow wysylki")
  local now = 1000
  local tracker = w.newSendErrorTracker{
    timeoutMs = 3000,
    now = function() return now end,
  }
  local first, second, tele = {}, {}, {}
  local firstToken = tracker.register(first,
    { recipient = " Bob ", payload = " jeden ", bearer = "szept" })
  tracker.register(tele, { recipient = "ala", payload = "trzy", bearer = "telepatia" })
  tracker.register(second, { recipient = "bob", payload = "dwa", bearer = "szept" })
  assert(tracker.matchError("szept") == first,
    "blad wybiera najstarsza komende danego nosnika")
  assert(tracker.matchEcho({ recipient = "BOB", payload = "dwa", bearer = "szept" }),
    "echo zdejmuje dokladne dopasowanie")
  assert(tracker.matchError("telepatia") == tele,
    "nosniki sa rozdzielone")
  assert(tracker.matchError("szept") == nil,
    "potwierdzone echo nie moze pozniej zostac oznaczone bledem")
  assert(tracker.discard(firstToken) == false,
    "discard nie usuwa ponownie juz rozstrzygnietego rekordu")

  local tele2 = {}
  tracker.register(tele2, { recipient = "ala", payload = "bez kropki", bearer = "telepatia" })
  assert(tracker.matchEcho({ recipient = "ala", payload = "bez kropki.", bearer = "telepatia" }),
    "echo telepatii akceptuje kropke dodana przez gre")

  local old, fresh = {}, {}
  tracker.register(old, { recipient = "bob", payload = "stary", bearer = "szept" })
  now = 4001
  tracker.register(fresh, { recipient = "bob", payload = "nowy", bearer = "szept" })
  assert(tracker.matchError("szept") == fresh,
    "prune usuwa wygasle rekordy przed wyborem bledu")
  tracker.register(old, { recipient = "bob", payload = "do czyszczenia", bearer = "szept" })
  tracker.clear()
  assert(tracker.matchError("szept") == nil, "clear usuwa wszystkie rekordy")
end

local function t_mcdelete_c2_szeregowo()
  local lg = loadLogic()
  local host = mkContact("Host")
  local a, b = mkContact("Ala"), mkContact("Bob")
  lg.contacts = { host, a, b }
  host.history[1] = { dir = "out", text = "x", status = "wyslano",
    recipients = {
      { name = "Ala", status = "wyslano", counter = 1, epoch = "ab" },
      { name = "Bob", status = "wyslano", counter = 2, epoch = "ab" },
      { name = "Cel", status = "nie-wyslano", reason = "zła forma" },
    } }
  local entry = host.history[1]
  -- MP-02: transport domyka kolejne nogi; niewyslana jest pomijana.
  lg.mcDeleteAll(host, entry)
  assert(#sent == 2, "C2: DELETE dwoch wyslanych nog, jest " .. #sent)
  assert(sent[1].name == "Ala" and sent[2].name == "Bob",
    "C2: kolejnosc nog pozostaje deterministyczna")
  assert(entry.recipients[1].deleted == true
    and entry.recipients[2].deleted == true,
    "C2: wynik transportu oznacza obie nogi")
  assert(#host.history == 0, "C2: wpis grupowy znika po domknieciu nog")
end

local function t_mcdelete_pomija_rozparowana_noge()
  local lg = loadLogic()
  local host = mkContact("Host")
  local inactive = mkContact("Nieaktywny")
  local active = mkContact("Aktywny")
  inactive.machine.state = "niesparowany"
  inactive.machine.session.active = function() return false end
  active.machine.session.active = function() return true end
  lg.contacts = { host, inactive, active }
  host.history[1] = { dir = "out", text = "grupa", status = "wyslano",
    recipients = {
      { name = inactive.name, status = "wyslano", counter = 1, epoch = "ab" },
      { name = active.name, status = "wyslano", counter = 2, epoch = "ab" },
    } }
  local entry = host.history[1]

  lg.mcDeleteAll(host, entry)
  assert(#sent == 1 and sent[1].name == active.name,
    "kolejka grupowa pomija rozparowana noge i wysyla tylko do aktywnej")
  local completions = {}
  local result = lg.mcDeleteLeg(host, entry, entry.recipients[1], function(ok)
    completions[#completions + 1] = ok
  end)
  assert(result == false and #completions == 1 and completions[1] == false,
    "bezposrednie usuniecie rozparowanej nogi konczy sie odmowa")
  assert(#sent == 1 and entry.recipients[1].deleted == nil,
    "odmowa nie wysyla ramki ani nie oznacza rozparowanej nogi")
end

local function t_mcdelete_obsluguje_odmowy_operacji()
  local lg = loadLogic()
  local host = mkContact("Host")
  local peer = mkContact("Peer")
  lg.contacts = { host, peer }
  local entry = { dir = "out", text = "grupa", status = "wyslano" }
  local leg = { name = peer.name, status = "wyslano", counter = 1, epoch = "ab" }
  local seals = 0
  peer.machine.session.seal = function()
    seals = seals + 1
    return { ok = true, frame = { 9 } }
  end
  local function attempt()
    local completions = {}
    local result = lg.mcDeleteLeg(host, entry, leg, function(ok)
      completions[#completions + 1] = ok
    end)
    return result, completions
  end

  peer.dative = ""
  local result, completions = attempt()
  assert(result == false and #completions == 1 and completions[1] == false,
    "odmowa formularzy konczy DELETE jednym callbackiem false")
  assert(seals == 0 and #sent == 0,
    "odmowa formularzy zatrzymuje DELETE przed szyfrowaniem")
  assert(#peer.history == 1 and peer.history[1].kind == "error",
    "odmowa formularzy zachowuje produktowy wpis bledu")

  peer.dative = peer.name
  peer.machine.session.seal = function()
    seals = seals + 1
    return { ok = false, reason = "syntetyczny blad" }
  end
  result, completions = attempt()
  assert(result == false and #completions == 1 and completions[1] == false,
    "blad szyfrowania DELETE konczy sie jedna odmowa")
  assert(seals == 1 and #sent == 0 and leg.deleted == nil,
    "blad szyfrowania DELETE nie uruchamia transportu ani nie oznacza nogi")

  peer.machine.session.seal = function()
    seals = seals + 1
    return { ok = true, frame = { 9 } }
  end
  local transport = require("arkszept.transport")
  transport.sendFrameLines = function()
    return { ok = false, status = "nie-wyslano", sentLines = 0, totalLines = 1, reason = "transport" }
  end
  result, completions = attempt()
  assert(result == false and #completions == 1 and completions[1] == false,
    "blad transportu DELETE konczy sie jedna odmowa")
  assert(seals == 2 and #sent == 0 and leg.deleted == nil,
    "blad transportu DELETE nie oznacza nogi")
  local wire = require("arkszept.wire")
  local echoed = lg.handleEcho(peer.name, wire.MARKER2 .. wire.msgIdFromCounter(42), nil)
  assert(echoed ~= "hide" and leg.deleted == nil,
    "blad transportu DELETE usuwa rejestr echa")
end

local function t_delete_po_starszym_bledzie_zachowuje_usuniecie()
  local lg = loadLogic()
  local peer = mkContact("Peer")
  lg.contacts = { peer }
  local first = lg.sendText(peer, "pierwsza")
  local target = lg.sendText(peer, "do usunięcia")
  assert(first and first.ok and target and target.ok, "fixture: dwie wysyłki")
  assert(#peer.history == 2, "fixture: dwa wpisy historii")

  lg.doDeleteRemote(peer, target.entry)
  local present = false
  for _, entry in ipairs(peer.history) do
    if entry == target.entry then present = true end
  end
  assert(not present, "wpis znika po skutecznym transporcie DELETE")

  assert(lg.handleSendError("generic", "szept") == true,
    "błąd przypisany do najstarszej wysyłki")
  assert(first.entry.status == "nie-wyslano",
    "błąd dotyczy starszej, utraconej wiadomości")
  for _, entry in ipairs(peer.history) do
    assert(entry ~= target.entry,
      "błąd starszej wysyłki nie może przywrócić wpisu usuniętego przez DELETE")
  end
  assert(#peer.history == 2 and peer.history[2].kind == "error",
    "historia zawiera starszą wiadomość i jej błąd, bez wpisu DELETE")
end

local function t_blad_samego_delete_przywraca_wpis_na_miejsce()
  local lg = loadLogic()
  local peer = mkContact("Peer")
  local before = { dir = "out", text = "przed", status = "wyslano" }
  local target = { counter = 7, dir = "out", text = "cel", status = "wyslano" }
  local after = { dir = "out", text = "po", status = "wyslano" }
  peer.history = { before, target, after }
  lg.contacts = { peer }
  local completions = {}

  lg.doDeleteRemote(peer, target, function(ok) completions[#completions + 1] = ok end)
  assert(#peer.history == 2 and peer.history[1] == before and peer.history[2] == after,
    "fixture: DELETE usunął środkowy wpis po transporcie")
  assert(#completions == 1 and completions[1] == true,
    "fixture: operacja zakończyła się po skutecznym transporcie")

  assert(lg.handleSendError("generic", "szept") == true,
    "błąd przypisany do DELETE")
  assert(#peer.history == 3 and peer.history[1] == before
    and peer.history[2] == target and peer.history[3] == after,
    "błąd DELETE przywraca dokładnie jego wpis na pierwotnej pozycji")
  assert(target.status == "wyslano", "błąd DELETE nie zmienia statusu wiadomości")
  assert(#completions == 1, "późny błąd nie kończy operacji drugi raz")
end

local function t_pozne_echo_po_bledzie_nie_dopisuje_historii()
  local lg = loadLogic()
  local peer = mkContact("Peer")
  peer.bearer = "telepatia"
  lg.contacts = { peer }
  local wire = require("arkszept.wire")
  local transport = require("arkszept.transport")
  transport.handlers = {}

  package.loaded["arkszept.storage"] = nil
  package.preload["arkszept.storage"] = function()
    return {
      -- MP-03/5: stub zgodny z nowym kontraktem storage (zakres postaci)
      scopeCharacter = function() end,
      characterScope = function() return nil end,
      saveContacts = function() end,
      loadContacts = function() return {} end,
      saveMachineSnapshot = function() end,
      loadMachineSnapshot = function() return nil end,
      saveEntropySnapshot = function() end,
      loadEntropySnapshot = function() return nil end,
      loadTtlSec = function() return nil end,
    }
  end
  package.loaded["arkszept.ui"] = nil
  package.preload["arkszept.ui"] = function() return {} end
  package.preload["arkszept.logic"] = function() return lg end
  package.loaded["arkszept.wiring"] = nil
  local wiring = assert(loadfile("src/arkszept/wiring.lua"))()
  assert(not wiring._error, "wiring: " .. tostring(wiring._error))
  wiring.contacts = { peer }
  wiring.attach()

  local result = lg.sendText(peer, "późny błąd")
  assert(result and result.ok and result.entry, "fixture: wiadomość wysłana")
  assert(#peer.history == 1 and result.entry.status == "wyslano",
    "fixture: jedna wiadomość z wynikiem transportu")
  local msgId = sent[1] and sent[1].msgId
  assert(msgId, "fixture: msgId wysłanej ramki")

  transport.handlers.sendError("generic", "telepatia")
  assert(result.entry.status == "nie-wyslano" and #peer.history == 2,
    "fixture: późny błąd rozstrzygnął bieżącą wysyłkę")

  local oldDeleteLine = _G.deleteLine
  local deleted = 0
  _G.deleteLine = function() deleted = deleted + 1 end
  transport.handlers.echo("Peer", wire.MARKER2 .. msgId, "telepatia")
  _G.deleteLine = oldDeleteLine

  assert(deleted == 0, "rozpoznane echo po błędzie zostaje w oknie gry")
  assert(#peer.history == 2,
    "echo po błędzie nie może dopisać dodatkowej wiadomości do historii")
  assert(result.entry.status == "nie-wyslano",
    "późne echo nie może zmienić wyniku operacji")
end

return function()
  t_u6_reactions()
  t_u6a_mute()
  t_u7_emoji()
  t_u7_emoji_zestaw()
  t_u8d_emoji_escape()
  t_c2_mcdelete()
  t_toggle_semantyka()
  t_reaction_incoming_1na1_i_noga()
  t_send_reaction_przenosi_kierunek()
  t_reakcje_respektuja_aktywnosc_sesji()
  t_wiring_przekazuje_kierunek()
  t_reaction_incoming_kierunek_przy_kolizji()
  t_reakcja_na_zwyklym_tekscie_bez_ttl()
  t_blad_transportu_trafia_do_najstarszej_wysylki()
  t_rejestr_bledow_wysylki_kontrakt()
  t_mcdelete_c2_szeregowo()
  t_mcdelete_pomija_rozparowana_noge()
  t_mcdelete_obsluguje_odmowy_operacji()
  t_delete_po_starszym_bledzie_zachowuje_usuniecie()
  t_blad_samego_delete_przywraca_wpis_na_miejsce()
  t_pozne_echo_po_bledzie_nie_dopisuje_historii()
end
