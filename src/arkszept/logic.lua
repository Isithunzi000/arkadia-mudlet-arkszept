-- arkszept/logic.lua — logika parowania, kontaktów i historii rp 4.0.2.
-- Zawodzi z sentinelem bez mudleta (M4-D1): rejestruje się leniwie
-- (gmcp.Char.Name przy pierwszym uzyciu), z fallbackiem _wspolny + komunikat.
local ok, wire = pcall(require, "arkszept.wire")
local okT, transport = pcall(require, "arkszept.transport")
if not ok or not okT then
  return { _error = "arkszept.logic: brak arkszept.wire lub arkszept.transport" }
end

local M = {}

-- Historia jest czescia trwalego rekordu kontaktu. Adapter podpina tu
-- synchroniczny zapis, aby nagly restart nie gubil wpisow ani statusow.
local function persistContacts()
  if M.onContactsPersist then M.onContactsPersist() end
end

local NAME_RE = "^[A-Za-z]+$"
local HISTORY_CAP = wire.HISTORY_CAP
local TELEPATHY_MAX_LINES = 2 -- cap ramki telepatii (rp index.ts 1:1)

-- rp gateForms (index.ts:1290-1300): komunikat z imieniem, lista brakujacych
-- form i kontekstem akcji; skutki (wpis info/error + status) w gateForms.
-- Jedna linia: brzmienie katalogowe F1 musi istnieć w źródle znak w znak
-- (substring "). Uzupełnij: menu ⋮ → Edytuj kontakt" — runtime identyczny).
local MISSING_FORMS = "Brakuje form dla %s: %s (%s). Uzupełnij: menu ⋮ → Edytuj kontakt"

local function normalizeName(raw)
  if not raw then return nil end
  raw = raw:gsub("^%s+", ""):gsub("%s+$", "")
  if raw == "" or not raw:match(NAME_RE) then return nil end
  return raw:sub(1, 1):upper() .. raw:sub(2):lower()
end

M.normalizeName = normalizeName
M.MISSING_FORMS = MISSING_FORMS
M.TELEPATHY_MAX_LINES = TELEPATHY_MAX_LINES

-- rp warstwa komunikatow UI (index.ts:2941-2957): surowe powody z wire
-- nigdy wprost na ekran — mapa + fallback powod / "nieznany błąd".
local SEAL_REASON_HUMAN = {
  ["sesja zamknieta"] = "sesja została zamknięta",
  ["przepelnienie licznika wysylkowego"] = "przekroczono limit wiadomości sesji — napraw szyfrowanie",
  ["awaria zapisu stanu — wysylka przerwana"] = "nie udało się zapisać stanu sesji — spróbuj ponownie",
  ["brak oferty do akceptacji"] = "rozmówca nie wysłał oferty parowania",
  ["istnieje oczekujaca oferta parowania"] = "najpierw anuluj poprzednią ofertę parowania",
  ["brak oczekujacej oferty parowania"] = "nie ma oczekującej oferty parowania",
  ["self-pair zakazany"] = "nie możesz sparować kontaktu z samym sobą",
  ["pierwszenstwo strony LO — czekaj na akceptacje wlasnej oferty"] = "jednocześnie wysłaliście oferty parowania — poczekaj chwilę i spróbuj ponownie",
}
local function humanizeSealReason(reason)
  if not reason then return "nieznany błąd" end
  return SEAL_REASON_HUMAN[reason] or reason
end
M.humanizeSealReason = humanizeSealReason

-- rp MSG_KEYGEN_FAIL (index.ts:2956) — awaria keygen (brak entropii).
local MSG_KEYGEN_FAIL = "Nie udało się wygenerować kluczy — napisz coś w grze i spróbuj ponownie"
M.MSG_KEYGEN_FAIL = MSG_KEYGEN_FAIL

-- F1: kody powodów wewnętrznych 1:1 z rp (brzmienia katalogowe 332,
-- znak w znak). Port ma inne miejsca decyzyjne (synchroniczna wysyłka,
-- walidacja w ui.lua), więc kodów tych nie zwraca runtime — stałe
-- trzymają brzmienia jako punkt odniesienia paritetu.
-- www arkszept_logic.js:111 — brak WebCrypto w kliencie.
local REASON_NO_WEBCRYPTO = "Przeglądarka nie obsługuje szyfrowania (WebCrypto)"
-- www arkszept_logic.js:3111/3139 — odmowa zapisu kontaktu (walidacja).
local REASON_BAD_NAME = "Nieprawidłowe imię"
local REASON_BAD_FORMS = "Nieprawidłowe formy"
-- www arkszept_logic.js:1475 — para/akceptacja: ramka nie wysłana przez
-- grę (flaga pairCtrlSendFailed; port synchroniczny — kod niepowtarzalny).
local REASON_SEND_FAILED_IN_GAME = "Błąd wysyłki w grze"
-- www arkszept_logic.js:2172 — start VoS przy zajętym nagrywaniu/preview.
local REASON_VOS_BUSY = "Zajęte"
M.REASON_NO_WEBCRYPTO = REASON_NO_WEBCRYPTO
M.REASON_BAD_NAME = REASON_BAD_NAME
M.REASON_BAD_FORMS = REASON_BAD_FORMS
M.REASON_SEND_FAILED_IN_GAME = REASON_SEND_FAILED_IN_GAME
M.REASON_VOS_BUSY = REASON_VOS_BUSY

-- rp MC_ERROR_REASONS (index.ts:1841-1847): krotkie powody do wiersza
-- statusu dymka multicast (per odbiorca).
local MC_ERROR_REASONS = {
  generic = "zła forma albo offline",
  offline = "offline",
  inactive = "telepatia nie działa",
}
M.MC_ERROR_REASONS = MC_ERROR_REASONS

-- sesja drutu: active() to CLOSURE (wire.lua:928), w atrupach bywa
-- boolean — odczyt zawsze przez ten helper (dg !session.active).
local function sessionActive(s)
  if not s then return false end
  local a = s.active
  if type(a) == "function" then return a() and true or false end
  return a == true
end
M.sessionActive = sessionActive

-- ===== A1/A2: echa wysylek, kolizje msgId, namespace kontrolek =====
-- Stale rp index.ts:81-82,108 (werbatim). Forward-deklaracje: definicje
-- nizej (blok "A1/A2"), funkcje klikow rejestruja echa kontrolne.
local SEND_ECHO_TIMEOUT_MS = 5000
local ECHO_NOTICE_TTL_MS = 30000
local SEND_ERROR_WINDOW_MS = 3000

M.SEND_ECHO_TIMEOUT_MS = SEND_ECHO_TIMEOUT_MS
M.ECHO_NOTICE_TTL_MS = ECHO_NOTICE_TTL_MS
M.SEND_ERROR_WINDOW_MS = SEND_ERROR_WINDOW_MS

-- Rodzaje akcji kontrolnych (rp SendCtrl, index.ts:853): komplet
-- dozwolonych wartosci ctrl w lastSentRef.
local SEND_CTRL_KINDS = { "del", "del-leg", "wipe", "unpair", "pair-offer", "pair-accept", "pair-reject" }
M.SEND_CTRL_KINDS = SEND_CTRL_KINDS

local pendingSends, pendingKey, ctlKey, controlEcho, noticedEchoes
local sendErrors, lastSentRef, lastSentAt, noteSent, newSentRef
-- Callback controlEcho powstaje przed definicja usuwania wpisu.
local removeEntry

-- Akcje parowania / weryfikacji. Maszyny pochodza z wire.lua (M2).
-- Zwracaja ramke do wyslania lub nil gdy brak.
function M.doPairClick(c)
  if not c or not c.machine then return nil end
  -- parowanie wylacznie szeptem (osoba na lokacji) — wymaga celownika,
  -- nawet gdy kontakt ma ustawiony nosnik telepatia (dg 4417)
  local ok, gateErr = M.gateForms(c, "szept", "parowanie")
  if not ok then return nil, gateErr end
  if M.stirEntropy then M.stirEntropy("pair") end
  -- dg 4425-4431: awaria keygen -> status MSG_KEYGEN_FAIL, zero ramki
  local okK, r = pcall(function() return c.machine:clickPair() end)
  if not okK then
    M.setStatus(MSG_KEYGEN_FAIL, "error")
    return nil
  end
  if r and r.ok == false then
    M.setStatus("Nie wysłano: " .. humanizeSealReason(r.reason), "error")
    return nil
  end
  controlEcho.register(ctlKey("AAA"), { kind = "pair-offer", contactName = c.name })
  local sentRef = newSentRef{ contactName = c.name, ctrl = "pair-offer" }
  if r and r.frame then
    -- M7b-fix 1:1 rp (index.ts:4160): klik sam wysyla ramke (forceBearer
    -- "szept" — parowanie z osoba na lokacji); UI nie dobiera sie do
    -- ramki kontrolnej. Bez tego oferta ginela w warstwie UI.
    local sent = transport.sendFrameLines(c, r.frame, "AAA", "szept", sentRef)
    if not sent.ok then
      M.setStatus("Nie wysłano: " .. humanizeSealReason(sent.reason), "error")
      return nil
    end
  end
  -- dg 4449-4452 (fala 4.0.9/2): ZERO optymistycznego wpisu — sukces
  -- (historia + printGame) dopiero w onDelivered echa; tu status
  -- neutralny. Blad gry w trakcie wysylki obsluguje handleSendError
  -- (rollback maszyny + wpis) — port synchroniczny, flaga
  -- pairCtrlSendFailed z dg niepotrzebna.
  M.setStatus("Wysyłanie oferty parowania…", "info")
  return r and r.frame or nil
end

-- Swiadome anulowanie wlasnej oferty jest wylacznie lokalne: bez gateForms,
-- keygenu, ramki, echa, wpisu historii i jakiejkolwiek komendy do gry.
function M.doCancelPairOfferClick(c)
  if not c or not c.machine then return nil end
  local result = c.machine.cancelPairOffer()
  if not result or result.ok == false then
    M.setStatus(humanizeSealReason(result and result.reason), "error")
    return nil
  end
  M.setStatus("Anulowano własną ofertę parowania — nie wysłano żadnej komendy", "info")
  return true
end

function M.doAcceptClick(c)
  if not c or not c.machine then return nil end
  -- akceptacja parowania tez szeptem — symetrycznie z oferta (dg 4464)
  local ok, gateErr = M.gateForms(c, "szept", "parowanie")
  if not ok then return nil, gateErr end
  if M.stirEntropy then M.stirEntropy("accept") end
  -- dg 4472-4478: awaria keygen -> MSG_KEYGEN_FAIL; odmowa maszyny
  -- (brak oferty / self-pair / pierwszenstwo LO) -> "Nie wysłano: ..."
  local okK, r = pcall(function() return c.machine:clickAccept() end)
  if not okK then
    M.setStatus(MSG_KEYGEN_FAIL, "error")
    return nil
  end
  if r and r.ok == false then
    M.setStatus("Nie wysłano: " .. humanizeSealReason(r.reason), "error")
    return nil
  end
  controlEcho.register(ctlKey("AAA"), { kind = "pair-accept", contactName = c.name })
  local sentRef = newSentRef{ contactName = c.name, ctrl = "pair-accept" }
  if r and r.frame then
    -- M7b-fix 1:1 rp (index.ts:4211): akceptacja tez szeptem
    local sent = transport.sendFrameLines(c, r.frame, "AAA", "szept", sentRef)
    if not sent.ok then
      M.setStatus("Nie wysłano: " .. humanizeSealReason(sent.reason), "error")
      return nil
    end
  end
  c.desync = false -- akceptacja = nowa sesja, desync przestaje obowiazywac
  -- sukces (historia "Sparowano z X") dopiero w onDelivered echa (dg
  -- 4501); tu status neutralny.
  M.setStatus("Wysyłanie akceptacji parowania…", "info")
  return r and r.frame or nil
end

