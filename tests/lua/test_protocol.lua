-- Testy M4 — port grupy A z rp tests/test_protocol.py (podzbiór M4 = 29
-- przypadków wg PLAN.md M4-D4). Strażnicy protokołu i fundamentu UI-v2
-- zaadaptowani do realiów paczki Mudlet (M4-D6): audyt źródeł Lua zamiast
-- TypeScript, QSS zamiast CSS, PNG-z-rejestru zamiast SVG-uikitu.
-- Adaptacje DOM-only zapisane w commicie M4a.
-- Runner: tests/lua/run.lua (zwroci run()).

local function read(path)
  local f = assert(io.open(path, "rb"), "brak pliku: " .. path)
  local s = f:read("*a")
  f:close()
  return s
end

-- źródła główne (krypto pomijane — strażnicy dotyczą logiki/UI)
local SRC = {
  logic = read("src/arkszept/logic.lua"),
  transport = read("src/arkszept/transport.lua"),
  wire = read("src/arkszept/wire.lua"),
  ui = read("src/arkszept/ui.lua"),
  wiring = read("src/arkszept/wiring.lua"),
  storage = read("src/arkszept/storage.lua"),
  timers = read("src/arkszept/timers.lua"),
  bootstrap = read("src/arkszept/bootstrap.lua"),
}
local ALL = table.concat({SRC.logic, SRC.transport, SRC.wire, SRC.ui,
  SRC.wiring, SRC.storage, SRC.timers, SRC.bootstrap}, "\n")

local function assertNotIn(bad, hay, what)
  assert(not string.find(hay, bad, 1, true),
    what .. " nadal zawiera: " .. bad)
end
local function assertIn(good, hay, what)
  assert(string.find(hay, good, 1, true),
    what .. " nie zawiera: " .. good)
end

-- --- T1: brak maszynerii ACK (WIPE bez ACK) ---
local function t_no_ack()
  -- UWAGA: "registerControlEcho" wyleciało z listy — nazwa nalezy do
  -- obecnej normy rp (index.ts:841, korelacja echa kontrolnego z pelnym
  -- identity operacji). Zakaz dotyczyl dawnej maszynerii ACK.
  local banned = {"INNER_ACK", "pendingAck", "ackPrompt", "wipeLog",
    "pendingWipes", "sendAck",
    "WIPE_ACK_TIMEOUT", "WIPE_LOG_MAX"}
  for _, bad in ipairs(banned) do
    assertNotIn(bad, ALL, "zrodla")
  end
end

-- --- T2: notki w wire.lua (werbatim z rp wire.js) ---
local function t_notice_strings()
  assertIn("szepcze do Ciebie tajemniczą wiadomość", SRC.wire, "wire.lua")
  assertIn("Szepczesz do ", SRC.wire, "wire.lua")
  assertIn("tajemniczą wiadomość", SRC.wire, "wire.lua")
end

-- --- T3: logika używa notek (adaptacja index_uses_notices) ---
local function t_logic_uses_notices()
  assertIn("noticeIncoming", SRC.logic, "logic.lua")
  assertIn("noticeEcho", SRC.logic, "logic.lua")
end

-- --- T4: maszyneria chowania linii precz (gag w triggerze, M3-D3) ---
local function t_hide_machinery_gone()
  local banned = {"hideLineElement", "requestHideLine", "onRender",
    "RenderableLine", "zaszyfrowana wiadomosc"}
  for _, bad in ipairs(banned) do
    assertNotIn(bad, ALL, "zrodla")
  end
end

-- --- T5: helper komendy szeptu ---
local function t_whisper_command_helper()
  assertIn("whisperCommand", SRC.wire, "wire.lua")
  assertIn("whisperCommand", SRC.logic, "logic.lua")
end

