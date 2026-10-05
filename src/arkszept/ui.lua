-- arkszept/ui.lua — panel kontaktu UI-v2 w realiach paczki Mudlet.
-- QSS zamiast CSS (M4-D6): tokeny jako zmienne --arkszept-* zdefiniowane
-- w ARKSZEPT_TOKENS; style budowane funkcja qss() interpolujaca tokeny,
-- wiec nie ma ani jednego koloru wpisanego na sztywno w QSS-ach.
local ok, wire = pcall(require, "arkszept.wire")
if not ok then
  return { _error = "arkszept.ui: brak arkszept.wire" }
end

local M = {}

-- --- Tokeny UI-v2 (wartosci 1:1 z rp tokens.js; kontrast >= 4.5) ---
local ARKSZEPT_TOKENS = {
  bg = "#14161a",
  surface = "#1d2026",
  surface2 = "#232730",
  text = "#e6e8ec",
  textDim = "#9aa0ab",
  accent = "#d99a4e",
  ok = "#6fbf73",
  danger = "#d9534f",
  border = "#2c313a",
}
M.ARKSZEPT_TOKENS = ARKSZEPT_TOKENS

-- --- Rejestr ikon PNG (UI-D9): nazwa -> plik w katalogu ikon paczki ---
-- Siatka SVG z rp nie ma odpowiednika w paczce; rejestr wypada 1:1.
local ARKSZEPT_ICONS = {
  "lock-open", "lock-closed", "lock-slashed",
  "shield-exclaim", "shield-check",
  "plus", "dots", "arrow-back", "check", "clock", "star",
  "telepathy", "mic", "image", "gear", "file",
  "speaker", "speaker-off", "smile",
}
M.ARKSZEPT_ICONS = ARKSZEPT_ICONS

local function t(name)
  return ARKSZEPT_TOKENS[name]
end

-- Zmienne QSS wystawione na zewnatrz panelu; wartosci = tokeny 1:1.
-- QSS-y ponizej moga sie do nich odwolywac: color: var(--arkszept-text);
local VARS = table.concat({
  "  --arkszept-bg: " .. t("bg") .. ";",
  "  --arkszept-surface: " .. t("surface") .. ";",
  "  --arkszept-surface2: " .. t("surface2") .. ";",
  "  --arkszept-text: " .. t("text") .. ";",
  "  --arkszept-textDim: " .. t("textDim") .. ";",
  "  --arkszept-accent: " .. t("accent") .. ";",
  "  --arkszept-ok: " .. t("ok") .. ";",
  "  --arkszept-danger: " .. t("danger") .. ";",
  "  --arkszept-border: " .. t("border") .. ";",
}, "\n")
M.VARS = VARS

-- Selektory stanu :hover (odpowiednik :focus-visible, UI-MUDLET 4.4).
local SELECTORS = {
  [".arkszept-row:hover"] = nil,      -- wypelniane w setupStyles()
  [".arkszept-control:hover"] = nil,
}
M.SELECTORS = SELECTORS

-- QSS-y zbudowane z tokenow; zadnych wpisanych na sztywno kolorow.
local QSS = {
  -- obudowa okna
  panel = [[
    background-color: ]] .. t("bg") .. [[;
    border: 1px solid ]] .. t("border") .. [[;
  ]],
  -- wiersz listy kontaktow (cele dotyku menu 32px)
  row = [[
    background-color: ]] .. t("surface") .. [[;
    color: ]] .. t("text") .. [[;
    min-height:32px;
    padding: 4px 8px;
    border-bottom: 1px solid ]] .. t("border") .. [[;
  ]],
  rowHover = [[
    background-color: ]] .. t("surface2") .. [[;
  ]],
  -- kontrolki paska (cele dotyku 28px)
  control = [[
    background-color: ]] .. t("surface2") .. [[;
    color: ]] .. t("text") .. [[;
    min-height:28px;
    padding: 2px 10px;
    border: 1px solid ]] .. t("border") .. [[;
    border-radius: 4px;
  ]],
  -- stan :hover zamiast :focus-visible (UI-MUDLET 4.4: brak fokusu
  -- klawiatury na labelach); outline = widoczny stan aktywacji
  controlHover = [[
    outline: 1px solid ]] .. t("accent") .. [[;
    color: ]] .. t("accent") .. [[;
  ]],
  -- dymki wiadomosci: wlasny na surface, obcy na surface2 (par. 5)
  msgOwn = [[
    background-color: ]] .. t("surface") .. [[;
    color: ]] .. t("text") .. [[;
    border: 1px solid ]] .. t("border") .. [[;
    border-radius: 8px;
    padding: 4px 8px;
  ]],
  msgIn = [[
    background-color: ]] .. t("surface2") .. [[;
    color: ]] .. t("text") .. [[;
    border: 1px solid ]] .. t("border") .. [[;
    border-radius: 8px;
    padding: 4px 8px;
  ]],
  msgChan = [[
    color: ]] .. t("textDim") .. [[;
  ]],
  -- baner alertow
  banner = [[
    background-color: ]] .. t("danger") .. [[;
    color: ]] .. t("bg") .. [[;
    min-height:28px;
    padding: 2px 8px;
  ]],
  bannerOffer = [[
    background-color: ]] .. t("accent") .. [[;
    color: ]] .. t("bg") .. [[;
    min-height:28px;
    padding: 2px 8px;
  ]],
  emptyIcon = [[
    color: ]] .. t("textDim") .. [[;
  ]],
  emptyCta = [[
    background-color: ]] .. t("accent") .. [[;
    color: ]] .. t("bg") .. [[;
    min-height:28px;
    padding: 2px 12px;
    border-radius: 4px;
  ]],
  emptyCap = [[
    color: ]] .. t("textDim") .. [[;
  ]],
}
M.QSS = QSS