-- B6: klik "Odrzuc" w banerze oferty — kasuje oferte lokalnie i wysyla
-- PAIR_REJECT, zeby nadawca nie czekal w nieskonczonosc na akceptacje
-- (rp doRejectClick, index.ts:4510). Wysylka synchroniczna — blad gry
-- przychodzi osobnym triggerem po zakonczeniu funkcji (flaga
-- pairCtrlSendFailed z rp niepotrzebna).
function M.doRejectClick(c)
  if not c or not c.machine then return nil end
  local ok, gateErr = M.gateForms(c, "szept", "odrzucenie oferty")
  if not ok then return nil, gateErr end
  local m = c.machine
  if not m.incoming then return nil end -- oferta zniknela — cicho (rp)
  if M.stirEntropy then M.stirEntropy("reject") end
  m.clearIncomingOffer() -- baner znika od razu — nie czeka na echo (rp)
  controlEcho.register(ctlKey("AAA"), { kind = "pair-reject", contactName = c.name })
  local sentRef = newSentRef{ contactName = c.name, ctrl = "pair-reject" }
  -- M11 1:1 rp (index.ts:4525): odrzucenie szeptem, msgId "AAA"
  local frame = wire.buildPairRejectFrame()
  local sent = transport.sendFrameLines(c, frame, "AAA", "szept", sentRef)
  if not sent.ok then
    M.setStatus("Nie wysłano: " .. humanizeSealReason(sent.reason), "error")
    return nil
  end
  -- widocznosc w oknie gry + wpis w historii dopiero w onDelivered echa
  -- (dg 4537); tu status neutralny.
  M.setStatus("Wysyłanie odrzucenia oferty…", "info")
  return frame
end

-- Jedna sciezka zwalniania obrazu dla TTL, capa, WIPE i lokalnego delete.
-- Hook wiringu kasuje pliki w profilu; referencje RAM znikaja natychmiast.
local function purgeEntry(e)
  if type(e) ~= "table" then return end
  if e.image and type(M.onImagePurge) == "function" then
    pcall(M.onImagePurge, e.image)
  end
  e.payload = nil
  e.image = nil
end

-- Ramka v1 (123ABC) na drucie: protokoly rozdzielone, nie laczymy.
-- Wiadomosc do gracza werbatim z rp (spojne slowo "plugin" w UI).
function M.noteLegacyVersion(c)
  if not c or not c.history then return end
  wire.pushCapped(c.history, {
    kind = "system", dir = "in",
    text = "Rozmówca używa starszej wersji pluginu ArkSzept — zaktualizujcie go oboje",
    ts = os.time(),
  }, HISTORY_CAP, purgeEntry)
  persistContacts()
end

-- Kontrakt destrukturyzacji ramki: clickUnpair()/clickResetNotify()
-- zwracaja tabele {frame}; adapter bierze tylko ramke.
function M.doUnpairClick(c)
  if not c or not c.machine then return nil end
  if not M.gateForms(c, "szept", "usunięcie parowania") then return nil end
  if M.stirEntropy then M.stirEntropy("unpair") end
  -- destrukturyzacja 1:1 rp: ramka UNPAIR szyfrowana PRZED teardown
  -- kluczy (inwariant 5.5 wymuszony przez silnik)
  local frame = c.machine:clickUnpair().frame
  if frame then
    local msgId = M.msgIdOfFrame(frame)
    controlEcho.register(ctlKey(msgId), { kind = "unpair", contactName = c.name })
    local sentRef = newSentRef{ contactName = c.name, ctrl = "unpair" }
    -- M7b-fix 1:1 rp (index.ts:4248): UNPAIR szyfrowany PRZED teardown
    -- kluczy wylatuje na drut; ramka zwracana tylko dla kontraktu.
    local sent = transport.sendFrameLines(c, frame, msgId, nil, sentRef)
    if not sent.ok then
      M.setStatus("Nie wysłano: " .. humanizeSealReason(sent.reason), "error")
      return nil
    end
  end
  -- dg 4566-4574: wpis + status + kasowanie desync po wysylce
  M.appendHistory(c, { ts = os.time(), dir = "info", kind = "info",
    text = "Parowanie usunięte — klucze sesji skasowane" })
  M.setStatus("Parowanie usunięte", "info")
  c.desync = false
  return frame
end

function M.doResetNotifyClick(c)
  if not c or not c.machine then return nil end
  if not M.gateForms(c, "szept", "naprawa szyfrowania") then return nil end
  if M.stirEntropy then M.stirEntropy("reset") end
  -- rp doResetNotifyClick: rejestr echa kontrolnego, bez lastSentRef
  -- (reset nie ma wpisu w CTRL_ERROR_MSGS; blad gry nie jest do niego
  -- przypisywany — rp index.ts:4267-4277)
  controlEcho.register(ctlKey("AAA"), { kind = "reset", contactName = c.name })
  -- M7b-fix 1:1 rp (index.ts:4282): reset-notify tez sam wylatuje
  local frame = c.machine:clickResetNotify().frame
  if frame then
    local sent = transport.sendFrameLines(c, frame, "AAA")
    if not sent.ok then
      M.setStatus("Nie wysłano: " .. humanizeSealReason(sent.reason), "error")
      return nil
    end
  end
  -- dg 4598-4605: wpis + status + kasowanie desync po wysylce
  M.appendHistory(c, { ts = os.time(), dir = "info", kind = "info",
    text = "Wysłano żądanie naprawy — sparuj ponownie" })
  M.setStatus("Wysłano żądanie naprawy", "info")
  c.desync = false
  return frame
end

-- rp canAcceptOffer (index.ts:4023): oferta przychodzaca jest warunkiem;
-- test pierwszenstwa HI tylko przy skrzyzowaniu. m.incoming to tablica
-- bajtow pub (nie rekord) — dostep .pub wywalal porownanie.
function M.canAcceptOffer(c)
  if not c or not c.machine then return false end
  local m = c.machine
  if not m.incoming then return false end
  if m.state == "oczekuje" and m.pendingCount() > 0 then
    local own = m.pending[m.pendingCount()].pub
    return wire.compareBytes(own, m.incoming) > 0
  end
  return true
end

local function framePlain(r)
  if type(r) ~= "table" then return nil end
  return r.frame
end

-- Ramka kontrolna 123ABD (oferta/akceptacja/reset-notify) — rp 1479-1538.
function M.handleControlFrame2(c, pub, frame)
  if not c or not c.machine or not frame then return end
  local m = c.machine
  -- rozstrzyganie po RODZAJU ramki (rp handleControlFrame2 1:1), nie po
  -- stanie maszyny — ACCEPT do stanu "oczekuje" byl obslugiwany jak oferta
  -- i parowanie nigdy nie dochodzilo (blokada wykryta smoke M7a2 E2E).
  if frame.kind == "offer" then
    -- M7a2: oferta obslugiwana w kazdym stanie (rxOffer sam rozpoznaje
    -- skrzyzowanie/re-pair); w P notka zamiast automatycznego re-pair
    local r = m.rxOffer(pub, frame.caps)
    -- dg 1568-1573: wpis info/info (appendHistory liczy unseen)
    M.appendHistory(c, { ts = os.time(), dir = "info", kind = "info",
      text = "Oferta parowania od " .. tostring(c.name) })
    -- B5: widocznosc w oknie gry — bez wskazowki "/arkszept" (logi)
    if M.printGame then
      M.printGame(c.name .. " zaprasza Cię do tajemniczej rozmowy")
    end
    -- dg 1576-1583: przy skrzyzowaniu bez pierwszenstwa — drugi wpis
    if r.crossed and not r.canAccept then
      M.appendHistory(c, { ts = os.time(), dir = "info", kind = "info",
        text = "Obie strony wysłały ofertę naraz — poczekaj, aż rozmówca zaakceptuje Twoją." })
    end
    return
  end
  if frame.kind == "accept" then
    local r = m.rxAccept(pub, frame.echo, frame.caps)
    if r.kind == "ignored" then return end
    -- B5: widocznosc w oknie gry (strona nadawcy oferty)
    if M.printGame then
      M.printGame(c.name .. " przyjmuje zaproszenie do tajemniczej rozmowy")
    end
    c.desync = false -- nowa sesja = synchronizacja odbudowana (rp)
    -- dg 1593-1607: wpis info (success / repaired info) + status tylko
    -- dla aktywnej rozmowy (isActiveContact = zgodnosc nazwy, dg 1376)
    local txt = r.kind == "repaired"
      and ("Ponowne parowanie z " .. tostring(c.name)
        .. " — porównaj kod bezpieczeństwa (weryfikacja skasowana)")
      or ("Sparowano z " .. tostring(c.name)
        .. " — porównaj kod bezpieczeństwa")
    M.appendHistory(c, { ts = os.time(), dir = "info",
      kind = r.kind == "repaired" and "info" or "success", text = txt })
    if M.isActiveContact and M.isActiveContact(c) then
      M.setStatus("Sparowano z " .. tostring(c.name)
        .. " — porównaj kod bezpieczeństwa", "success")
    end
    return
  end
  if frame.kind == "reject" then
    -- B6: jawne odrzucenie oferty — kasuje NADAWCE jego oczekujaca
    -- oferte (rp handleControlFrame2, index.ts:1612-1624)
    local r = m.rxReject()
    if r.kind == "ignored" then return end -- guard anty-spam
    if M.printGame then
      M.printGame(c.name .. " odrzuca zaproszenie do tajemniczej rozmowy")
    end
    -- dg 1616-1622: wpis info/info (liczy unseen przez appendHistory)
    M.appendHistory(c, { ts = os.time(), dir = "info", kind = "info",
      text = "Odrzucono ofertę parowania przez " .. tostring(c.name) })
    return
  end
  if frame.kind == "reset" then
    local r = m.rxResetNotify()
    if r.kind == "noop" then return end
    c.desync = false -- rozmowca skasowal stan — desync przestaje obowiazywac
    -- dg 1626-1631: wpis info/info
    M.appendHistory(c, { ts = os.time(), dir = "info", kind = "info",
      text = "Rozmówca naprawił szyfrowanie — parowanie i klucze skasowane, sparujcie ponownie" })
    return
  end
end

-- Desync = nasze sas nie zgadza sie z sas rozmowcy (rp reportDesync, 1542).
function M.reportDesync(c)
  -- B5/D2: notka fail-open na ekranie gry (rp printGame, index.ts:1641)
  if M.printGame then
    -- Jedna linia: brzmienie katalogowe F1 znak w znak (dg index.ts:1519,
    -- www arkszept_logic.js:983) — runtime identyczny.
    M.printGame("arkszept: nie można odszyfrować szeptu — klucze obu stron się rozminęły; kliknij „Napraw szyfrowanie” i sparuj ponownie")
  end
  if not c then return end
  c.desync = true -- zrodlo banera desync (strefa 2), RAM-only
  -- dg 1645-1650: wpis info/error z tekstem banera
  M.appendHistory(c, { ts = os.time(), dir = "info", kind = "error",
    text = "Nie można odszyfrować wiadomości — klucze obu stron się rozminęły. Kliknij „Napraw szyfrowanie” i sparuj ponownie." })
  -- dg 1653-1655: status tylko dla aktywnej rozmowy
  if M.isActiveContact and M.isActiveContact(c) then
    M.setStatus("Klucze obu stron się rozminęły — kliknij „Napraw szyfrowanie”", "error")
  end
end

