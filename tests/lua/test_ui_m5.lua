-- Testy M5c — port rp test_ui.py M5 wg M4-D4 (30 przypadków:
-- F7UiFixes 2 [f1b, f2], F9Disappearing 11, F10Delete 7,
-- U2ComposerStatic 4 [bearer_chip, ttl_chip, settings_view,
-- bearer_sesyjny_szept], U3MulticastStatic 1 [telepathy_1to1],
-- U7InterlockStatic 2 [gates, can_react_gated], U8dEscapeLayers 1
-- [menu_i_nosnik_escape], W3cdStatic 1 [ttl_miedzy_textarea_a_wyslij],
-- W7MenuLabelStatic 1 [menu_label]).
-- Runner: tests/lua/run.lua. Adaptacje (M4-D6) per przypadek.
-- NOTA U7: bramki obrazów (silnik IoS) i reakcji (rendering) docierają
-- z M9/M6 — teksty bramek portowane teraz, akcje docelowe odnotowane
-- w komentarzach przy kotwicach (analogia do transferu F-6/F-10 z M5b).

local function read(path)
  local f = assert(io.open(path, "rb"), "brak pliku: " .. path)
  local s = f:read("*a")
  f:close()
  return s
end

local SRC = {
  logic = read("src/arkszept/logic.lua"),
  ui = read("src/arkszept/ui.lua"),
  wiring = read("src/arkszept/wiring.lua"),
  storage = read("src/arkszept/storage.lua"),
  transport = read("src/arkszept/transport.lua"),
}

local function assertNotIn(bad, hay, what)
  assert(not string.find(hay, bad, 1, true),
    what .. " nadal zawiera: " .. bad)
end
local function assertIn(good, hay, what)
  assert(string.find(hay, good, 1, true),
    what .. " nie zawiera: " .. good)
end

local function fnBody(src, name)
  local i = string.find(src, "function " .. name .. "(", 1, true)
  if not i then
    i = string.find(src, "function M." .. name .. "(", 1, true)
  end
  assert(i, "brak funkcji " .. name)
  local j = string.find(src, "\nend", i + 1, true)
  if j then return string.sub(src, i, j) end
  return string.sub(src, i, i + 4000)
end

-- ============ TestF7UiFixes — M5 (2) ============

local function t_f2_checkbox_rerenders_pair_zone()
  -- rp: listener change musi wywolac renderPairZone() (shield+banner+menu)
  -- i renderHistory(). Port: renderShield/renderBanner/renderHistory.
  local body = fnBody(SRC.ui, "onEncryptCheckChange")
  assertIn("encryptOut", body, "f2")
  assertIn("renderShield(", body, "f2")
  assertIn("renderBanner(", body, "f2")
  assertIn("renderHistory(", body, "f2")
end

local function t_f1b_menu_is_overlay()
  -- rp: menu jako overlay wewnatrz roota (position:absolute host,
  -- scroll wewnetrzny, cele >= 32px). Port: RULES 1:1 + host w markupie.
  assertIn(".arkszept-menu-host{position:absolute", SRC.ui, "f1b")
  assertIn('class="arkszept-menu-host"', SRC.ui, "f1b")
  assertIn(".arkszept-root{position:relative", SRC.ui, "f1b")
  assertIn(".arkszept-menu{", SRC.ui, "f1b")
  assertIn("max-height:100%", SRC.ui, "f1b")
  assertIn("overflow-y:auto", SRC.ui, "f1b")
  assertIn(".arkszept-menu-item{", SRC.ui, "f1b")
  assertIn("min-height:32px", SRC.ui, "f1b")
end

-- ============ TestF9Disappearing — M5 (11) ============

local function t_menu_label_and_tooltip()
  assertIn("Znikające wiadomości", SRC.ui, "F9 menu")
  assertIn("Nowe wiadomości znikają po wybranym czasie od odczytania",
    SRC.ui, "F9 tooltip")
end

local function t_presets_locked_no_custom_field()
  -- piec sztywnych presetow; 0 = wylaczone; brak pola dowolnego czasu
  assertIn("{ 0, 30, 120, 600, 3600 }", SRC.ui, "F9 presety")
  for _, label in ipairs({"Wyłączone", "30 sekund", "2 minuty",
                          "10 minut", "1 godzina"}) do
    assertIn(label, SRC.ui, "F9 etykieta presetu: " .. label)
  end
end

local function t_default_off_persisted_per_contact()
  -- klucz per kontakt ".disappearing"; brak wpisu = wylaczone (opt-in)
  assertIn('".disappearing"', SRC.storage, "F9 klucz persystencji")
  local body = fnBody(SRC.storage, "loadTtlSec")
  assertIn("return nil", body, "F9 domyslnie wylaczone")