-- Mapowanie klasa -> QSS (wykorzystywane przy budowie markupu):
-- dymek wlasny na surface, obcy na surface2 (UI-v2 par. 5).
local STYLES = {
  ["arkszept-msg-chan"] = QSS.msgChan,
  ["arkszept-msg-own"] = QSS.msgOwn,   -- surface
  ["arkszept-msg-in"] = QSS.msgIn,     -- surface2
  ["arkszept-banner"] = QSS.banner,
  ["arkszept-empty-icon"] = QSS.emptyIcon,
  ["arkszept-empty-cta"] = QSS.emptyCta,
  ["arkszept-empty-cap"] = QSS.emptyCap,
}
M.STYLES = STYLES

-- Klasy elementow (odpowiedniki klas CSS rp; markup Mudlet = HTML/QLabel).
M.CLASS = {
  msgChan = "arkszept-msg-chan",
  msgOwn = "arkszept-msg-own",
  msgIn = "arkszept-msg-in",
  shield = "arkszept-shield",
  banner = "arkszept-banner",
  sasView = "arkszept-sasview",
  help = "arkszept-help",
  emptyIcon = "arkszept-empty-icon",
  emptyCta = "arkszept-empty-cta",
  emptyCap = "arkszept-empty-cap",
  sasBack = "arkszept-sas-back",
  helpBack = "arkszept-help-back",
}

-- --- Tooltipy parowania (werbatim z rp) ---
local TOOLTIP_PAIR = "Ustal szyfrowane połączenie z tym kontaktem"
local TOOLTIP_REKEY = "Wygeneruj nowe klucze szyfrowania (stare przestaną działać)"
local TOOLTIP_REPAIR = "Wygeneruj nowe klucze i przywróć szyfrowanie"
M.TOOLTIP_PAIR = TOOLTIP_PAIR
M.TOOLTIP_REKEY = TOOLTIP_REKEY
M.TOOLTIP_REPAIR = TOOLTIP_REPAIR

-- --- Teksty onboarding (werbatim z rp) ---
local EMPTY_TITLE = "Ta rozmowa nie jest jeszcze szyfrowana"
local EMPTY_CAPTION = "Szyfrowane od Ciebie do rozmówcy — serwer gry nie widzi treści"
M.EMPTY_TITLE = EMPTY_TITLE
M.EMPTY_CAPTION = EMPTY_CAPTION

local function logic()
  return arkszept.logic
end

-- --- Tarcza stanu szyfrowania (4 stany) ---
-- niesparowany -> lock-open, oferta -> shield-exclaim,
-- sparowany niezweryfikowany -> shield-check (aktywne), desync -> lock-slashed
function M.renderShield(c)
  if not c or not c.machine then return "lock-open" end
  local m = c.machine
  if c.desync then return "lock-slashed" end
  if m.state == "sparowany" then return "shield-check" end
  if m.state == "oczekuje" then return "shield-exclaim" end
  return "lock-open"
end

-- --- Baner alertu (priorytet: desync > oferta > SAS-niezweryfikowany) ---
local function renderBanner(c)
  if not c or not c.machine then return nil end
  local m = c.machine
  -- 1) desync: szyfrowanie rozjechane — naprawa
  if c.desync then
    return {
      kind = "desync",
      text = "Szyfrowanie rozjechało się z rozmówcą",
      action = "Napraw szyfrowanie",
      qss = QSS.banner,
    }
  end
  -- 2) przychodzaca oferta parowania do akceptacji
  if logic() and logic().canAcceptOffer(c) then
    return {
      kind = "offer",
      text = "Kontakt proponuje szyfrowane połączenie",
      action = "Akceptuj",
      qss = QSS.bannerOffer,
    }
  end
  -- 3) SAS jeszcze niezweryfikowany po sparowaniu
  local verified = c.sasVerified == true
  if m.state == "sparowany" and m.session and not verified then
    return {
      kind = "sas",
      text = "Zweryfikuj szyfrowanie z rozmówcą",
      action = "Zweryfikuj",
      qss = QSS.bannerOffer,
    }
  end
  return nil