-- --- T6: silnik v2 przewiązany ---
local function t_v2_wired()
  for _, good in ipairs({"ContactMachine2", "Session2", "EntropyPool2",
      "armorPayload", "matchHeader2", "msgIdFromCounter", "parseFrame2",
      "sasFromFp8", "MARKER2", "makeKeygen2"}) do
    assertIn(good, SRC.wire, "wire.lua")
  end
  -- etykiety akcji i znacznik desync żyją w logice/UI (UI-v2 par. 1-2)
  for _, good in ipairs({"Sparuj", "Akceptuj", "Napraw szyfrowanie",
      "Zweryfikuj", "desync"}) do
    assert(string.find(SRC.ui .. SRC.logic, good, 1, true),
      "ui/logic nie zawiera: " .. good)
  end
  -- UNPAIR rozdziela przygotowanie ramki od usuniecia kluczy po transporcie;
  -- RESET_NOTIFY przekazuje wynik przygotowania i pelny sentRef transportowi.
  assertIn("clickUnpair()", SRC.logic, "logic.lua")
  assertIn("removePairingLocally()", SRC.logic, "logic.lua")
  assertIn("clickResetNotify()", SRC.logic, "logic.lua")
  assertIn('ctrl = "reset"', SRC.logic, "logic.lua")
end

-- --- T7/T8: maszyneria v1 wycięta ---
local function t_v1_gone()
  local bannedTs = {"PBKDF2", "passphrase", "deriveKeyMaterial",
    "keyInput", "applyKey", "buildReqInner", "matchSecretHeader",
    "encryptInner", "decryptBlob", "aesKey", "fingerprint",
    "randAlpha", "allocMsgId", "makeReqId", '"123ABC"'}
  for _, bad in ipairs(bannedTs) do
    assertNotIn(bad, SRC.logic .. SRC.ui .. SRC.wiring, "logic/ui/wiring")
  end
  local bannedWire = {'"123ABC"', "matchSecretHeader", "buildReqInner",
    "buildTextInner", "INNER_ACK", "INNER_WIPE", "INNER_TEXT"}
  for _, bad in ipairs(bannedWire) do
    assertNotIn(bad, SRC.wire, "wire.lua")
  end
end

-- --- T9: tokeny UI-v2 (wartości 1:1) ---
local EXPECTED_TOKENS = {
  bg = "#14161a", surface = "#1d2026", surface2 = "#232730",
  text = "#e6e8ec", textDim = "#9aa0ab", accent = "#d99a4e",
  ok = "#6fbf73", danger = "#d9534f", border = "#2c313a",
}
local function parseTokens()
  local i = string.find(SRC.ui, "ARKSZEPT_TOKENS", 1, true)
  assert(i, "brak bloku ARKSZEPT_TOKENS w ui.lua")
  local block = string.sub(SRC.ui, i, i + 1200)
  local out = {}
  for k, v in string.gmatch(block, "(%w+)%s*=%s*\"(#[0-9a-fA-F]+)\"") do
    out[k] = string.lower(v)
  end
  return out
end
local function t_tokens_defined()
  local tokens = parseTokens()
  for name, hexv in pairs(EXPECTED_TOKENS) do
    assert(tokens[name] == hexv,
      "token " .. name .. " ~= " .. hexv .. " (jest: " .. tostring(tokens[name]) .. ")")
  end
end

-- --- T10: QSS wyłącznie na tokenach arkszept (adapt var(--popup-*)) ---
local function t_css_sw_vars_only()
  assertNotIn("var(--popup", SRC.ui, "ui.lua")
  for name in pairs(EXPECTED_TOKENS) do
    local cssName = "--arkszept-" .. name
    assertIn(cssName, SRC.ui, "ui.lua")
  end
end

-- --- T11: kontrast >= 4.5 (pary obowiązkowe UI-v2 par. 5) ---
local function relLum(hex)
  local h = string.sub(hex, 2)
  local function byte(i)
    return tonumber(string.sub(h, i, i + 1), 16) / 255.0
  end
  local function lin(c)
    if c <= 0.03928 then return c / 12.92 end
    return math.pow((c + 0.055) / 1.055, 2.4)
  end
  return 0.2126 * lin(byte(1)) + 0.7152 * lin(byte(3)) + 0.0722 * lin(byte(5))
end
local function contrast(fg, bg)
  local l1, l2 = relLum(fg), relLum(bg)
  if l1 < l2 then l1, l2 = l2, l1 end
  return (l1 + 0.05) / (l2 + 0.05)