end

local function t_placeholder_click_to_reveal()
  assertIn("Znikająca wiadomość — kliknij, aby odczytać", SRC.ui, "F9 placeholder")
  assertIn('useIcon("clock")', SRC.ui, "F9 ikona zegara")
  -- odliczanie od klikniecia (AFK-safe), nie od odebrania
  local body = fnBody(SRC.logic, "revealTimed")
  assertIn("revealed = true", body, "F9 reveal")
  assertIn("expiresAt = ", body, "F9 expiresAt")
  assertIn("ttlSec * 1000", body, "F9 odliczanie od odczytania")
end

local function t_countdown_format()
  assertIn("zniknie za ", SRC.ui, "F9 meta odliczania")
  local body = fnBody(SRC.ui, "formatCountdown")
  -- adaptacja padStart(2,"0") -> string.format("%02d"); M:SS floor(s/60)
  assertIn('"%02d"', body, "F9 sekundy z zerem wiodacym")
  assertIn("math.floor(s / 60)", body, "F9 format M:SS")
end

local function t_css_placeholder()
  assertIn(".arkszept-msg-timed{", SRC.ui, "F9 css placeholder")
  assertIn("dashed", SRC.ui, "F9 przerywana ramka")
  assertIn("cursor:pointer", SRC.ui, "F9 placeholder klikalny")
end

local function t_status_feedback_texts()
  assertIn('"Znikające wiadomości: " ..', SRC.ui, "F9 status wlaczenia")
  assertIn("Znikające wiadomości wyłączone", SRC.ui, "F9 status wylaczenia")
end

local function t_no_ttl_jargon_in_ui_strings()
  -- zero zargonu w tekstach UI (jak rp: kazdy tekst istnieje i nie
  -- zawiera "TTL"). Komentarze kodu nie sa tekstami UI (adaptacja D6).
  for _, s in ipairs({"Znikające wiadomości",
                      "Znikająca wiadomość — kliknij, aby odczytać",
                      "Znikające wiadomości wyłączone",
                      "zniknie za "}) do
    assertIn(s, SRC.ui, "F9 tekst UI: " .. s)
    assertNotIn("TTL", s, "F9 zargon w tekscie")
  end
end

local function t_ttl_view_scrolls_top()
  -- podwidok presetow czytany od gory; adaptacja scrollTop=0 ->
  -- applyScrollTop(0) w openTtlView
  local body = fnBody(SRC.ui, "openTtlView")
  assertIn("applyScrollTop(0)", body, "F9 scroll do gory")
end

local function t_sweep_and_unseen_clamp()
  -- sweep 1 s: ciche usuniecie; clamp unseenCount; zwolnienie payloadu
  -- (adaptacja revokeImageUrl — port nie ma blob URL, M9 voice)
  local body = fnBody(SRC.logic, "sweepExpired")
  assertIn("expiresAt", body, "F9 sweep wygaslonych")
  assertIn("math.min(", body, "F9 clamp unseenCount")
  assertIn("purgeEntry(e)", body, "F9 wspolne zwolnienie wpisu")
  local purge = fnBody(SRC.logic, "purgeEntry")
  assertIn("payload = nil", purge, "F9 zwolnienie payloadu")
  assertIn("onImagePurge", purge, "F7 zwolnienie plikow obrazu")
  -- sweep podpiety w init (1 s) przez interfejs timerow
  assertIn("sweepExpired", SRC.wiring, "F9 sweep w wiring")
  assertIn("every(", SRC.wiring, "F9 cykliczny timer sweep")
end

local function t_non_retroactive_and_own_copy_from_send()
  -- ttlSec tylko z ramki (wiring), nie z lokalnego toggle'a; wlasna
  -- kopia liczy od wyslania (sendText)
  assertIn("ttlSec = frame.ttlSec", SRC.wiring, "F9 ttl z ramki")
  local body = fnBody(SRC.logic, "sendText")
  assertIn("buildTextTimedInner", body, "F9 wariant czasowy wysylki")
  assertIn("entry.expiresAt", body, "F9 wlasna kopia liczy od wyslania")
end

-- ============ TestF10Delete — M5 (7) ============

local function t_entry_counter_and_session_fp()
  -- wpis niesie licznik ramki i odcisk epoki sesji; port: epoch =
  -- adaptacja sessionFp (hex fp8, logic.epochOf), stempel w wiring.onFrame
  assertIn("function M.epochOf", SRC.logic, "F10 epochOf")
  assertIn("entry.counter = parsedFrame.counter", SRC.logic, "F10 licznik")
  local body = fnBody(SRC.wiring, "onFrame")
  assertIn("epochOf(", body, "F10 stempel epoki na wpisie")