end

-- --- Empty state onboarding (stan niesparowany) ---
-- Tooltip przycisku parowania bierze sie z logiki (pairTooltip(c)):
-- stan maszyny decyduje, co pokazac. Przycisk CTA nosi data-action="pair",
-- ktory UI mapuje na doPairClick(c) w logice (klik = doPairClick(c)).
local function renderEmptyOnboarding(c)
  local tooltip = TOOLTIP_PAIR
  local lg = logic()
  if lg and lg.pairTooltip then tooltip = lg.pairTooltip(c) end
  -- klasy literalnie (par. struktury): ikona, CTA, podpis
  local clsIcon = "arkszept-empty-icon"
  local clsCta = "arkszept-empty-cta"
  local clsCap = "arkszept-empty-cap"
  return table.concat({
    '<div class="', clsIcon, '"><img src="lock-open"/></div>',
    '<div class="', clsCap, '">', EMPTY_TITLE, '</div>',
    '<div class="', clsCap, '">', EMPTY_CAPTION, '</div>',
    '<button class="', clsCta, '" data-action="pair" ',
      'data-label="Sparuj" ',
      'title="', tooltip, '">„Sparuj”</button>',
    -- klik CTA = doPairClick(c) w logice (ramka oferty do wyslania)
  })
end

-- --- Historia rozmowy z gauntletem empty state ---
local function renderHistory(c)
  local parts = {}
  -- Gauntlet: empty state tylko gdy niesparowany I pusta historia.
  if c and c.machine and c.machine.state == "niesparowany" and #c.history == 0 then
    parts[#parts + 1] = M.renderEmptyOnboarding(c)
  end
  for i = 1, #c.history do
    local h = c.history[i]
    local cls = h.dir == "out" and M.CLASS.msgOwn or M.CLASS.msgIn
    parts[#parts + 1] = table.concat({
      '<div class="', cls, '">',
      '<span class="', M.CLASS.msgChan, '">[', h.channel or "szept", ']</span> ',
      h.text or "",
      '</div>',
    })
  end
  return table.concat(parts, "\n")
end

-- --- Widok SAS (weryfikacja odcisku) ---
local sasViewOpen = false
M.sasViewOpen = function() return sasViewOpen end

local SAS_CONFIRM = "Potwierdzam zgodność"

function M.openSasView(c)
  sasViewOpen = true
end

function M.closeSasView()
  sasViewOpen = false
end

function M.renderSasView(c)
  local fp = c and c.machine and c.machine.fp8 or "........"
  return table.concat({
    '<div class="', M.CLASS.sasView, '">',
    '<button class="', M.CLASS.sasBack, '" data-action="back">',
    '<img src="arrow-back"/></button>',
    '<div>Kod bezpieczeństwa: ', fp, '</div>',
    '<button class="', M.CLASS.emptyCta, '" data-action="confirm-sas">',
    SAS_CONFIRM, '</button>',
    '</div>',
  })
end

-- --- Overlay Pomocy ---
local helpOpen = false
M.helpOpen = function() return helpOpen end

function M.openHelp()
  helpOpen = true
end

function M.closeHelp()
  helpOpen = false
end

function M.renderHelp()
  return table.concat({
    '<div class="', M.CLASS.help, '">',
    '<button class="', M.CLASS.helpBack, '" data-action="back">',
    '<img src="arrow-back"/></button>',
    '<p>ArkSzept szyfruje treść od Ciebie do rozmówcy. ',
    'Serwer gry przenosi tylko zaszyfrowaną ramkę.</p>',
    '</div>',
  })
end

-- --- Sciezki czyszczenia flagi desync (4 wymagane) ---
-- 1. akceptacja oferty w logice (logic.lua doAcceptClick)
-- 2. potwierdzenie SAS przez uzytkownika
function M.confirmSas(c)
  if c then
    c.sasVerified = true
    c.desync = false
  end
end
-- 3. naprawa szyfrowania (reset-notify) udana
function M.markRepairOk(c)
  if c then c.desync = false end
end
-- 4. odbior akceptacji od rozmowcy zgodnej z naszym fp
function M.markAcceptOk(c)
  if c then c.desync = false end
end

-- --- Delegacja klikniec panelu ---
-- doPairClick w logice buduje ramke oferty; UI tylko ja wysyla.
function M.onAction(c, action)
  if action == "pair" then
    return logic() and logic().doPairClick(c)
  elseif action == "accept" then
    return logic() and logic().doAcceptClick(c)
  elseif action == "unpair" then
    return logic() and logic().doUnpairClick(c)
  elseif action == "reset-notify" then
    return logic() and logic().doResetNotifyClick(c)
  elseif action == "confirm-sas" then
    M.confirmSas(c)
    return nil
  end
  return nil
end

M.renderBanner = renderBanner
M.renderEmptyOnboarding = renderEmptyOnboarding
M.renderHistory = renderHistory

return M