end
local CONTRAST_PAIRS = {
  {"text", "bg"}, {"text", "surface"}, {"text", "surface2"},
  {"textDim", "bg"}, {"textDim", "surface"}, {"textDim", "surface2"},
  {"bg", "accent"}, {"accent", "bg"}, {"accent", "surface2"},
  {"ok", "surface"}, {"ok", "surface2"}, {"danger", "bg"},
}
local function t_contrast_pairs()
  local tokens = parseTokens()
  for _, pair in ipairs(CONTRAST_PAIRS) do
    local r = contrast(tokens[pair[1]], tokens[pair[2]])
    assert(r >= 4.5,
      "kontrast " .. pair[1] .. "-na-" .. pair[2] .. " = " ..
      string.format("%.2f", r) .. " < 4.5")
  end
end

-- --- T12: uikit ikon (adaptacja: rejestr PNG UI-D9, siatka SVG N/A) ---
local function t_uikit_icons()
  assertIn("ARKSZEPT_ICONS", SRC.ui, "ui.lua")
  for _, name in ipairs({"lock-open", "lock-closed", "lock-slashed",
      "shield-exclaim", "shield-check", "plus", "dots", "arrow-back",
      "check", "clock", "star", "telepathy", "mic", "image", "gear",
      "file", "speaker", "speaker-off", "smile"}) do
    assertIn('"' .. name .. '"', SRC.ui, "ui.lua")
  end
end

-- --- T13: zero zasobów zewnętrznych ---
local function t_no_external()
  assertNotIn("http", ALL, "zrodla")
end

-- --- T14: znacznik kanału i klasy dymków ---
local function t_channel_marker()
  assertIn("arkszept-msg-chan", SRC.ui, "ui.lua")
  assertIn("arkszept-msg-own", SRC.ui, "ui.lua")
  assertIn("arkszept-msg-in", SRC.ui, "ui.lua")
end

-- --- T15: tarcza 4 stany ---
local function t_shield()
  for _, s in ipairs({"renderShield", "arkszept-shield", "lock-open",
      "shield-exclaim", "shield-check", "lock-slashed"}) do
    assertIn(s, SRC.ui, "ui.lua")
  end
end

-- --- T16: widok SAS ---
local function t_sas_view()
  for _, s in ipairs({"arkszept-sasview", "arrow-back",
      "Potwierdzam zgodność", "sasViewOpen", "arkszept-sas-back"}) do
    assertIn(s, SRC.ui, "ui.lua")
  end
end

-- --- T17: kolory dymków per UI-v2 par. 5 ---
local function t_bubble_colors()
  assert(string.find(SRC.ui, "arkszept%-msg%-own[^%}]*surface", 1),
    "dymek wlasny ma byc na surface")
  assert(string.find(SRC.ui, "arkszept%-msg%-in[^%}]*surface2", 1),
    "dymek obcy ma byc na surface-2")
end

-- --- T18: baner ---
local function t_banner()
  for _, s in ipairs({"renderBanner", "arkszept-banner",
      "Napraw szyfrowanie"}) do
    assertIn(s, SRC.ui, "ui.lua")
  end
end

-- --- T19: flaga desync RAM-only ---
local function t_desync_ram_only()
  -- logika stawia flagę
  assert(string.find(SRC.logic, "desync%s*=%s*true"), "brak c.desync = true")
  -- storage NIE persistuje flagi (serializacja bez desync)
  local i = string.find(SRC.storage, "serialize", 1, true) or
    string.find(SRC.storage, "saveContacts", 1, true)
  assert(i, "brak funkcji zapisu kontaktow w storage.lua")
  local body = string.sub(SRC.storage, i, i + 1500)
  assertNotIn("desync", body, "storage.lua (zapis)")
end

-- --- T20: priorytet banera desync > oferta > wlasna oferta > SAS ---
local function t_banner_priority()
  local i = string.find(SRC.ui, "function renderBanner", 1, true)
  assert(i, "brak renderBanner")
  local body = string.sub(SRC.ui, i, i + 5000)
  local iDesync = string.find(body, "desync", 1, true)
  local iOffer = string.find(body, "canAcceptOffer", 1, true) or
    string.find(body, "incoming", 1, true)
  local iOwnOffer = string.find(body, "pendingCount", 1, true)
  local iSas = string.find(body, "verified", 1, true)
  assert(iDesync and iOffer and iOwnOffer and iSas, "brak gałęzi banera")
  assert(iDesync < iOffer, "priorytet: desync przed ofertą")
  assert(iOffer < iOwnOffer, "priorytet: oferta przychodzaca przed wlasną")
  assert(iOwnOffer < iSas, "priorytet: wlasna oferta przed SAS")