-- Usuniecie przychodzacej wiadomosci (tombstone, rp 1450-1474).
function M.deleteIncoming(c, msgId, epoch)
  if not c or not c.history then return end
  for i = 1, #c.history do
    local h = c.history[i]
    if h.dir == "in" and h.msgId == msgId then
      if epoch and h.epoch and h.epoch ~= epoch then return end
      h.kind = "deleted"
      h.text = "Rozmówca usunął wiadomość"
      h.payload = nil
      c.unseenCount = math.min(c.unseenCount or 0, #c.history)
      return
    end
  end
end

-- Odcisk epoki sesji w hex (F10): wpisy z poprzedniego parowania maja
-- inny fp8 i nie podlegaja zdalnemu kasowaniu (adaptacja sessionFp z rp).
function M.epochOf(c)
  local fp = c and c.machine and c.machine.fp8
  if type(fp) ~= "table" then return nil end
  local parts = {}
  for i = 1, #fp do parts[i] = string.format("%02x", fp[i] or 0) end
  return table.concat(parts)
end

-- rp appendHistory (index.ts:3726): wpis + licznik niewidzianych, gdy
-- rozmowy nie ogladamy (adaptacja M12a: brak API scrolla minikonsoli —
-- "ogladana" = aktywna + panel otwarty + bez modala; hook podpina ui).
function M.appendHistory(c, msg)
  wire.pushCapped(c.history, msg, HISTORY_CAP, purgeEntry)
  if not (M.isConversationVisible and M.isConversationVisible(c)) then
    c.unseenCount = (c.unseenCount or 0) + 1
  end
  persistContacts()
  if M.onHistoryChanged then M.onHistoryChanged(c) end
end

-- Formy (dopełniacz/dopełniacz?) — rp gateForms/missingForms:
-- szept wymaga dopełniacza (komu? -> odmiana kogo?), telepatia dopełniacza,
-- czyli missingForms zwraca brakujące formy dla danego kanału.
function M.missingForms(c, channel)
  local missing = {}
  if channel == "szept" and (not c or not c.dative or c.dative == "") then
    missing[#missing + 1] = "celownik"
  end
  if (channel == "telepatia" or channel == "tele") and (not c or not c.genitive or c.genitive == "") then
    missing[#missing + 1] = "dopełniacz"
  end
  return missing
end

-- rp gateForms (index.ts:1290-1300): wpis w historii (info/error) + status,
-- zwrot false z komunikatem dla wywolujacego. Wariant czysty (bez skutkow)
-- dla nog multicastu: missingForms wprost (dg nie bramkuje nog gateForms).
function M.gateForms(c, channel, context)
  local missing = M.missingForms(c, channel)
  if #missing == 0 then return true, nil end
  local msg = string.format(MISSING_FORMS, tostring(c and c.name or "?"),
    table.concat(missing, ", "), context or channel)
  M.appendHistory(c, { ts = os.time(), dir = "info", kind = "error", text = msg })
  M.setStatus(msg, "error")
  return false, msg
end

-- dg pairTooltip (index.ts:4011-4021): desync > sparowany > reszta.
function M.pairTooltip(c)
  if not c or not c.machine then return "" end
  if c.desync then return "Wygeneruj nowe klucze i przywróć szyfrowanie" end
  if c.machine.state == "sparowany" then
    return "Wygeneruj nowe klucze szyfrowania (stare przestaną działać)"
  end
  return "Ustal szyfrowane połączenie z tym kontaktem"
end

-- Wiadomosc wyswietlana w historii / powiadomieniach wychodzacych.
local function noticeText(c, payload, incoming)
  if incoming then
    return wire.noticeIncoming(c and c.name or "", payload)
  end
  return wire.noticeEcho(c and c.name or "", payload)
end

M.noticeText = noticeText

-- Helper komendy szeptu (parowanie z wire.lua: naglowek komendy,
-- ramka idzie liniami za nim). Celownik z form, fallback nazwa.
function M.whisperCommand(c)
  local target = (c and c.dative and c.dative ~= "") and c.dative
    or (c and c.name) or ""
  return "szepcz " .. target
end

-- Odczyt nazwy gracza (M4-D1): leniwe użycie gmcp.Char.Name;
-- fallback _wspolny + komunikat do konsoli.
local playerNameCached = nil

function M.playerName()
  if playerNameCached then return playerNameCached end
  local name = nil
  local gmcpRaw = rawget(_G, "gmcp")
  if type(gmcpRaw) == "table" and gmcpRaw.Char and gmcpRaw.Char.Name then
    name = gmcpRaw.Char.Name.name
  end
  if type(name) == "string" and name ~= "" then
    playerNameCached = name
    return name
  end
  print("arkszept: brak gmcp.Char.Name — używam nazwy tymczasowej (_wspolny)")
  playerNameCached = "_wspolny"
  return playerNameCached
end

-- ======================= A1/A2: echa i kontrolki =======================

-- Zegar milisekundowy (okno SEND_ERROR_WINDOW_MS). Adaptacja (M4-D6):
-- rp ma Date.now(); getEpoch() w Mudlecie zwraca sekundy z ulamkiem.
function M.nowMs()
  if type(getEpoch) == "function" then return getEpoch() * 1000 end
  return os.time() * 1000
end

-- msgId ramki MSG = dolne 15 bitow licznika (rp msgIdOfMsgFrame); ramki
-- poza sesja (PAIR_*, WIPE, UNPAIR, DELETE bez licznika) ida z "AAA".
function M.msgIdOfFrame(frame)
  local parsed = wire.parseFrame2(frame)
  if parsed and parsed.type == "msg" and parsed.counter then
    return wire.msgIdFromCounter(parsed.counter)
  end
  return "AAA"
end

-- Timery wysylek i kontrolek: rp window.setTimeout; Mudlet tempTimer.
local function later(fn, ms)
  if type(tempTimer) ~= "function" then return nil end
  return tempTimer(ms / 1000.0, fn)
end
local function sooner(id)
  if id ~= nil and type(killTimer) == "function" then
    pcall(killTimer, id)
  end
end

-- Tabela kontaktow wstrzykiwana przez wiring (logic nie moze require'owac
-- wiring — cykl zaleznosci; wiring.bootstrap ustawia logic.contacts).
M.contacts = nil

local function findContactByName(name)
  for _, c in ipairs(M.contacts or {}) do
    if c.name == name then return c end
  end
  return nil
end
M.findContactByName = findContactByName

-- Lookup case-insensitive po nazwie (rp findContactCi, index.ts:2271):
-- jawne szepty od kontaktu (gra kapitalizuje forme) lustrowane do
-- popupu musza trafic na istniejacy kontakt, nie na duplikat.
function M.findContactCi(name)
  local lc = string.lower(tostring(name or ""))
  for _, c in ipairs(M.contacts or {}) do
    if string.lower(c.name) == lc then return c end
  end
  return nil
end

-- indeks odwrotny dla echa zdalnego: dopełniacz z linii gry -> kontakty
-- (kolizje form sa legalne; rozstrzyga je krypto w petli D4).
local function findByGenitive(genitive)
  local lc = string.lower(tostring(genitive or ""))
  local out = {}
  for _, c in ipairs(M.contacts or {}) do
    if c.genitive and c.genitive ~= "" and c.genitive == lc then
      out[#out + 1] = c
    end
  end
  return out
end

-- miejscownik — druga legalna forma celu echa ("szepczesz do kogo/czego").
local function findByDative(dative)
  local lc = string.lower(tostring(dative or ""))
  local out = {}
  for _, c in ipairs(M.contacts or {}) do
    if c.dative and c.dative ~= "" and c.dative == lc then
      out[#out + 1] = c
    end
  end
  return out
end

-- A1: klucz pending dla msgId z echa. Najpierw proba rozpoznania
-- wlasciciela po dopełniaczu/miejscowniku celu z linii echa; gdy sie nie
-- uda — skan kluczy po sufiksie ":msgId", ale wylacznie gdy trafienie
-- jest jedno (wieloznacznosc = brak rozstrzygniecia, oczekiwanie wygasa
-- timeoutem).
local function resolvePendingKey(msgId, echoTarget)
  local lc = string.lower(tostring(echoTarget or ""):gsub("^%s+", ""):gsub("%s+$", ""))
  local owner = nil
  for _, c in ipairs(findByGenitive(lc)) do owner = c.name end
  if not owner then
    for _, c in ipairs(findByDative(lc)) do owner = c.name end
  end
  if owner then return pendingKey(owner, msgId) end
  local hits = {}
  for k in pairs(pendingSends) do
    if string.sub(k, -4) == ":" .. msgId then hits[#hits + 1] = k end
  end
  if #hits == 1 then return hits[1] end
  return nil
end

-- Klucz per kontakt — "nazwa:msgId" (nazwy bez ":", NAME_RE). msgId = 15
-- bitow licznika, wspoldzielone miedzy rozmowami; bez nazwy echo jednej
-- rozmowy kasowaloby oczekujaca wysylke drugiej w tym samym ticku.
function pendingKey(name, msgId)
  return name .. ":" .. msgId
end
M.pendingKey = pendingKey

-- A2: namespace ramek kontrolnych — "ctl:" odcina zderzenie identyfikatora
-- kontrolki z kluczem "nazwa:msgId" pendingSends (te same 3 znaki msgId).
function ctlKey(id)
  return "ctl:" .. tostring(id)
end
M.ctlKey = ctlKey

-- Wpis oczekujacej wysylki tekstu: "nazwa:msgId" -> rekord echa.
pendingSends = {}

-- Status liniowy panelu: hook nadpisywany przez ui (M5b/M5c podpina
-- renderery); domyslnie cichy — logika nie zna powierzchni.
function M.setStatus(text, kind) end
M.statusKind = nil

-- echa ramek kontrolnych (PAIR_*, WIPE, UNPAIR, RESET_NOTIFY): echo
-- serwera = "dostarczone do serwera". Plugin nigdy nie odpowiada na
-- odebrane ramki (rp controlEcho, index.ts:764-850).
controlEcho = wire.newEchoTracker{
  timeoutMs = SEND_ECHO_TIMEOUT_MS,
  setTimeoutFn = later,
  clearTimeoutFn = sooner,
  onDelivered = function(meta)
    if meta and meta.kind == "mc-del-leg" then
      -- C2: echo DELETE nogi = odbiorca dostal zadanie kasowania;
      -- noga oznaczona "usunięto", wpis znika gdy wszystkie dostarczone
      -- nogi oznaczono (mcDelLegDelivered)
      M.mcDelLegDelivered(meta)
      if meta.resolve then meta.resolve(true) end
    elseif meta and meta.kind == "del" then
      -- Wpis zniknal po transporcie. Echo jedynie zamyka korelacje;
      -- nie wolno tu ponownie usunac wpisu przywroconego po bledzie.
      M.setStatus("Usunięto u rozmówcy — dostarczono do serwera", "success")
      if meta.resolve then meta.resolve(true) end
    elseif meta and meta.kind == "wipe" then
      M.setStatus("Wysłano żądanie wyczyszczenia — dostarczono do serwera", "success")
    elseif meta and meta.kind == "pair-offer" then
      -- fala 4.0.9/2 (dg 797-816): echo = dopiero teraz wiemy, ze oferta
      -- wyszla. Historia + printGame przeniesione z doPairClick.
      local host = meta.contactName and findContactByName(meta.contactName) or nil
      if host then
        M.appendHistory(host, { ts = os.time(), dir = "info", kind = "info",
          text = "Wysłano ofertę parowania dla " .. meta.contactName })
        -- B5: parowanie widoczne tez w oknie gry — zamkniety panel inaczej
        -- ukrywa caly flow (rp index.ts:811)
        if M.printGame then
          M.printGame("Wysłano zaproszenie do tajemniczej rozmowy dla "
            .. meta.contactName)
        end
      end
      M.setStatus("Wysłano ofertę parowania dla "
        .. tostring(meta.contactName or "?") .. " — dostarczono do serwera", "success")
    elseif meta and meta.kind == "pair-accept" then
      -- 1e (dg 817-829): wpis z imieniem + status — sukces dopiero na
      -- echo, nie optymistycznie w doAcceptClick
      local host = meta.contactName and findContactByName(meta.contactName) or nil
      if host then
        M.appendHistory(host, { ts = os.time(), dir = "info", kind = "success",
          text = "Sparowano z " .. meta.contactName
            .. " — porównaj kod bezpieczeństwa" })
      end
      M.setStatus("Sparowano z " .. tostring(meta.contactName or "?")
        .. " — porównaj kod bezpieczeństwa", "success")
    elseif meta and meta.kind == "pair-reject" then
      -- B6: widocznosc po stronie odrzucajacej dopiero na echo
      -- (symetria z pair-offer) — rp index.ts:829-843
      local host = meta.contactName and findContactByName(meta.contactName) or nil
      if host then
        -- dg 833-838: wpis info/info
        M.appendHistory(host, { ts = os.time(), dir = "info", kind = "info",
          text = "Odrzucono ofertę parowania od " .. meta.contactName })
        if M.printGame then
          M.printGame("Odrzucasz zaproszenie do tajemniczej rozmowy od "
            .. meta.contactName)
        end
      end
      M.setStatus("Odrzucono ofertę parowania od "
        .. tostring(meta.contactName or "?") .. " — dostarczono do serwera", "info")
    else
      M.setStatus("Żądanie dostarczone do serwera", "success")
    end
  end,
  onTimeout = function(meta)
    if meta and meta.kind == "mc-del-leg" then
      -- C2: brak echa DELETE nogi — noga nietknieta, status + retry
      M.setStatus("Niedoręczono usunięcie do " .. tostring(meta.contactName or "?"), "error")
      if meta.resolve then meta.resolve(false) end
    elseif meta and meta.kind == "del" then
      -- fala D: brak echa DELETE 1:1 — wpis zostaje, status + retry
      M.setStatus("Niedoręczono usunięcie do " .. tostring(meta.contactName or "?")
        .. " (brak potwierdzenia z serwera)", "error")
      if meta.resolve then meta.resolve(false) end
    elseif meta and meta.kind == "wipe" then
      M.setStatus("Wysłano żądanie wyczyszczenia (brak potwierdzenia z serwera)", "info")
    elseif meta and meta.kind == "pair-offer" then
      -- fala 4.0.9/2 (dg 864-877): brak echa — oferta moze dojsc, wiec
      -- maszyna zostaje w "oczekuje"; wpis w historii + status z imieniem
      local host = meta.contactName and findContactByName(meta.contactName) or nil
      if host then
        M.appendHistory(host, { ts = os.time(), dir = "info", kind = "error",
          text = "Oferta parowania nie dotarła do " .. meta.contactName
            .. " — spróbuj ponownie" })
      end
      M.setStatus("Wysłano ofertę parowania dla "
        .. tostring(meta.contactName or "?") .. " (brak potwierdzenia z serwera)", "info")
    elseif meta and meta.kind == "pair-accept" then
      -- dg 878-890: maszyna juz zrobila lokalny rekey — bez rollbacku
      -- (desync); wpis kaze ponowic "Sparuj"
      local host = meta.contactName and findContactByName(meta.contactName) or nil
      if host then
        M.appendHistory(host, { ts = os.time(), dir = "info", kind = "error",
          text = "Akceptacja parowania nie dotarła do " .. meta.contactName
            .. " — spróbuj ponownie (Sparuj)" })
      end
      M.setStatus("Sparowano z " .. tostring(meta.contactName or "?")
        .. " — porównaj kod bezpieczeństwa (brak potwierdzenia z serwera)", "info")
    elseif meta and meta.kind == "pair-reject" then
      -- B6: rp index.ts:891
      M.setStatus("Odrzucono ofertę parowania od "
        .. tostring(meta.contactName or "?") .. " (brak potwierdzenia z serwera)", "info")
    else
      M.setStatus("Żądanie wysłane (brak potwierdzenia z serwera)", "info")
    end
  end,
}
M.controlEcho = controlEcho

-- echa fragmentow jednej wiadomosci: notka "Szepczesz do X..." tylko za
-- pierwszym echem, pozostale echa tego msgId znikaja cicho (RAM-only, TTL).
noticedEchoes = wire.newTtlSet{
  ttlMs = ECHO_NOTICE_TTL_MS,
  setTimeoutFn = later,
  clearTimeoutFn = sooner,
}
M.noticedEchoes = noticedEchoes

-- Rejestr wszystkich swiadomych komend (rp SendErrorTracker). Blad gry bez
-- adresata wybiera najstarsza komende danego nosnika, nie ostatnia operacje.
sendErrors = wire.newSendErrorTracker{
  timeoutMs = SEND_ERROR_WINDOW_MS,
  now = function() return M.nowMs() end,
}
M.sendErrors = sendErrors
lastSentRef = nil
lastSentAt = 0

function newSentRef(ref)
  ref.sendErrors = sendErrors
  lastSentAt = M.nowMs()
  lastSentRef = ref
  return ref
end

function noteSent(contactName, entry, mcLeg)
  local ref = newSentRef{ contactName = contactName, entry = entry, mcLeg = mcLeg }
  persistContacts()
  return ref
end

-- fala D: statusy bledu gry per akcja kontrolna (ctrl w lastSentRef) —
-- atrybucja nigdy nie spada na ostatnia wysylke tekstu.
-- M11: pair-offer/pair-accept maja dedykowane galezie w handleSendError
-- (rollback maszyny + wpis w historii, rp index.ts:1875-1916) — w tabeli
-- zostaje tylko pair-reject (rp CTRL_ERROR_MSGS, index.ts:1849-1856).
-- Teksty 1:1 z dg (wersja z " do ", index.ts:1849-1856).
local CTRL_ERROR_MSGS = {
  ["del"] = "Niedoręczono usunięcie do ",
  ["wipe"] = "Niedoręczono wyczyszczenie do ",
  ["unpair"] = "Niedoręczono usunięcie parowania do ",
  ["pair-reject"] = "Niedoręczono odrzucenie parowania do ",
}
M.CTRL_ERROR_MSGS = CTRL_ERROR_MSGS

local SEND_ERROR_MSGS = {
  generic = "Niedoręczono — sprawdź formy kontaktu (menu ⋮ → Edytuj kontakt) i czy rozmówca jest w grze",
  offline = "Niedoręczono — rozmówca niedostępny (offline?)",
  inactive = "Niedoręczono — telepatia nie działa (przełącz nośnik na szept)",
}
M.SEND_ERROR_MSGS = SEND_ERROR_MSGS

-- Blad gry po wlasnej wysylce (okno SEND_ERROR_WINDOW_MS). Wpis od razu
-- "niedostarczono" (bez czekania na timeout echa); poza oknem — zero
-- reakcji. Zwraca true gdy blad przypisany (linia zjedzona przez gag).
function M.handleSendError(errKind, bearer)
  local sentRef = sendErrors.matchError(bearer or "szept")
  if not sentRef then return false end
  lastSentRef = sentRef
  sentRef.failed = true
  local contactName = sentRef.contactName
  local entry = sentRef.entry
  local mcLeg = sentRef.mcLeg
  local ctrl = sentRef.ctrl
  local resolve = sentRef.resolve
  lastSentRef = nil -- jednorazowe: kolejny blad = kolejna komenda
  if ctrl == "del-leg" then
    -- C2: blad gry przy DELETE per noga — NIE ruszamy statusu nogi
    -- wysylki (noga zostaje delivered), tylko dedykowany status
    M.setStatus("Niedoręczono usunięcie do " .. tostring(contactName), "error")
    if resolve then resolve(false) end
    return true
  end
  -- M11 1:1 rp (index.ts:1875-1899): blad gry przy wysylce oferty
  -- ("Szepnij komu co?" = brak celu na lokacji). Rollback maszyny
  -- (symetria rxReject) — inaczej kontakt wisialby w "oczekuje" po
  -- ofercie, ktora w ogole nie wyszla. Echo "AAA" wyrejestrowane —
  -- serwer ramki nie przyjal, timeout echa nie wolno nadpisac statusu.
  if ctrl == "pair-offer" then
    local c = findContactByName(contactName)
    if c and c.machine then
      c.machine:clickPairFailed()
      -- dg 1885-1890: wpis info/error
      M.appendHistory(c, { ts = os.time(), dir = "info", kind = "error",
        text = "Oferta parowania nie dotarła do " .. tostring(contactName)
          .. " — spróbuj ponownie" })
    end
    controlEcho.discard(ctlKey("AAA"))
    M.setStatus("Oferta parowania nie dotarła do " .. tostring(contactName)
      .. " — spróbuj ponownie", "error")
    return true
  end
  if ctrl == "pair-accept" then
    -- BEZ rollbacku maszyny: clickAccept juz zrobil lokalny rekey —
    -- cofniecie stanu zostawiloby lokalnie "sparowany" kontakt bez
    -- wiedzy drugiej strony (desync). Wpis kaze ponowic "Sparuj"
    -- (rp index.ts:1900-1916).
    local c = findContactByName(contactName)
    if c then
      -- dg 1904-1909: wpis info/error
      M.appendHistory(c, { ts = os.time(), dir = "info", kind = "error",
        text = "Akceptacja parowania nie dotarła do " .. tostring(contactName)
          .. " — spróbuj ponownie (Sparuj)" })
    end
    controlEcho.discard(ctlKey("AAA"))
    M.setStatus("Akceptacja parowania nie dotarła do " .. tostring(contactName)
      .. " — spróbuj ponownie (Sparuj)", "error")
    return true
  end
  -- Pozostale akcje kontrolne maja dedykowany status. Blad DELETE cofa
  -- wylacznie optymistyczne usuniecie tej operacji, na pierwotnej pozycji.
  if ctrl and CTRL_ERROR_MSGS[ctrl] then
    if ctrl == "del" then
      local c = findContactByName(contactName)
      if c and entry and sentRef.entryRemovedByDelete then
        local present = false
        for _, item in ipairs(c.history or {}) do
          if item == entry then present = true break end
        end
        if not present then
          local index = sentRef.entryIndex
          if type(index) ~= "number" or index < 1 then index = #c.history + 1 end
          table.insert(c.history, math.min(index, #c.history + 1), entry)
          sentRef.entryRemovedByDelete = false
          persistContacts()
        end
      end
      controlEcho.discard(ctlKey(sentRef.msgId or "AAA"))
    end
    M.setStatus(CTRL_ERROR_MSGS[ctrl] .. tostring(contactName), "error")
    if resolve then resolve(false) end
    return true
  end
  if mcLeg then
    -- U3: multicast (M6) — blad dotyczy biezacej nogi; powod w wierszu
    -- statusu dymka, bez wpisu w historii (dg 1936-1945)
    mcLeg.status = "failed"
    mcLeg.reason = MC_ERROR_REASONS[errKind] or MC_ERROR_REASONS.generic
    if entry then M.mcAggregate(entry) end
  elseif entry then
    entry.status = "failed"
  end
  -- zgas timeout echa, jesli wpis byl sledzony
  for id, p in pairs(pendingSends) do
    if p.entry == entry then
      sooner(p.timer)
      pendingSends[id] = nil
      if p.viewName then contactName = p.viewName end
      if p.onDone then
        p.onDone(p.mcLeg and { name = p.mcLeg.name, reason = p.mcLeg.reason } or nil)
      end -- kolejka szeregowa U3 (M6)
    end
  end
  local msg = SEND_ERROR_MSGS[errKind] or SEND_ERROR_MSGS.generic
  local c = findContactByName(contactName)
  if c and not mcLeg then
    wire.pushCapped(c.history, { ts = os.time(), dir = "info", kind = "error", text = msg }, HISTORY_CAP, purgeEntry)
  end
  persistContacts()
  -- Multicast ma juz zbiorczy powod per noga; komunikat 1:1 nie moze go przykryc.
  if not mcLeg then M.setStatus(msg, "error") end
  return true
end

-- bearer: "szept" (echo "Szepczesz do X:") albo "telepatia" (echo
-- "Myslisz do X:") — rozni sie tylko notka; dopasowanie po markerze
-- ramki jest wspolne. Zwraca "hide" (linia zjedzona: kontrolka/pending/
-- powtorny fragment), "keep" (zwykla linia) albo "keep-foreign"
-- (rozpoznany marker bez pending: widoczny w grze, bez wpisu historii).
-- B5: notka zamiast echa szyfrogramu (rp index.ts:2025; raz na msgId,
-- echa kolejnych fragmentow znikaja cicho — noticedEchoes)
local function echoNotice(medium, echoTarget)
  if not M.printGame then return end
  local tgt = tostring(echoTarget or ""):gsub("^%s+", ""):gsub("%s+$", "")
  M.printGame(medium == "telepatia" and wire.noticeTelepathyEcho(tgt)
    or wire.noticeEcho(tgt))
end

function M.handleEcho(echoTarget, payload, medium)
  local tRaw = tostring(payload or ""):gsub("^%s+", ""):gsub("%s+$", "")
  sendErrors.matchEcho{
    payload = tRaw, recipient = echoTarget or "", bearer = medium or "szept",
  }
  local tUpper = string.upper(tRaw)
  if string.sub(tUpper, 1, 6) ~= wire.MARKER2 then return "keep" end
  if #tUpper >= 9 then
    local msgId = string.sub(tUpper, 7, 9)
    -- echo ramki kontrolnej (PAIR_*, WIPE, UNPAIR, RESET_NOTIFY):
    -- serwer przyjal — status delivered, linia znika
    if controlEcho.matchEcho(ctlKey(msgId)) then
      noticedEchoes.add(msgId)
      return "hide"
    end
    -- A1: kontrolka PRZED pendingSends i klucz per kontakt — zderzenie
    -- dwoch rozmow na tym samym msgId obsluguje resolvePendingKey
    local pKey = resolvePendingKey(msgId, echoTarget)
    local pending = pKey and pendingSends[pKey] or nil
    if pending and pKey then
      sooner(pending.timer)
      pendingSends[pKey] = nil
      if pending.mcLeg then
        -- U3: noga multicastu rozstrzyga sie per odbiorca (M6)
        pending.mcLeg.status = "delivered"
      else
        pending.entry.status = "delivered"
      end
      echoNotice(medium, echoTarget) -- B5
      if pending.onDone then pending.onDone() end -- kolejka szeregowa M6
      persistContacts()
      return "hide"
    end
    -- pierwszy fragment — notka; kolejne znikaja cicho do konca TTL
    if noticedEchoes.has(msgId) then return "hide" end
    noticedEchoes.add(msgId)
  end
  return "keep-foreign"
end

-- Usun wpis lokalnie (F10): ciche usuniecie z historii, clamp licznika.
removeEntry = function(c, e)
  for i = #c.history, 1, -1 do
    if c.history[i] == e then
      purgeEntry(table.remove(c.history, i))
      break
    end
  end
  c.unseenCount = math.min(c.unseenCount or 0, #c.history)
  persistContacts()
end
M.removeEntry = removeEntry -- F10: UI "Usuń u siebie" (rp removeEntry)

-- --- Znikajace wiadomosci (F9, rp index.ts revealTimed/sweepExpired) ---

-- Klik w placeholder: odsłonięcie treści; odliczanie startuje dopiero
-- teraz (AFK-safe); wlasne kopie licza od wyslania i tego nie uzywaja.
function M.revealTimed(c, e)
  if not e or e.revealed or not e.ttlSec then return end
  e.revealed = true
  e.expiresAt = M.nowMs() + e.ttlSec * 1000
  persistContacts()
end

-- Sweep wygaslonych wpisow (rp sweepExpired): ciche usuniecie, clamp
-- licznika nieprzeczytanych, zwolnienie payloadu. Adaptacja D6: rp
-- robi revokeImageUrl na blob URL — port nie ma blob URL (obrazy = M9),
-- wiec zwalniamy referencje payload/image wpisu. Zwraca liczbe usunietych.
function M.sweepExpired(now)
  now = now or M.nowMs()
  local removed = 0
  for _, c in ipairs(M.contacts or {}) do
    if c.history then
      local before = #c.history
      for i = #c.history, 1, -1 do
        local e = c.history[i]
        if e.expiresAt and e.expiresAt <= now and not e.voice then
          purgeEntry(e)
          table.remove(c.history, i)
          removed = removed + 1
        end
      end
      if #c.history ~= before then
        c.unseenCount = math.min(c.unseenCount or 0, #c.history)
      end
    end
  end
  if removed > 0 then persistContacts() end
  return removed
end

-- --- Reakcje (U6): helper bramkowany szyfrowaniem (rendering = M6) ---
-- rp canReact 1:1: licznik ramki, kierunek in/out, epoka sesji,
-- aktywna sesja, encryptOut (U7a: reakcje = ramki szyfrowane), caps bit4.
function M.canReact(c, e)
  if not e or e.counter == nil then return false end
  if e.dir ~= "in" and e.dir ~= "out" then return false end
  if not c or not c.machine then return false end
  if e.epoch ~= M.epochOf(c) then return false end
  if not sessionActive(c.machine.session) then return false end
  if c.encryptOut == false then return false end -- U7a
  return math.floor((c.machine.peerCaps or 0) / 16) % 2 == 1
end

local deletingEntries = {} -- guard: jeden delete 1:1 w locie na wpis

-- "Usun u obu stron" (F10): wpis znika lokalnie po skutecznym
-- transporcie DELETE. Nie jest to potwierdzenie usunięcia przez rozmówce.
-- Rozpoznany błąd tej operacji albo porazka sendFrameLines zachowuje wpis.
function M.doDeleteRemote(c, e, done)
  if not c or not e or not c.machine then
    if done then done(false) end
    return
  end
  if deletingEntries[e] then return end
  deletingEntries[e] = true
  local finished = false
  local finish = function(ok)
    if finished then return end
    finished = true
    deletingEntries[e] = nil
    if done then done(ok) end
  end
  local inner = wire.buildDeleteInner({ e.counter })
  local sealed = c.machine.session.seal(inner)
  if not sealed.ok then
    M.setStatus("Błąd szyfrowania: " .. tostring(sealed.reason), "error")
    finish(false)
    return
  end
  local msgId = M.msgIdOfFrame(sealed.frame)
  local entryIndex = nil
  for i, item in ipairs(c.history or {}) do
    if item == e then entryIndex = i break end
  end
  controlEcho.register(ctlKey(msgId), { kind = "del", contactName = c.name, entry = e, resolve = finish })
  local sentRef = newSentRef{ contactName = c.name, entry = e, ctrl = "del",
    resolve = finish, msgId = msgId, entryIndex = entryIndex }
  local sent = transport.sendFrameLines(c, sealed.frame, msgId, nil, sentRef)
  if not sent.ok then
    controlEcho.discard(ctlKey(msgId))
    M.setStatus("Błąd wysyłki: " .. tostring(sent.reason), "error")
    finish(false)
    return
  end
  if sentRef.failed then
    finish(false)
    return
  end
  removeEntry(c, e)
  sentRef.entryRemovedByDelete = true
  M.setStatus("Wysłano żądanie usunięcia do " .. tostring(c.name), "success")
  finish(true)
end

function M.purgeHistory(c, preserveUnseen)
  if not c or type(c.history) ~= "table" then return false end
  for _, entry in ipairs(c.history) do purgeEntry(entry) end
  c.history = {}
  if not preserveUnseen then c.unseenCount = 0 end
  return true
end

-- "Wyczyść rozmowę" (menu ⋮): lokalna historia czyszczona od razu,
-- zadanie wyczyszczenia u rozmówcy leci szyfrowana ramka (inwariant 5.5
-- — silnik sejluje PRZED teardown, tu sesja dziala). Echo serwera =
-- status "dostarczone" (rp doWipeHistory, index.ts:5366-5410).
function M.doWipeHistory(c)
  if not c or not c.machine or not sessionActive(c.machine.session) then
    return false
  end
  -- dg 5701: bramka form PRZED czyszczeniem lokalnej historii
  if not M.gateForms(c, "szept", "wyczyszczenie rozmowy") then return false end
  if M.onVosPurgeContact then pcall(M.onVosPurgeContact, c.name) end
  M.purgeHistory(c)
  persistContacts()
  M.setStatus("Wysyłanie żądania wyczyszczenia do rozmówcy…", "info")
  local sealed = c.machine.session.seal(wire.buildWipeHistoryInner())
  if not sealed.ok then
    M.setStatus("Błąd szyfrowania: " .. humanizeSealReason(sealed.reason), "error")
    return false
  end
  local msgId = M.msgIdOfFrame(sealed.frame)
  controlEcho.register(ctlKey(msgId), { kind = "wipe", contactName = c.name })
  local sentRef = newSentRef{ contactName = c.name, ctrl = "wipe" }
  local sent = transport.sendFrameLines(c, sealed.frame, msgId, nil, sentRef)
  if not sent.ok then
    M.setStatus("Błąd wysyłki żądania: " .. humanizeSealReason(sent.reason), "error")
    return false
  end
  return true
end

-- Wysylka tekstu z kompozera (rp sendText, index.ts:5566): sciezka
-- jawna (checkbox OFF — bez tunelu, bez sledzenia) albo szyfrowana
-- (pendingSends pod kluczem "nazwa:msgId", timeout echa 5 s).
function M.sendText(c, text)
  if not c then return { ok = false, reason = "Błąd wysyłki" } end
  local m = tostring(text or ""):gsub("%s+$", "")
  if m == "" then return { ok = false, reason = "pusta wiadomość" } end
  local bearer = c.bearer or "szept"
  local ok, gateErr = M.gateForms(c, bearer, "wysyłka wiadomości")
  if not ok then return { ok = false, reason = gateErr } end
  if not c.encryptOut then
    -- jawna wiadomosc przez gre: bez markera, bez sledzenia dostarczenia
    local utf8 = require("arkszept.utf8")
    local body = utf8.encode(m)
    if not body then return { ok = false, reason = "Błąd kodowania UTF-8" } end
    local wireMod = require("arkszept.wire")
    -- komenda nosnika z form (fallback nazwa), ladunek = jawny tekst
    local cmd
    if bearer == "telepatia" then
      cmd = wireMod.telepathyCommand(
        (c.genitive and c.genitive ~= "") and c.genitive or c.name, m)
    else
      cmd = wireMod.whisperCommand(
        (c.dative and c.dative ~= "") and c.dative or c.name, m)
    end
    local plainEntry = { ts = os.time(), dir = "out", text = m, plain = true, bearer = bearer }
    local sentRef = noteSent(c.name, plainEntry)
    local sent = transport.sendConscious(cmd, sentRef)
    if not sent then return { ok = false, reason = "Błąd wysyłki" } end
    wire.pushCapped(c.history, plainEntry, HISTORY_CAP, purgeEntry)
    persistContacts()
    c.unseenCount = 0
    return { ok = true, plain = true }
  end
  -- dg 5935-5939: jeden komunikat o stanie nieparowania w całym UI;
  -- session.active to CLOSURE (wire.lua:928) — odczyt przez helper
  if not c.machine or not sessionActive(c.machine.session) then
    return { ok = false,
      reason = "Ta rozmowa nie jest jeszcze szyfrowana — kliknij Sparuj" }
  end
  local utf8 = require("arkszept.utf8")
  local body = utf8.encode(m)
  if not body then return { ok = false, reason = "Błąd kodowania UTF-8" } end
  -- F9: preset czasowy per kontakt (rp loadTtlSec w sendText); ramka
  -- czasowa 0x05 zamiast zwyklego tekstu, gdy wlaczono znikanie.
  local ttlSec = M.loadTtlSec and M.loadTtlSec(c.name) or nil
  local inner
  if ttlSec then
    inner = wire.buildTextTimedInner(ttlSec, m)
  else
    inner = {}
    inner[1] = 0x00 -- INNER2_TEXT (pkt. 4)
    for i = 1, #body do inner[#inner + 1] = body[i] end
  end
  local sealed = c.machine.session.seal(inner)
  if not sealed.ok then
    return { ok = false,
      reason = "Błąd szyfrowania: " .. humanizeSealReason(sealed.reason) }
  end
  local msgId = M.msgIdOfFrame(sealed.frame)
  -- Wpis, korelacja bledu i oczekiwanie echa istnieja przed transportem.
  -- Natychmiastowy blad gry trafia zatem do tej wlasnie operacji.
  local entry = { ts = os.time(), dir = "out", text = m, status = "pending", bearer = bearer }
  local parsedFrame = wire.parseFrame2(sealed.frame)
  if parsedFrame and parsedFrame.counter then entry.counter = parsedFrame.counter end
  -- Epoka wiaze reakcje i zdalne kasowanie z wlasciwa sesja takze bez TTL.
  entry.epoch = M.epochOf(c)
  if ttlSec then
    -- F9: wlasna kopia czasowa liczy OD WYSLANIA (nie od klikniecia).
    entry.ttlSec = ttlSec
    entry.expiresAt = M.nowMs() + ttlSec * 1000
  end
  wire.pushCapped(c.history, entry, HISTORY_CAP, purgeEntry)
  local sentRef = noteSent(c.name, entry)
  local contactName = c.name
  local pKey = pendingKey(contactName, msgId)
  local timer = later(function()
    local p = pendingSends[pKey]
    if not p then return end
    pendingSends[pKey] = nil
    if p.entry then p.entry.status = "failed" end
    persistContacts()
    if M.onPendingTimeout then M.onPendingTimeout(p) end
  end, SEND_ECHO_TIMEOUT_MS)
  pendingSends[pKey] = { contactName = contactName, entry = entry, timer = timer }
  local sent = transport.sendFrameLines(c, sealed.frame, msgId, nil, sentRef)
  if not sent.ok then
    sooner(timer)
    pendingSends[pKey] = nil
    entry.status = "failed"
    persistContacts()
    return { ok = false, entry = entry,
      reason = "Nie wysłano: " .. humanizeSealReason(sent.reason) }
  end
  c.unseenCount = 0
  return { ok = true, entry = entry }
end

-- --- Multicast (M6a: rdzen wysylki; UI pickera = M6b) ---

local function mcReasonList(list)
  local out = {}
  for _, s in ipairs(list) do
    out[#out + 1] = s.name .. " (" .. s.reason .. ")"
  end
  return table.concat(out, ", ")
end

-- 1d: normalizacja do auto-zaznaczania (rp mcNorm): bez diakrytykow +
-- male. Adaptacja: rp robi NFD-strip (ogolny) — port mapuje zlozone
-- znaki polskie NFC (wystarcza imiona z Arkadii; deterministyczne
-- w C-locale, gdzie lower() nie rusza bajtow >= 0x80).
local MC_DIACRITICS = {
  ["ą"] = "a", ["ć"] = "c", ["ę"] = "e", ["ł"] = "l", ["ń"] = "n",
  ["ó"] = "o", ["ś"] = "s", ["ź"] = "z", ["ż"] = "z",
  ["Ą"] = "a", ["Ć"] = "c", ["Ę"] = "e", ["Ł"] = "l", ["Ń"] = "n",
  ["Ó"] = "o", ["Ś"] = "s", ["Ź"] = "z", ["Ż"] = "z",
}
function M.mcNorm(s)
  s = tostring(s or "")
  for d, b in pairs(MC_DIACRITICS) do
    s = string.gsub(s, d, b)
  end
  return string.lower(s)
end

-- 1d: imie jako SLOWO w opisie (rp regex (?:^|\W)name(?:$|\W)).
-- %w w C-locale = [A-Za-z0-9] — po mcNorm stringi sa ASCII, wiec
-- wystarczy sprawdzenie znaku przed/po trafieniu (plain find, bez regex).
function M.mcWordMatch(name, desc)
  if not name or name == "" then return false end
  desc = tostring(desc or "")
  local init = 1
  while true do
    local s, e = string.find(desc, name, init, true)
    if not s then return false end
    local before = s > 1 and string.sub(desc, s - 1, s - 1) or ""
    local after = e < #desc and string.sub(desc, e + 1, e + 1) or ""
    if (before == "" or not string.match(before, "%w"))
        and (after == "" or not string.match(after, "%w")) then
      return true
    end
    init = e + 1
  end
end

-- 1d: auto-zaznaczanie NIGDY nie wysyla — zwraca imiona sparowanych
-- kontaktow, ktorych imie wystepuje jako slowo w ktorymkolwiek opisie
-- z GMCP (desc to pelny opis postaci, nigdy czyste imie — brak imienia
-- w opisie = brak oficjalnego poznania, 0 dopasowan jest POPRAWNE).
function M.mcMatchContacts(contacts, descs)
  local wanted = {}
  for _, d in ipairs(descs or {}) do
    wanted[#wanted + 1] = M.mcNorm(d)
  end
  local out = {}
  for _, c in ipairs(contacts or {}) do
    if c.name and c.machine and c.machine.state == "sparowany"
        and c.machine.session and c.machine.session.active then
      local n = M.mcNorm(c.name)
      for _, w in ipairs(wanted) do
        if w ~= "" and M.mcWordMatch(n, w) then
          out[#out + 1] = c.name
          break
        end
      end
    end
  end
  return out
end

-- Agregat statusu wpisu grupowego z nog (rp mcAggregate, index.ts:5724):
-- pending gdy jakakolwiek noga pending, delivered gdy wszystkie
-- dostarczone, failed w pozostalych przypadkach.
function M.mcAggregate(entry)
  local legs = entry and entry.recipients
  if not legs then return end
  for _, l in ipairs(legs) do
    if l.status == "pending" then
      entry.status = "pending"
      return
    end
  end
  for _, l in ipairs(legs) do
    if l.status ~= "delivered" then
      entry.status = "failed"
      return
    end
  end
  entry.status = "delivered"
end

-- Wspolny ladunek tekstowy 1:1/multicast (rp mcTextInner): ramka
-- czasowa 0x05 gdy wlaczono znikanie, zwykly TEXT 0x00 inaczej.
local function mcTextInner(m, ttlSec)
  if ttlSec then
    return wire.buildTextTimedInner(ttlSec, m)
  end
  local body = require("arkszept.utf8").encode(m)
  if not body then return nil end
  local inner = {}
  inner[1] = 0x00 -- INNER2_TEXT (pkt. 4)
  for i = 1, #body do inner[#inner + 1] = body[i] end
  return inner
end

-- Jedna szyfrowana noga multicastu (rp sendMulticastLeg, index.ts:5737):
-- seal sesja odbiorcy + ramki szeptem (forceBearer — multicast zakazany
-- na telepatii, guard juz w transport) + sledzenie echa. Rozstrzygniecie
-- (echo / blad gry / timeout) odpala advance() — jedna noga w locie,
-- atrybucja bledow tego wymaga (kolejka szeregowa U3).
local function sendMulticastLeg(host, rc, entry, leg, inner, forceBearer, advance)
  local sealed = rc.machine.session.seal(inner)
  if not sealed.ok then
    leg.status = "failed"
    leg.reason = "błąd szyfrowania" .. (sealed.reason and (": " .. tostring(sealed.reason)) or "")
    M.mcAggregate(entry)
    if advance then advance({ name = leg.name, reason = leg.reason }) end
    return
  end
  -- C1: meta per noga — counter ramki + epoka sesji (lookup reakcji
  -- i zdalnego kasowania per odbiorca; adaptacja sessionFp -> epoch,
  -- jak F10 w M5c). Wpis grupowy celowo BEZ countera (jedna tresc,
  -- rozne liczniki per odbiorca — ratchet przesuwa sie per noga).
  local fr = wire.parseFrame2(sealed.frame)
  if fr and fr.type == "msg" then
    leg.counter = fr.counter
    leg.epoch = M.epochOf(rc)
  end
  local msgId = M.msgIdOfFrame(sealed.frame)
  local sentRef = noteSent(rc.name, entry, leg)
  local legKey = pendingKey(rc.name, msgId)
  local timer = later(function()
    local p = pendingSends[legKey]
    if not p then return end
    pendingSends[legKey] = nil
    p.mcLeg.status = "failed"
    p.mcLeg.reason = "brak echa"
    M.mcAggregate(entry)
    persistContacts()
    if M.onPendingTimeout then M.onPendingTimeout(p) end
    if p.onDone then p.onDone({ name = p.mcLeg.name, reason = p.mcLeg.reason }) end
  end, SEND_ECHO_TIMEOUT_MS)
  pendingSends[legKey] = {
    contactName = rc.name,
    entry = entry,
    timer = timer,
    mcLeg = leg,
    viewName = host.name,
    onDone = advance,
  }
  local sent = transport.sendFrameLines(rc, sealed.frame, msgId, forceBearer, sentRef)
  if not sent.ok then
    sooner(timer)
    pendingSends[legKey] = nil
    leg.status = "failed"
    leg.reason = "błąd wysyłki: " .. tostring(sent.reason)
    M.mcAggregate(entry)
    if advance then advance({ name = leg.name, reason = leg.reason }) end
    return
  end
end

-- Wysylka multicastu (rp sendMulticast, index.ts:5823). Adaptacja D6:
-- rp czyta zaznaczenie z modulowego stanu UI (mcPicked); port dostaje
-- liste celow z zewnatrz (picker UI dobija w M6b — wstrzykiwanie
-- zaleznosci jak M3-D2). Zwraca wpis grupowy + raport pominietych.
function M.sendMulticast(host, text, targetNames)
  if not host then return { ok = false, reason = "Błąd wysyłki" } end
  local m = tostring(text or ""):gsub("%s+$", "")
  if m == "" then return { ok = false, reason = "pusta wiadomość" } end
  local targets, skipped = {}, {}
  for _, name in ipairs(targetNames or {}) do
    local k = findContactByName(name)
    if k and k.machine and k.machine.state == "sparowany"
        and k.machine.session and k.machine.session.active then
      targets[#targets + 1] = k
    else
      skipped[#skipped + 1] = { name = tostring(name), reason = "niesparowany" }
    end
  end
  if #targets == 0 then
    local msg = #skipped == 0 and "Zaznacz co najmniej jednego odbiorcę"
      or ("Pominięto: " .. mcReasonList(skipped))
    M.setStatus(msg, "error")
    return { ok = false, reason = msg, skipped = skipped }
  end
  -- jeden dymek w aktywnej rozmowie (host); TTL z aktywnej rozmowy
  local ttlSec = M.loadTtlSec and M.loadTtlSec(host.name) or nil
  -- Ksztalt McLeg (rp type McLeg): { name, status, reason?, plain?,
  -- counter?, epoch?, deleted?, reactions? } — counter/epoch dopisuje
  -- sendMulticastLeg po seale (C1), deleted/reactions przychodza w M6c
  -- (reakcje + zdalne kasowanie per noga).
  local legs = {}
  for _, t in ipairs(targets) do
    legs[#legs + 1] = { name = t.name, status = "pending" }
  end
  local entry = { ts = os.time(), dir = "out", text = m, status = "pending",
                  recipients = legs }
  if ttlSec then
    entry.ttlSec = ttlSec
    entry.revealed = true
    entry.expiresAt = M.nowMs() + ttlSec * 1000
  end
  wire.pushCapped(host.history, entry, HISTORY_CAP, purgeEntry)
  host.unseenCount = 0
  local failed = {}
  -- kolejka szeregowa: noga i+1 startuje po rozstrzygnieciu nogi i
  local i = 0
  local function advance(failure)
    if failure then
      failed[#failed + 1] = failure
    end
    persistContacts()
    i = i + 1
    local rc = targets[i]
    if not rc then
      M.mcAggregate(entry)
      persistContacts()
      local parts = {}
      if #skipped > 0 then
        parts[#parts + 1] = "Pominięto: " .. mcReasonList(skipped)
      end
      if #failed > 0 then
        parts[#parts + 1] = "Niedoręczono: " .. mcReasonList(failed)
      end
      M.setStatus(#parts > 0 and table.concat(parts, " · ") or "Wysłano do "
        .. #targets .. " odbiorców", #parts > 0 and "error" or "info")
      return
    end
    local leg = legs[i]
    if not rc.encryptOut then
      -- noga jawna: encryptOut odbiorcy OFF — jak 1:1, bez sledzenia
      local ok, gateErr = M.gateForms(rc, "szept", "wysyłka multicast")
      if not ok then
        leg.status = "failed"
        leg.reason = gateErr
      else
        transport.send(wire.whisperCommand(
          (rc.dative and rc.dative ~= "") and rc.dative or rc.name, m))
        leg.status = "delivered"
        leg.plain = true
      end
      M.mcAggregate(entry)
      if leg.status == "failed" then
        failed[#failed + 1] = { name = leg.name, reason = leg.reason }
      end
      advance() -- jawna noga rozstrzyga sie natychmiast
      return
    end
    local ok = M.gateForms(rc, "szept", "wysyłka multicast")
    if not ok then
      leg.status = "failed"
      leg.reason = "zła forma" -- 1:1 z rp (szczegol gateForms w statusie setStatus)
      M.mcAggregate(entry)
      failed[#failed + 1] = { name = leg.name, reason = leg.reason }
      advance()
      return
    end
    local inner = mcTextInner(m, ttlSec)
    if not inner then
      leg.status = "failed"
      leg.reason = "Błąd kodowania UTF-8"
      M.mcAggregate(entry)
      failed[#failed + 1] = { name = leg.name, reason = leg.reason }
      advance()
      return
    end
    sendMulticastLeg(host, rc, entry, leg, inner, "szept", advance)
  end
  advance()
  return { ok = true, entry = entry, skipped = skipped }
end

-- =================== VoS: wysylka zaakceptowanego podgladu (F5) ===================

M.VOS_COOLDOWN_LS_KEY = "arkszept.v3.vos.cooldown"
M.VOS_COOLDOWN_SRC_LS_KEY = "arkszept.v3.vos.cooldown.src"

function M.vosCooldownLeft()
  local okI, ios = pcall(require, "arkszept.ios")
  if not okI then return 0 end
  local raw = type(loadPrefs) == "function"
    and loadPrefs(M.VOS_COOLDOWN_LS_KEY) or nil
  return ios.cooldownRemaining(M.nowMs(), raw)
end

function M.vosCooldownStart(source)
  if type(savePrefs) == "function" then
    pcall(savePrefs, M.VOS_COOLDOWN_LS_KEY, tostring(M.nowMs()))
    pcall(savePrefs, M.VOS_COOLDOWN_SRC_LS_KEY, source == "file" and "file" or "mic")
  end
  if M.onVosCooldownChanged then pcall(M.onVosCooldownChanged) end
end

function M.voiceLabelText(durationMs, caption)
  local sec = string.format("%.1f", (durationMs or 0) / 1000):gsub("%.", ",")
  return "wiadomość głosowa (" .. sec .. " s)"
    .. ((caption and caption ~= "") and (" — " .. caption) or "")
end

-- Glos zawsze korzysta z sendMulticastLeg: seal per odbiorca, echo, timeout
-- i jedna noga w locie. Preview kasowany dopiero po pomyslnym zakodowaniu
-- wszystkich wariantow i utworzeniu wpisu; nigdy przed akceptacja uzytkownika.
function M.sendVosPreview(host, controller, targetNames, onDone)
  local function reject(reason)
    M.setStatus(reason, "error")
    return { ok = false, reason = reason }
  end
  if not host or not controller or not controller.preview then
    return reject("Brak podglądu wiadomości głosowej")
  end
  if M.vosCooldownLeft() > 0 then
    return reject("Wiadomość głosową można wysyłać co 120 s — odczekaj")
  end
  local preview = controller.preview
  local targets, skipped = {}, {}
  for _, name in ipairs(targetNames or { host.name }) do
    local rc = findContactByName(name)
    if not rc or not rc.machine or rc.machine.state ~= "sparowany"
        or not sessionActive(rc.machine.session) then
      skipped[#skipped + 1] = { name = tostring(name), reason = "niesparowany" }
    elseif rc.encryptOut == false then
      skipped[#skipped + 1] = { name = rc.name, reason = "szyfrowanie wyłączone (kontakt)" }
    else
      targets[#targets + 1] = rc
    end
  end
  if #targets == 0 then
    local reason = #skipped == 0
      and "Zaznacz co najmniej jednego odbiorcę wiadomości głosowej"
      or ("Wszyscy odbiorcy pominięci: " .. mcReasonList(skipped))
    return reject(reason)
  end
  if #targets >= 2 and preview.durationMs > 10000 then
    return reject("Nagranie ponad 10 s może iść tylko do jednego odbiorcy")
  end
  local planRecipients = {}
  for _, rc in ipairs(targets) do
    planRecipients[#planRecipients + 1] = {
      name = rc.name, caps = rc.machine.peerCaps or 0,
    }
  end
  local bearer = #targets == 1 and (targets[1].bearer or "szept") or "szept"
  local plan = controller:plan(planRecipients, bearer, skipped)
  if not plan or #(plan.variants or {}) == 0 then
    return reject("Wszyscy odbiorcy pominięci: "
      .. mcReasonList(plan and plan.skipped or skipped))
  end
  local immediate = { ok = true, pending = true }
  local started, startErr = controller:encodeVariants(plan.variants, function(bits, encodeErr)
    if encodeErr then
      immediate = { ok = false, reason = "Błąd przetwarzania nagrania" }
      M.setStatus(immediate.reason, "error")
      if onDone then onDone(immediate) end
      return
    end
    local utf8 = require("arkszept.utf8")
    local captionBytes = utf8.encode(preview.caption or "")
    if not captionBytes then
      immediate = { ok = false, reason = "Błąd kodowania podpisu UTF-8" }
      M.setStatus(immediate.reason, "error")
      if onDone then onDone(immediate) end
      return
    end
    local bytesByCodec = {}
    for _, variant in ipairs(plan.variants) do
      local data = bits[variant.codecId]
      local bytes = data and (data.bytes or (M.readFileBytes and M.readFileBytes(data.output)))
      if not bytes then
        immediate = { ok = false, reason = "Brak bitstreamu wariantu głosowego" }
        M.setStatus(immediate.reason, "error")
        if onDone then onDone(immediate) end
        return
      end
      bytesByCodec[variant.codecId] = bytes
    end
    local legsAll = {}
    for _, variant in ipairs(plan.variants) do
      for _, name in ipairs(variant.names) do
        local rc = findContactByName(name)
        if rc then legsAll[#legsAll + 1] = {
          rc = rc, codecId = variant.codecId,
          leg = { name = name, status = "pending" },
        } end
      end
    end
    if #legsAll == 0 then
      immediate = { ok = false, reason = "Odbiorcy niedostępni — wiadomość głosowa nie wysłana" }
      M.setStatus(immediate.reason, "error")
      if onDone then onDone(immediate) end
      return
    end
    local first = legsAll[1]
    local entry = {
      ts = os.time(), dir = "out",
      text = M.voiceLabelText(preview.durationMs, preview.caption), status = "pending",
      voice = { codecId = first.codecId, durationMs = preview.durationMs,
        caption = preview.caption, bitstream = bytesByCodec[first.codecId] },
      bearer = #legsAll == 1 and (first.rc.bearer or "szept") or "szept",
    }
    if #legsAll > 1 then
      entry.recipients = {}
      for _, item in ipairs(legsAll) do entry.recipients[#entry.recipients + 1] = item.leg end
    end
    wire.pushCapped(host.history, entry, HISTORY_CAP, purgeEntry)
    host.unseenCount = 0
    persistContacts()
    local source = preview.sourceName and "file" or "mic"
    controller:cancel()
    if M.onVosPreviewChanged then pcall(M.onVosPreviewChanged, nil) end
    immediate = { ok = true, entry = entry }
    local failed, cooldownStarted, index = {}, false, 0
    local advance
    local function finishLeg(item)
      if item.leg.status == "failed" then
        failed[#failed + 1] = { name = item.leg.name,
          reason = item.leg.reason or "niedoręczono" }
      elseif not cooldownStarted then
        cooldownStarted = true
        M.vosCooldownStart(source)
      end
      advance()
    end
    advance = function()
      persistContacts()
      index = index + 1
      local item = legsAll[index]
      if not item then
        if entry.recipients then M.mcAggregate(entry) else entry.status = legsAll[1].leg.status end
        persistContacts()
        local parts = {}
        if #plan.skipped > 0 then parts[#parts + 1] = "Pominięto: " .. mcReasonList(plan.skipped) end
        if #failed > 0 then parts[#parts + 1] = "Niedoręczono do " .. mcReasonList(failed) end
        M.setStatus(table.concat(parts, " · "), #parts > 0 and "error" or "info")
        local result = { ok = true, entry = entry, skipped = plan.skipped, failed = failed }
        if onDone then onDone(result) end
        return
      end
      local rc, leg = item.rc, item.leg
      local legBearer = #legsAll == 1 and (rc.bearer or "szept") or "szept"
      if not M.gateForms(rc, legBearer, "wysyłka wiadomości głosowej") then
        leg.status, leg.reason = "failed", "zła forma"
        M.mcAggregate(entry)
        finishLeg(item)
        return
      end
      local okV, vos = pcall(require, "arkszept.vos")
      if not okV then
        leg.status, leg.reason = "failed", "brak modułu VoS"
        finishLeg(item)
        return
      end
      local legLines = vos.voiceTierLines(#legsAll)
      if #legsAll == 1 and legBearer == "telepatia" then
        legLines = math.min(legLines, TELEPATHY_MAX_LINES)
      end
      local okInner, inner = pcall(wire.buildVoiceInner, item.codecId,
        preview.durationMs, captionBytes, bytesByCodec[item.codecId],
        wire.voiceBudgetBytes(legLines))
      if not okInner then
        leg.status, leg.reason = "failed", "nagranie nie mieści się w limicie linii"
        M.mcAggregate(entry)
        finishLeg(item)
        return
      end
      local forceBearer
      if #legsAll > 1 then forceBearer = "szept" end
      sendMulticastLeg(host, rc, entry, leg, inner, forceBearer,
        function() finishLeg(item) end)
    end
    advance()
  end)
  if not started then return reject(startErr and startErr.message or "Błąd przetwarzania nagrania") end
  return immediate
end

-- =================== Reakcje (U6c) + C2: kasowanie nóg (M6c) ===================

-- toggle lokalny: ta sama emotka od tej samej osoby zdejmuje, inna
-- zamienia (rp toggleReactionLocal, index.ts:7152).
function M.toggleReactionLocal(e, emoji, from)
  if not e then return end
  local list = e.reactions or {}
  local idx = nil
  for i, r in ipairs(list) do
    if r.from == from then idx = i break end
  end
  if idx and list[idx].emoji == emoji then
    table.remove(list, idx)
  elseif idx then
    list[idx] = { emoji = emoji, from = from }
  else
    list[#list + 1] = { emoji = emoji, from = from }
  end
  e.reactions = list
  persistContacts()
end

-- C3: toggle reakcji na nodze multicastu (per odbiorca; agregat w
-- renderReactionsRow sumuje reakcje z nog).
local function toggleReactionLeg(leg, emoji, from)
  if not leg then return end
  local list = leg.reactions or {}
  local idx = nil
  for i, r in ipairs(list) do
    if r.from == from then idx = i break end
  end
  if idx and list[idx].emoji == emoji then
    table.remove(list, idx)
  elseif idx then
    list[idx] = { emoji = emoji, from = from }
  else
    list[#list + 1] = { emoji = emoji, from = from }
  end
  leg.reactions = list
  persistContacts()
end

-- Wysylka reakcji (rp sendReaction, index.ts:7163): optimistic UI
-- (lokalnie od razu, echo kontrolne cicho jak DELETE), ramka szyfrowana
-- sesja rozmowcy. Port: seal synchroniczny (crypto_lua), brak stirEntropy
-- (adaptacja: port pomija RNG pozaczasowy rp — crypto_lua miesza sama).
function M.sendReaction(c, e, emoji)
  if not c or not c.machine or not e or e.counter == nil then return end
  if not sessionActive(c.machine.session) then return end
  M.toggleReactionLocal(e, emoji, "ja")
  local sealed = c.machine.session.seal(wire.buildReactionInner(emoji, e.counter, e.dir))
  if not sealed.ok then
    M.setStatus("Błąd szyfrowania: " .. tostring(sealed.reason), "error")
    return
  end
  local msgId = M.msgIdOfFrame(sealed.frame)
  controlEcho.register(ctlKey(msgId), { kind = "react", contactName = c.name })
  local sentRef = newSentRef{ contactName = c.name, entry = e, ctrl = "react" }
  local sent = transport.sendFrameLines(c, sealed.frame, msgId, nil, sentRef)
  if not sent.ok then
    controlEcho.discard(ctlKey(msgId))
    M.setStatus("Błąd wysyłki reakcji: " .. tostring(sent.reason), "error")
  end
end

-- Odebrana reakcja: toggle na wpisie z biezacej epoki; brak wpisu = cicho
-- (idempotentne, replay-safe, zero odpowiedzi na drut — jak DELETE).
-- C3: ramka od odbiorcy niesie counter RAMKI, ktora dostal; u nadawcy
-- lookup trafia w NOGE wpisu grupowego (counter+epoch per noga z C1).
function M.reactionIncoming(contact, emoji, counter, sourceDir)
  if not contact or not contact.machine then return end
  local fp = M.epochOf(contact)
  if not fp then return end
  local targetDir = sourceDir == "in" and "out" or sourceDir == "out" and "in" or nil
  for _, e in ipairs(contact.history or {}) do
    if (targetDir == nil or e.dir == targetDir) and e.counter == counter and e.epoch == fp then
      M.toggleReactionLocal(e, emoji, contact.name)
      if M.onMulticastChanged then M.onMulticastChanged() end
      return
    end
  end
  for _, c in ipairs(M.contacts or {}) do
    for _, h in ipairs(c.history or {}) do
      if h.recipients then
        for _, l in ipairs(h.recipients) do
          if l.counter == counter and l.epoch == fp then
            toggleReactionLeg(l, emoji, contact.name)
            if M.onMulticastChanged then M.onMulticastChanged() end
            return
          end
        end
      end
    end
  end
end

-- C2: zdalne kasowanie JEDNEJ nogi multicastu (rp mcDeleteLeg,
-- index.ts:5483). Port: zamiast Promise — callback onDone(ok); echo
-- kontrolne (kind "mc-del-leg") oznacza noge przez mcDelLegDelivered.
function M.mcDeleteLeg(host, entry, leg, onDone)
  local function done(ok)
    if onDone then onDone(ok) end
  end
  if not host or not entry or not leg then done(false) return false end
  if leg.counter == nil or leg.deleted then done(false) return false end
  local rc = findContactByName(leg.name)
  if not rc or not (rc.machine and sessionActive(rc.machine.session)) then
    done(false)
    return false
  end
  local ok, gateErr = M.gateForms(rc, "szept", "usunięcie wiadomości")
  if not ok then
    M.setStatus(gateErr, "error")
    done(false)
    return false
  end
  local sealed = rc.machine.session.seal(wire.buildDeleteInner({ leg.counter }))
  if not sealed.ok then
    M.setStatus("Błąd szyfrowania: " .. tostring(sealed.reason), "error")
    done(false)
    return false
  end
  local msgId = M.msgIdOfFrame(sealed.frame)
  controlEcho.register(ctlKey(msgId), {
    kind = "mc-del-leg", contactName = rc.name, hostName = host.name,
    entry = entry, leg = leg,
    resolve = function(okRes) done(okRes) end,
  })
  local sentRef = newSentRef{ contactName = rc.name, entry = entry, mcLeg = leg,
                  ctrl = "del-leg", resolve = function(okRes) done(okRes) end }
  local sent = transport.sendFrameLines(rc, sealed.frame, msgId, nil, sentRef)
  if not sent.ok then
    controlEcho.discard(ctlKey(msgId))
    M.setStatus("Niedoręczono usunięcie: " .. rc.name, "error")
    done(false)
    return false
  end
  return true
end

-- C2: "Usuń u wszystkich odbiorców" — DELETE szeregowo per dostarczona
-- noga (jak wysyłka multicastu: jedna świadoma akcja, atrybucja przez
-- kolejkę, noga N+1 dopiero po rozstrzygnieciu nogi N). Błąd jednej nogi
-- nie zatrzymuje kolejki (status per noga, retry przez ×).
function M.mcDeleteAll(host, entry)
  if not host or not entry or not entry.recipients then return end
  local legs = entry.recipients
  local i = 0
  local function advance()
    i = i + 1
    while i <= #legs do
      local l = legs[i]
      if l.status == "delivered" and not l.deleted and l.counter ~= nil then
        M.mcDeleteLeg(host, entry, l, function() advance() end)
        return
      end
      i = i + 1
    end
  end
  advance()
end

-- C2: po echu DELETE nogi — oznacz noge; jesli wszystkie dostarczone nogi
-- wpisu grupowego oznaczono, wpis znika lokalnie (razem ze statusem).
function M.mcDelLegDelivered(meta)
  if not meta or not meta.leg or not meta.entry then return end
  meta.leg.deleted = true
  M.mcAggregate(meta.entry)
  persistContacts()
  local legs = meta.entry.recipients or {}
  local allGone = true
  for _, l in ipairs(legs) do
    if not l.deleted and l.status == "delivered" then
      allGone = false
      break
    end
  end
  if allGone then
    local host = meta.hostName and findContactByName(meta.hostName) or nil
    if host then removeEntry(host, meta.entry) end
  end
  if M.onMulticastChanged then M.onMulticastChanged() end
end

-- --- IoS (M7a): obrazy 1:1 — wysylka PNG/JPEG as-is, odbior z fallbackiem
-- Port rp index.ts iosSend/iosProcessBytes (sekcja U5) + ios.js 1:1.
-- Adaptacje D6: brak canvas — bajty z dysku bez konwersji (PLAN M7),
-- brak blob URL — odbior zapisuje bajty do profilu (storage) i trzyma
-- sciezke; podglad w labelu robi adapter UI z wykrywalnym fallbackiem
-- (setBackgroundImage zwraca false bez qtimageformats — PORT.md V3.1).

-- Etykieta wpisu obrazu 1:1 z rp imageLabelText.
function M.imageLabelText(width, height, caption)
  return "obraz (" .. tostring(width) .. "×" .. tostring(height) .. ")"
    .. ((caption and caption ~= "") and (" — " .. caption) or "")
end

-- Cooldown I2 przez ten sam prefs adapter co W3e (rp: localStorage).
-- Odczyt z clampami (fail-open) — decyzja 28, ios.cooldownRemaining.
function M.iosCooldownLeft()
  local okI, ios = pcall(require, "arkszept.ios")
  if not okI then return 0 end
  local raw = type(loadPrefs) == "function"
    and loadPrefs(ios.IOS_COOLDOWN_LS_KEY) or nil
  return ios.cooldownRemaining(M.nowMs(), raw)
end

-- F-7: cooldown dopiero za pierwszym pomyslnym fragmentem (echo serwera
-- = serwer przyjal). Wywolywany z pending.onDone wysylki obrazu.
function M.iosCooldownStart()
  local okI, ios = pcall(require, "arkszept.ios")
  if okI and type(savePrefs) == "function" then
    pcall(savePrefs, ios.IOS_COOLDOWN_LS_KEY, tostring(M.nowMs()))
  end
  if M.onIosCooldownChanged then pcall(M.onIosCooldownChanged) end
end

local function fmtCooldown(ms)
  local s = math.ceil(ms / 1000)
  return math.floor(s / 60) .. ":" .. string.format("%02d", s % 60)
end

-- Wysylka obrazu 1:1 (IoS zakazany multicast — decyzja ownera v1.4).
-- img = {format, width, height, caption (string), bytes (tablica)}.
-- Bramki w kolejnosci rp (defense in depth ponad disabled kontrolki):
-- szyfrowanie (U7a) -> parowanie -> caps bit1 -> cooldown I2 -> budzet I1.
-- Zwraca {ok=true, entry=...} albo {ok=false, reason=...}.
function M.sendImage(c, img)
  if not c or not img then return { ok = false, reason = "Błąd wysyłki" } end
  if c.encryptOut == false then
    return { ok = false,
      reason = "Obrazy wymagają szyfrowania — włącz „Szyfruj szepty”" }
  end
  -- session.active to CLOSURE (wire.lua:928) — odczyt przez helper
  if not c.machine or not sessionActive(c.machine.session) then
    return { ok = false, reason = "Brak parowania — kliknij Sparuj" }
  end
  local peerCaps = tonumber(c.machine.peerCaps) or 0
  if math.floor(peerCaps / 2) % 2 ~= 1 then
    return { ok = false, reason =
      "Rozmówca ma starszą wersję pluginu bez obrazów — sparujcie się ponownie po aktualizacji" }
  end
  local left = M.iosCooldownLeft()
  if left > 0 then
    return { ok = false, reason = "Kolejny obraz za " .. fmtCooldown(left) }
  end
  local utf8 = require("arkszept.utf8")
  local ios = require("arkszept.ios")
  local capBytes = utf8.encode(tostring(img.caption or "")) or {}
  if #capBytes > ios.IMAGE_CAPTION_MAX_BYTES then
    return { ok = false, reason = "Podpis za długi — maksymalnie 100 bajtów" }
  end
  local bytes = img.bytes or {}
  if #bytes == 0 then
    return { ok = false, reason = "Pusty plik obrazu" }
  end
  -- I1: budzet = ramka 25 B + naglowek IMAGE 8 B + caption + bajty;
  -- 1f: telepatia dozwolona, ale drabinka capuje do TELEPATHY_MAX_LINES
  local frameLen = 25 + 8 + #capBytes + #bytes
  if not ios.imageFits(frameLen) then
    return { ok = false,
      reason = "Obraz jest za duży — nie mieści się w limicie 6 linii" }
  end
  local bearer = c.bearer or "szept"
  if bearer == "telepatia"
    and ios.imageLines(frameLen) > TELEPATHY_MAX_LINES then
    return { ok = false,
      reason = "Przez telepatię obraz mieści się maksymalnie w 2 liniach" }
  end
  local ttlSec = M.loadTtlSec and M.loadTtlSec(c.name) or nil
  local innerOk, inner = pcall(wire.buildImageInner, {
    format = img.format, width = img.width, height = img.height,
    ttlSec = ttlSec, caption = capBytes, bytes = bytes,
  })
  if not innerOk then
    return { ok = false, reason = "Błąd przygotowania obrazu" }
  end
  local sealed = c.machine.session.seal(inner)
  if not sealed.ok then
    return { ok = false,
      reason = "Błąd szyfrowania: " .. tostring(sealed.reason) }
  end
  local msgId = M.msgIdOfFrame(sealed.frame)
  local entry = {
    ts = os.time(), dir = "out",
    text = M.imageLabelText(img.width, img.height, img.caption),
    status = "pending", bearer = bearer,
    image = { format = img.format, width = img.width, height = img.height,
              caption = tostring(img.caption or ""),
              path = img.path, previewPath = img.previewPath },
  }
  local parsedFrame = wire.parseFrame2(sealed.frame)
  if parsedFrame and parsedFrame.counter then
    entry.counter = parsedFrame.counter
  end
  if ttlSec then
    entry.ttlSec = ttlSec
    entry.expiresAt = M.nowMs() + ttlSec * 1000
    entry.epoch = M.epochOf(c)
  end
  wire.pushCapped(c.history, entry, HISTORY_CAP, purgeEntry)
  local sentRef = noteSent(c.name, entry)
  local contactName = c.name
  local pKey = pendingKey(contactName, msgId)
  local timer = later(function()
    local p = pendingSends[pKey]
    if not p then return end
    pendingSends[pKey] = nil
    if p.entry then p.entry.status = "failed" end
    persistContacts()
  end, SEND_ECHO_TIMEOUT_MS)
  -- F-7: dopiero echo serwera startuje cooldown (pierwszy pomyslny
  -- fragment); porzucenie/pending = zero cooldownu
  pendingSends[pKey] = { contactName = contactName, entry = entry,
    timer = timer, onDone = function() M.iosCooldownStart() end }
  local sent = transport.sendFrameLines(c, sealed.frame, msgId, nil, sentRef)
  if not sent.ok then
    sooner(timer)
    pendingSends[pKey] = nil
    entry.status = "failed"
    persistContacts()
    return { ok = false, entry = entry, reason = "Błąd wysyłki: " .. tostring(sent.reason) }
  end
  c.unseenCount = 0
  return { ok = true, entry = entry }
end

-- Odbior ramki IMAGE (wiring.onFrame): cap linii I1 (blad protokolu =
-- notka, zero odpowiedzi na drut), kasowanie desync, wpis z meta obrazu,
-- hook podgladu (adapter zapisuje bajty do profilu i probuje label;
-- false = format niewspierany przez build Qt -> fallback ze sciezka).
function M.handleImage(c, img, counter, lineCount)
  local ios = require("arkszept.ios")
  if lineCount and lineCount > ios.IMAGE_MAX_LINES then
    M.appendHistory(c, {
      kind = "error", dir = "info", ts = os.time(),
      text = "Obraz nie dotarł — przekroczono limit wiadomości",
    })
    return
  end
  if c.desync then c.desync = false end
  local utf8 = require("arkszept.utf8")
  local caption = utf8.decode(img.caption or {}) or ""
  local entry = {
    kind = "msg", dir = "in", channel = "szept", ts = os.time(),
    text = M.imageLabelText(img.width, img.height, caption),
    counter = counter, epoch = M.epochOf(c),
    ttlSec = img.ttlSec,
    image = { format = img.format, width = img.width, height = img.height,
              caption = caption, bytes = img.bytes },
  }
  M.appendHistory(c, entry)
  if M.onImageReceived then
    local ok = M.onImageReceived(c, entry)
    if ok == false and M.onImageFallback then
      M.onImageFallback(c, entry)
    end
  end
  return entry
end

-- Sniff PNG/JPEG z surowych bajtow (nadawanie as-is z dysku; PLAN M7).
-- PNG: sygnatura 8 B + IHDR (wymiary BE na bajtach 16-23, 0-based).
-- JPEG: FFD8 + skan markerow do pierwszego SOF (C0-CF bez C4/C8/CC);
-- wymiary za naglowkiem segmentu: height(2) width(2).
-- Zwraca {format=1|2, width=..., height=...} albo nil (odmowa, nie zgadywanie).
function M.sniffImage(b)
  if type(b) ~= "table" or #b < 4 then return nil end
  if b[1] == 137 and b[2] == 80 and b[3] == 78 and b[4] == 71 then
    if #b < 24 then return nil end
    local w = b[17] * 16777216 + b[18] * 65536 + b[19] * 256 + b[20]
    local h = b[21] * 16777216 + b[22] * 65536 + b[23] * 256 + b[24]
    if w < 1 or h < 1 then return nil end
    return { format = 1, width = w, height = h }
  end
  if b[1] == 255 and b[2] == 216 then
    local i, n = 3, #b
    while i <= n - 8 do -- SOF potrzebuje 8 bajtow od markera (i+1..i+8)
      if b[i] == 255 then
        local mk = b[i + 1]
        if mk == 192 or mk == 193 or mk == 194 or mk == 195
          or mk == 197 or mk == 198 or mk == 199
          or mk == 201 or mk == 202 or mk == 203
          or mk == 205 or mk == 206 or mk == 207 then
          local h = b[i + 5] * 256 + b[i + 6]
          local w = b[i + 7] * 256 + b[i + 8]
          if w < 1 or h < 1 then return nil end
          return { format = 2, width = w, height = h }
        elseif mk == 216 or mk == 1 or (mk >= 208 and mk <= 215) then
          i = i + 2 -- marker samodzielny (SOI/RST/TEM), bez dlugosci
        elseif mk == 0 then
          i = i + 1 -- wypelnienie 0xFF — przesun o 1, marker dalej
        else
          local segLen = b[i + 2] * 256 + b[i + 3]
          if segLen < 2 then return nil end
          i = i + 2 + segLen
        end
      else
        i = i + 1
      end
    end
    return nil -- skan bez SOF = nie JPEG z wymiarami
  end
  return nil
end

-- Odczyt pliku wstrzykiwany przez wiring (w grze io.open rb z profilu;
-- w testach stub). Sygnatura i wymiary ze sniffu — zero zgadywania.
M.readFileBytes = nil


return M