end

local function t_dispatch_delete_branch_and_tombstone()
  local body = fnBody(SRC.wiring, "onFrame")
  assertIn('frame.kind == "delete"', body, "F10 galaz DELETE")
  assertIn("deleteIncoming", body, "F10 dispatch DELETE")
  assertIn("Rozmówca usunął wiadomość", SRC.logic, "F10 nagrobek")
end

local function t_epoch_guard_fp8()
  -- DELETE tylko na wpisy biezacej epoki (inna epoka = cicho)
  local body = fnBody(SRC.logic, "deleteIncoming")
  assertIn("h.epoch", body, "F10 straznik epoki")
end

local function t_delete_action_ui()
  assertIn("arkszept-msg-del", SRC.ui, "F10 css/markup przycisku")
  assertIn("Usuń wiadomość", SRC.ui, "F10 tooltip akcji")
  for _, s in ipairs({"Usuń u siebie", "Usuń u obu stron", "Anuluj"}) do
    assertIn(s, SRC.ui, "F10 potwierdzenie: " .. s)
  end
  assertIn("arkszept-msg-confirm", SRC.ui, "F10 inline potwierdzenie")
end

local function t_remote_delete_gated_on_current_session()
  -- "Usun u obu stron" wymaga zgodnosci epoki, aktywnej sesji i
  -- wlaczonego szyfrowania (U7a: DELETE = ramka szyfrowana). Kotwica
  -- przy akcji + cialo bramki (wierniej niz stale okno znakowe z rp).
  local i = string.find(SRC.ui, "Usuń u obu stron", 1, true)
  assert(i, "F10 brak akcji zdalnej")
  local seg = string.sub(SRC.ui, math.max(1, i - 700), i + 400)
  assertIn("canDeleteRemote(", seg, "F10 akcja pod bramka")
  local gate = fnBody(SRC.ui, "canDeleteRemote")
  assertIn("epochOf(", gate, "F10 bramka epoki")
  assertIn("session.active", gate, "F10 bramka aktywnej sesji")
  assertIn("encryptOut", gate, "F10 bramka szyfrowania")
end

local function t_unseen_clamp_on_delete()
  local body = fnBody(SRC.logic, "deleteIncoming")
  assertIn("math.min(", body, "F10 clamp po usunieciu")
end

local function t_delete_uses_generic_echo()
  -- ramka DELETE w controlEcho z kind "del" -> generyczny status
  assertIn('kind = "del"', SRC.logic, "F10 echo generyczne")
end

-- ============ TestU2ComposerStatic — M5 (4) ============

local function t_bearer_chip()
  for _, s in ipairs({"arkszept-bearer-chip", "arkszept-bearer-menu",
                      "Telepatia", "Szept", " ▾", "aria-expanded"}) do
    assertIn(s, SRC.ui, "brak chipa nosnika: " .. s)
  end
  -- W3a: brak resztki disabled-telepatii od master toggla
  assertNotIn("Włącz Telepatię w ustawieniach", SRC.ui, "W3a")
  -- chip chowany przy braku kontaktu (nie martwy disabled)
  local body = fnBody(SRC.ui, "renderBearerChip")
  assertIn("arkszept-hidden", body, "W3a chip przy braku kontaktu")
end

local function t_ttl_chip()
  assertIn("arkszept-ttl-chip", SRC.ui, "brak chipa TTL")
end

local function t_settings_view()
  for _, s in ipairs({"arkszept-settings-btn", "arkszept-settings",
                      "arkszept-settings-back", "settingsOpen",
                      "arkszept.voice_autoplay"}) do
    assertIn(s, SRC.ui, "brak ustawien: " .. s)
  end
  -- W3d: notka o komponentach 3. stron poza kodem (plik w repo wystarczy)
  assertNotIn("THIRD-PARTY-NOTICES", SRC.ui, "W3d")
  assertNotIn("arkszept-settings-note", SRC.ui, "W3d")
end

local function t_bearer_sesyjny_szept()
  -- nosnik NIE persistuje: serializeContact bez pola, loader nie czyta
  local body = fnBody(SRC.storage, "serializeContact")
  assertNotIn("bearer =", body, "saveContacts ma nie zapisywac nosnika")
  local body2 = fnBody(SRC.storage, "loadContacts")
  assertNotIn('rawBearer', body2, "loadContacts ma nie czytac nosnika")
end

-- ============ TestU3MulticastStatic — M5 (1) ============

local function t_telepathy_1to1()
  -- multicast wylacznie szeptem: guard na sciezce telepatii (obecny
  -- sendFrameLines); recipient list dociera z M6, guard jest
  -- forward-compatible (adaptacja D6, osadzony uczciwie w istniejacym kodzie)
  assertIn("Telepatia jest 1:1", SRC.transport, "U3 telepatia 1:1")