end

-- --- T21: czyszczenie desync >= 4 ścieżek ---
local function t_desync_cleared()
  local n = 0
  for _ in string.gmatch(SRC.logic .. SRC.ui, "desync%s*=%s*false") do
    n = n + 1
  end
  assert(n >= 4, "za mało ścieżek czyszczenia desync: " .. n)
end

-- --- T22: tooltipy parowania werbatim ---
local function t_pair_tooltips()
  for _, s in ipairs({
      "Ustal szyfrowane połączenie z tym kontaktem",
      "Wygeneruj nowe klucze szyfrowania (stare przestaną działać)",
      "Wygeneruj nowe klucze i przywróć szyfrowanie"}) do
    assertIn(s, SRC.ui, "ui.lua")
  end
end

-- --- T23: overlay Pomocy ---
local function t_help_overlay()
  for _, s in ipairs({"arkszept-help", "helpOpen", "arkszept-help-back"}) do
    assertIn(s, SRC.ui, "ui.lua")
  end
end

-- --- T24: stary pasek akcji precz ---
local function t_old_actionbar_gone()
  for _, bad in ipairs({"pairHost", "wipeInlineHost", "confirmWipe",
      "Wyczysc historie", "Powiadom o resecie", "Zweryfikowano"}) do
    assertNotIn(bad, ALL, "zrodla")
  end
end

-- --- T25: teksty onboarding werbatim ---
local function t_empty_strings()
  for _, s in ipairs({
      "Ta rozmowa nie jest jeszcze szyfrowana",
      "Szyfrowane od Ciebie do rozmówcy — serwer gry nie widzi treści"}) do
    assertIn(s, SRC.ui, "ui.lua")
  end
end

-- --- T26: struktura empty state ---
local function t_empty_structure()
  local i = string.find(SRC.ui, "function renderEmptyOnboarding", 1, true)
  assert(i, "brak renderEmptyOnboarding")
  local body = string.sub(SRC.ui, i, i + 2000)
  for _, s in ipairs({"lock-open", "arkszept-empty-icon",
      "arkszept-empty-cta", "arkszept-empty-cap", '"Sparuj"',
      "pairTooltip(c)", "doPairClick"}) do
    assertIn(s, body, "renderEmptyOnboarding")
  end
end

-- --- T27: gauntlet empty state (stan niesparowany + pusta historia) ---
local function t_empty_gating()
  local i = string.find(SRC.ui, "function renderHistory", 1, true)
  assert(i, "brak renderHistory")
  local body = string.sub(SRC.ui, i, i + 2500)
  assertIn("renderEmptyOnboarding(c)", body, "renderHistory")
  assertIn('"niesparowany"', body, "renderHistory")
  assert(string.find(body, "#c%.history%s*==%s*0"), "empty tylko przy pustej historii")
end

-- --- T28: widoczny stan fokusu/hover (adaptacja :focus-visible) ---
local function t_focus_visible()
  -- UI-MUDLET 4.4: brak fokusu klawiatury na labelach -> nawigacja
  -- myszą; odpowiednikiem :focus-visible jest stan :hover QSS.
  assertIn(":hover", SRC.ui, "ui.lua")
  assertIn("outline", SRC.ui, "ui.lua")
end

-- --- T29: cele dotyku 32px menu / 28px kontrolki ---
local function t_touch_targets()
  assert(string.find(SRC.ui, "min%-height:32px"), "cele dotyku menu < 32px")
  assert(string.find(SRC.ui, "min%-height:28px"), "kontrolki paska != 28px")
end

return function()
  t_no_ack()
  t_notice_strings()
  t_logic_uses_notices()
  t_hide_machinery_gone()
  t_whisper_command_helper()
  t_v2_wired()
  t_v1_gone()
  t_tokens_defined()
  t_css_sw_vars_only()
  t_contrast_pairs()
  t_uikit_icons()
  t_no_external()
  t_channel_marker()
  t_shield()
  t_sas_view()
  t_bubble_colors()
  t_banner()
  t_desync_ram_only()
  t_banner_priority()
  t_desync_cleared()
  t_pair_tooltips()
  t_help_overlay()
  t_old_actionbar_gone()
  t_empty_strings()
  t_empty_structure()
  t_empty_gating()
  t_focus_visible()
  t_touch_targets()
end