end

-- ============ TestU7InterlockStatic — M5 (2) ============

local function t_gates()
  -- U7a: przy encryptOut OFF kontrolki szyfrowane bramkowane z powodami;
  -- bramka TTL i WIPE zywa od razu, obrazy/reakcje od M9/M6 (nota wyzej)
  assertIn("Obrazy wymagają szyfrowania — włącz „Szyfruj szepty”",
    SRC.ui, "U7 bramka obrazow")
  assertIn("Znikające wiadomości wymagają szyfrowania — włącz „Szyfruj szepty”",
    SRC.ui, "U7 bramka TTL")
  assertIn("Wymaga włączonego szyfrowania", SRC.ui, "U7 bramka ogolna")
end

local function t_can_react_gated()
  local body = fnBody(SRC.logic, "canReact")
  assertIn("encryptOut", body, "U7 reakcje bramkowane encryptOut")
end

-- ============ TestU8dEscapeLayers — M5 (1) ============

local function t_menu_i_nosnik_escape()
  -- menu kontaktu i dropdown nosnika zamykane Esc; adaptacja D6:
  -- brak DOM -> handler klawiszowy ui, stopPropagation przez adapter
  -- (gdy dostepny), zeby klient nie pozeral klawisza
  local body = fnBody(SRC.ui, "onRootKeydown")
  assertIn("Escape", body, "U8d galezie Escape")
  assertIn("closeMenu()", body, "U8d Escape zamyka menu")
  assertIn("bearerMenuOpen = false", body, "U8d Escape zamyka nosnik")
  assertIn("stopPropagation", body, "U8d propagacja stop")
end

-- ============ TestW3cdStatic — M5 (1) ============

local function t_ttl_miedzy_textarea_a_wyslij()
  -- adaptacja D6: brak DOM appendChild — kolejnosc pinowana przez
  -- konkatenacje w jednym builderze wiersza kompozera
  local body = fnBody(SRC.ui, "renderComposerRow")
  local i_ta = string.find(body, "arkszept-composer-input", 1, true)
  local i_ttl = string.find(body, "arkszept-tool-ttl", 1, true)
  local i_send = string.find(body, "arkszept-send-btn", 1, true)
  assert(i_ta and i_ttl and i_send, "W3c brak elementow wiersza kompozera")
  assert(i_ta < i_ttl and i_ttl < i_send,
    "W3c kolejnosc: pole | TTL | Wyślij")
  -- TTL poza toolbarem ikon (W3c)
  local tools = fnBody(SRC.ui, "renderComposerTools")
  assertNotIn("arkszept-tool-ttl", tools, "W3c TTL w toolbarze")
end

-- ============ TestW7MenuLabelStatic — M5 (1) ============

local function t_menu_label()
  -- adaptacja D6: brak addPopupMenuEntry w Mudlecie — odpowiednikiem
  -- jest etykieta panelu/aliasu; stara nazwa z working title zakazana
  assertIn('PANEL_LABEL = "ArkSzept"', SRC.ui, "W7 etykieta panelu")
  assertNotIn("Szyfrowane szepty", SRC.ui .. SRC.transport, "W7 stara nazwa")
end

return function()
  -- F7 (2)
  t_f2_checkbox_rerenders_pair_zone()
  t_f1b_menu_is_overlay()
  -- F9 (11)
  t_menu_label_and_tooltip()
  t_presets_locked_no_custom_field()
  t_default_off_persisted_per_contact()
  t_placeholder_click_to_reveal()
  t_countdown_format()
  t_css_placeholder()
  t_status_feedback_texts()
  t_no_ttl_jargon_in_ui_strings()
  t_ttl_view_scrolls_top()
  t_sweep_and_unseen_clamp()
  t_non_retroactive_and_own_copy_from_send()
  -- F10 (7)
  t_entry_counter_and_session_fp()
  t_dispatch_delete_branch_and_tombstone()
  t_epoch_guard_fp8()
  t_delete_action_ui()
  t_remote_delete_gated_on_current_session()
  t_unseen_clamp_on_delete()
  t_delete_uses_generic_echo()
  -- U2 (4)
  t_bearer_chip()
  t_ttl_chip()
  t_settings_view()
  t_bearer_sesyjny_szept()
  -- U3 (1)
  t_telepathy_1to1()
  -- U7 (2)
  t_gates()
  t_can_react_gated()
  -- U8d (1)
  t_menu_i_nosnik_escape()
  -- W3cd (1)
  t_ttl_miedzy_textarea_a_wyslij()
  -- W7 (1)
  t_menu_label()
end
