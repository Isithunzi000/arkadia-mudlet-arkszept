-- arkszept/ui.lua — panel kontaktu UI-v2 w realiach paczki Mudlet.
-- QSS zamiast CSS (M4-D6): tokeny jako zmienne --arkszept-* zdefiniowane
-- w ARKSZEPT_TOKENS; style budowane funkcja qss() interpolujaca tokeny,
-- wiec nie ma ani jednego koloru wpisanego na sztywno w QSS-ach.
local ok, wire = pcall(require, "arkszept.wire")
if not ok then
  return { _error = "arkszept.ui: brak arkszept.wire" }
end
local okVos, vos = pcall(require, "arkszept.vos")
if not okVos then
  return { _error = "arkszept.ui: brak arkszept.vos" }
end

local M = {}

-- Forward: hook przerysowania (M10b); definicja przy adapterze panelu.
-- Widoczny jako upvalue dla renderHistory/renderContactList ponizej.
local notify
-- Forward: switchTo musi widziec ten sam kontroler co setIosController.
local iosController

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
-- Warianty piktogramow pinuja decyzje ownera (W3e, 2026-09-25):
-- - "telepathy" = wariant B (glowa + promienie) — wylacznie przy meta
--   wpisu historii niesionego telepatia;
-- - "speaker"/"speaker-off" = wariant 4 (prosty glosnik ON/OFF).
local ARKSZEPT_ICONS = {
  "lock-open", "lock-closed", "lock-slashed",
  "shield-exclaim", "shield-check",
  "plus", "dots", "arrow-back", "check", "clock", "star",
  "telepathy", "mic", "image", "gear", "file", "help",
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

-- Helper ikony: markup img z rejestru PNG (UI-D9).
local function useIcon(name)
  return '<img class="arkszept-ic" src="' .. name .. '"/>'
end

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

-- --- Tarcza stanu szyfrowania (dg renderShield, index.ts:3835-3872) ---
-- 4 stany (kolejnosc = priorytet): lock-slashed (sparowany + encryptOut
-- OFF) > lock-open (brak parowania) > shield-exclaim (niezweryfikowany)
-- > shield-check (zweryfikowany). desync NIE jest stanem tarczy — ma
-- swoj baner. paired = sparowany + sesja aktywna (closure-aware).
-- Zwraca (ikona, tooltip) — dg 3860-3871 (btn.title).
function M.renderShield(c)
  if not c or not c.machine then return "lock-open", "Rozmowa nie jest szyfrowana" end
  local m = c.machine
  local paired = m.state == "sparowany" and logic() ~= nil
    and logic().sessionActive(m.session)
  if paired and c.encryptOut == false then
    return "lock-slashed", "Szyfrowanie wyłączone — wiadomości wychodzą jawnie"
  elseif not paired then
    return "lock-open", "Rozmowa nie jest szyfrowana"
  elseif not m.verified then
    return "shield-exclaim", "Sparowano — zweryfikuj kod bezpieczeństwa"
  end
  return "shield-check", "Połączenie zweryfikowane"
end

-- --- Baner alertu (dg renderBanner, index.ts:3925-4009) ---
-- Priorytet: desync > przychodzaca oferta (m.incoming: canAcceptOffer ->
-- Akceptuj/Odrzuc, inaczej skrzyzowanie bez CTA) > wlasna oczekujaca oferta
-- z lokalnym Anuluj > SAS niezweryfikowany (bramkowany encryptOut) >
-- niesparowany z niepusta historia.
local sasViewOpen; local function renderBanner(c)
  -- otwarty widok SAS uwalnia ~52 px historii (jego CTA otwiera ten widok;
  -- strzalka Wroc i CTA nakladaly sie w waskim viewporcie — audit-7)
  if sasViewOpen then return nil end
  if not c or not c.machine then return nil end
  local m = c.machine
  -- 1) desync: klucze rozjechane — naprawa (dg 3926-3944)
  if c.desync then
    local text = "Nie można odszyfrować wiadomości — klucze obu stron"
      .. " się rozminęły. Kliknij „Napraw szyfrowanie” i sparuj ponownie."
    return {
      kind = "desync",
      text = text,
      title = text, -- ellipsis ucina — pelna tresc do tooltipu (W1)
      action = "Napraw szyfrowanie",
      actionTooltip = "Wysyła do rozmówcy sygnał naprawy i kasuje parowanie po Twojej stronie", -- 1 linia: brzmienie F1 (dg 3912)
      qss = QSS.banner,
    }
  end
  -- 2) przychodzaca oferta parowania (dg 3946-3973)
  if m.incoming then
    if logic() and logic().canAcceptOffer(c) then
      local text = "Oferta parowania od " .. tostring(c.name)
        .. " — zaakceptuj, aby ustalić szyfrowane połączenie."
      return {
        kind = "offer",
        text = text,
        title = text, -- ellipsis ucina — pelna tresc do tooltipu (W1)
        action = "Akceptuj",
        actionTooltip = "Akceptuj otrzymaną ofertę parowania",
        -- B6: jawne odrzucenie oferty — rozmowca dostaje PAIR_REJECT
        -- (rp baner oferty, index.ts:3958-3963; tooltipe werbatim)
        action2 = "Odrzuć",
        action2Tooltip = "Odrzucasz ofertę parowania — rozmówca dowie się o odrzuceniu", -- 1 linia: F1 (dg 3935)
        qss = QSS.bannerOffer,
      }
    end
    -- skrzyzowane oferty u strony LO: tylko info, bez CTA (dg 3965-3971)
    local text = "Obie strony wysłały ofertę naraz — poczekaj,"
      .. " aż rozmówca zaakceptuje Twoją."
    return {
      kind = "crossed",
      text = text,
      title = text, -- ellipsis ucina — pelna tresc do tooltipu (W1)
      qss = QSS.banner,
    }
  end
  -- 3) wlasna oferta oczekuje na decyzje; anulowanie jest calkowicie lokalne
  if m.pendingCount and m.pendingCount() > 0 then
    local text = m.state == "sparowany"
      and "Wysłana oferta ponownego parowania oczekuje na decyzję rozmówcy."
      or "Wysłana oferta parowania oczekuje na decyzję rozmówcy."
    return {
      kind = "own-offer",
      text = text,
      title = text,
      action = "Anuluj ofertę",
      actionTooltip = "Anuluje wyłącznie lokalną oczekującą ofertę — bez wysyłania komendy",
      qss = QSS.banner,
    }
  end
  -- 4) SAS jeszcze niezweryfikowany po sparowaniu (dg 3975-3988;
  -- verified = flaga MASZYNY, bramka encryptOut — jawne szepty nie
  -- wymagaja weryfikacji)
  if m.state == "sparowany" and logic() and logic().sessionActive(m.session)
      and not m.verified and c.encryptOut ~= false then
    local text = "Kod bezpieczeństwa do sprawdzenia — porównaj go"
      .. " z rozmówcą poza grą."
    return {
      kind = "sas",
      text = text,
      title = text, -- ellipsis ucina — pelna tresc do tooltipu (W1)
      action = "Zweryfikuj",
      actionTooltip = "Otwiera widok kodu bezpieczeństwa",
      qss = QSS.bannerOffer,
    }
  end
  -- 5) niesparowany z niepusta historia (dg U2 3990-4006): stan
  -- wymagajacy akcji nie kryje sie w menu; pusta historia zostaje
  -- z duzym CTA onboardingowym (renderEmptyOnboarding)
  if m.state == "niesparowany" and c.history and #c.history > 0 then
    local text = "Rozmowa niesparowana"
    return {
      kind = "unpaired",
      text = text,
      -- dg 3997: title ROZNI sie od text (pelne wyjasnienie)
      title = "Ta rozmowa nie jest szyfrowana — sparuj, aby ustalić klucze",
      action = "Sparuj",
      actionTooltip = logic() and logic().pairTooltip(c) or nil,
      qss = QSS.banner,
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
local inlineMode = nil -- "add" | "edit" | nil (formularz kontaktu w strefie historii, W3b)

-- F6/E1: straznik niezapisanych zmian formularza 1:1 z norma (dg
-- showInlineGuard 5369-5429 / www showFormGuard 1462-1500). Wartosci pol
-- zgłasza host przez setInlineValues (mirror cmdline, R4); dirty liczy sie
-- jednozrodlowo tu, jak w normie. Wlasny trim, bo trimEdges jest niżej.
local inlineValues = nil -- {name=..., genitive=..., dative=...} zgłoszone przez host
local inlineGuardAction = nil -- akcja odlozona (wykona sie po Zapisz/Odrzuć)
local inlineGuardShown = false

local function trimF6(s)
  return (tostring(s or ""):gsub("^%s+", ""):gsub("%s+$", ""))
end

-- Host zgłasza wartosci formy przy otwarciu i kazdej zmianie mirrora.
function M.setInlineValues(mode, values)
  if values == nil then
    inlineValues = nil
    return
  end
  inlineValues = {
    name = tostring(values.name or ""),
    genitive = tostring(values.genitive or ""),
    dative = tostring(values.dative or ""),
  }
end

-- F6: add = dowolne pole niepuste po trim (dg 5500 / www addIsDirty 1450);
-- edit = pola != zapisane po trim+lower (dg 5586 / www editIsDirty 1443;
-- port submit normalizuje trim+lower, wiec dirty tez — R2). Odstępy
-- brzegowe same w sobie tez oznaczaja zmiane formy (norma tez je flaguje,
-- u siebie przez wrazliwosc na wielkosc liter po trim).
function M.inlineDirty()
  if inlineMode ~= "add" and inlineMode ~= "edit" then return false end
  local v = inlineValues or {}
  if inlineMode == "add" then
    return trimF6(v.name) ~= "" or trimF6(v.genitive) ~= ""
      or trimF6(v.dative) ~= ""
  end
  local c = M.activeContact
  if not c then return false end
  local g = tostring(v.genitive or "")
  local d = tostring(v.dative or "")
  local gNorm = string.lower(trimF6(g))
  local dNorm = string.lower(trimF6(d))
  local gSave = string.lower(trimF6(tostring(c.genitive or "")))
  local dSave = string.lower(trimF6(tostring(c.dative or "")))
  if gNorm ~= gSave or dNorm ~= dSave then return true end
  return g ~= trimF6(g) or d ~= trimF6(d)
end

-- Guard: pasek „Masz niezapisane zmiany." + Zapisz/Odrzuć/Wróć (E2 render
-- w paintForm). Ponowny show podmienia akcje — jeden stan naraz, jak w
-- normie (formGuardAction pojedynczy).
function M.showInlineGuard(afterAction)
  inlineGuardAction = afterAction or nil
  inlineGuardShown = true
end

function M.removeInlineGuard()
  inlineGuardAction = nil
  inlineGuardShown = false
end

function M.guardActive()
  return inlineGuardShown
end

-- Podglad akcji odlozonej (hak dla Zapisz: submit zamyka forme/czysci
-- guard, a akcja zostaje do wywolania przez warstwe hosta).
function M.guardAction()
  return inlineGuardAction
end

-- MP-08/2: deskryptor dostepnosci guarda 1:1 z norma
-- (docs/PARITY-v1.json#/layers/dirtyGuardAccessibility). Swieza tabela
-- na wywolanie — mutacja wyniku nie zatruwa zrodla prawdy. Natywnie
-- brak ARIA na labelach (UI-MUDLET.md, wyjatek MP-04/4): etykiete
-- realizuje tooltip paska guarda czytany z tego deskryptora.
function M.guardAccessibility()
  return {
    role = "alertdialog",
    -- MP-08/2: etykieta ze wspolnego zrodla kanonicznego
    -- (MP-PARITY-141) — rejestr M.canonicalStrings, nie druga kopia.
    ariaLabel = M.UI_TEXTS and M.UI_TEXTS.GUARD_ARIA or "Niezapisane zmiany",
  }
end

-- MP-08/2: rejestr stringow kanonicznych 1:1 z norma
-- (docs/PARITY-v1.json#/visualContract/canonicalStrings). Swieza tabela
-- na wywolanie — mutacja wyniku nie zatruwa zrodla prawdy. Deskryptory
-- dostepnosci (zoom/guard) i tooltipy hosta czytaja etykiety z tego
-- samego zrodla (jedno brzmienie, jedno miejsce zmiany).
function M.canonicalStrings()
  return {
    -- kanoniczne brzmienie z normy 1:1 (TTL_TOOL_RECORDING, dg 2974);
    -- SETTINGS_RECORDING ma przedrostek powierzchniowy i nie jest tym samym stringiem
    settingsUnavailableDuringRecording = M.UI_TEXTS.TTL_TOOL_RECORDING,
    telepathyOvercapTooltip = M.UI_TEXTS.TELEPATHY_OVERCAP_TIP,
    imageZoomAriaLabel = M.UI_TEXTS.IMG_OVERLAY_ARIA,
    dirtyGuardAriaLabel = M.UI_TEXTS.GUARD_ARIA,
  }
end

-- F6/E3: bramka przejsc — brudno -> guard zamiast akcji (true = guard
-- przejal); czysto -> false, wywolujacy wykonuje akcje normalnie
-- (www guardDirtyForm 1627-1633).
function M.guardDirtyForm(afterAction)
  if M.inlineDirty() then
    M.showInlineGuard(afterAction)
    return true
  end
  return false
end

-- Odrzuć: porzucenie zmian = przywrocenie wartosci zapisanych (edit) albo
-- pustych (add); forma zostaje otwarta, zamknie ja wywolujacy (norma:
-- closeAddForm/closeEditForm przed akcja).
function M.discardInlineChanges()
  local c = M.activeContact
  if inlineMode == "edit" and c then
    inlineValues = {
      name = tostring(c.name or ""),
      genitive = tostring(c.genitive or ""),
      dative = tostring(c.dative or ""),
    }
  else
    inlineValues = { name = "", genitive = "", dative = "" }
  end
end

local function buildAddInline(host)
  -- pelny widok w strefie historii (nie pasek inline nad banerem)
  return '<div class="arkszept-contact-form" data-mode="add">'
    .. '<input class="arkszept-form-name" placeholder="Imię"/></div>'
end

local function buildEditInline(host)
  return '<div class="arkszept-contact-form" data-mode="edit">'
    .. '<input class="arkszept-form-name" placeholder="Imię"/></div>'
end

-- F9: odliczanie M:SS (adaptacja rp padStart(2,"0") -> string.format)
local function formatCountdown(ms)
  local s = math.max(0, math.ceil(ms / 1000))
  return math.floor(s / 60) .. ":" .. string.format("%02d", s % 60)
end

-- F10/U7a: "Usuń u obu stron" tylko dla wpisu BIEZACEJ epoki sesji,
-- przy aktywnej sesji i wlaczonym szyfrowaniu (DELETE = ramka szyfrowana).
local function canDeleteRemote(c, e)
  if not c or not e or not c.machine then return false end
  if not e.epoch then return false end
  local lg = logic()
  if lg and lg.epochOf and e.epoch ~= lg.epochOf(c) then return false end
  if not (c.machine.session and (lg and lg.sessionActive and lg.sessionActive(c.machine.session) or c.machine.session.active == true)) then return false end
  if c.encryptOut == false then return false end
  return true
end

-- F10: wpis z otwartym inline potwierdzeniem usuwania (1 naraz)
local delConfirmEntry = nil

-- Deklaracje forward: definicje nizej (sekcje ustawien/TTL/multicast), a
-- renderHistory/renderContactList (wyzej) musza je widziec jako upvalue.
local AUTOPLAY_TIP_PREFIX -- definicja przy eksporcie W3e (nizej)
local settingsOpen
local ttlMenuOpen
local renderSettingsView
local renderTtlView
local buildMcStatus

-- U6c: picker reakcji otwarty dla jednego wpisu naraz (rp reactPickerFor)
local reactPickerFor = nil

-- Rzad istniejacych reakcji (rp renderReactionsRow, index.ts:7237):
-- C3 wpis grupowy — agregat = suma reakcji z nog ("😊 Imię · 👍 Imię2").
-- Indeks emoji po drucie 0-based; tablica Lua 1-based (+1).
local function renderReactionsRow(c, e)
  local items = e.reactions or {}
  if e.recipients then
    items = {}
    for _, l in ipairs(e.recipients) do
      for _, r in ipairs(l.reactions or {}) do
        items[#items + 1] = r
      end
    end
    if #items == 0 then return "" end
  end
  if #items == 0 then return "" end
  local em = wire.REACTION_EMOJIS or {}
  local parts = { '<div class="arkszept-reactions">' }
  for _, r in ipairs(items) do
    parts[#parts + 1] = '<span class="arkszept-reaction">'
      .. (em[r.emoji + 1] or "?") .. " " .. tostring(r.from) .. "</span>"
  end
  parts[#parts + 1] = "</div>"
  return table.concat(parts)
end

-- Rzadek wyboru emoji pod dymkiem (picker otwarty dla wpisu; rp
-- renderReactPicker, index.ts:7252). Surowy HTML — makeButton nie
-- emituje data-event/title (M6b).
local function renderReactPicker(c, e, i)
  local em = wire.REACTION_EMOJIS or {}
  local parts = { '<div class="arkszept-react-row">' }
  for j = 0, #em - 1 do
    parts[#parts + 1] = '<button class="arkszept-react-pick"'
      .. ' data-event="react-pick" data-entry="' .. i .. '"'
      .. ' data-emoji="' .. j .. '" title="Reaguj: ' .. em[j + 1] .. '">'
      .. em[j + 1] .. "</button>"
  end
  parts[#parts + 1] = "</div>"
  return table.concat(parts)
end

local function renderHistory(c)
  local parts = {}
  -- Gauntlet: empty state tylko gdy niesparowany I pusta historia.
  if c and c.machine and c.machine.state == "niesparowany" and #c.history == 0 then
    parts[#parts + 1] = M.renderEmptyOnboarding(c)
  end
  -- formularz dodaj/edytuj kontakt = pelny widok w strefie historii
  if inlineMode == "add" then
    parts[#parts + 1] = buildAddInline(parts)
  end
  if inlineMode == "edit" then
    parts[#parts + 1] = buildEditInline(parts)
  end
  -- Ustawienia = pelny widok w strefie historii (W3b), jak podwidok TTL
  if settingsOpen and c then
    parts[#parts + 1] = renderSettingsView()
  end
  -- F9: podwidok presetow czytany od gory (jak empty state)
  if ttlMenuOpen and c then
    parts[#parts + 1] = renderTtlView(c)
  end
  local lg = logic()
  local nowMs = lg and lg.nowMs and lg.nowMs() or 0
  for i = 1, #c.history do
    local h = c.history[i]
    local cls = h.dir == "out" and M.CLASS.msgOwn or M.CLASS.msgIn
    if h.image then
      -- IoS: dymek z obrazem (miniatura w labelu robi adapter)
      cls = cls .. " arkszept-msg-image"
    end
    local meta = ""
    if h.bearer == "telepatia" then
      -- ikona telepatii (wariant B): jedno miejsce uzycia — meta wpisu
      local chan = {}
      chan.title = "Nośnik: telepatia"
      meta = '<span class="' .. M.CLASS.msgChan .. '" title="' .. chan.title .. '">'
        .. useIcon("telepathy") .. " telepatia</span> "
    end
    -- F9: meta odliczania na odsłoniętym wpisie czasowym
    if h.expiresAt and not (h.ttlSec and h.dir == "in" and not h.revealed) then
      meta = meta .. '<span class="arkszept-msg-countdown">zniknie za '
        .. formatCountdown(h.expiresAt - nowMs) .. "</span> "
    end
    -- W25-F6b 1:1 (dg L3402-3408): znacznik (jawnie) przy wpisach
    -- jawnych — out i in; nigdy sam kolor. Werbatim z rp.
    if h.plain then
      meta = meta .. '<span class="arkszept-msg-plain"'
        .. ' title="Wiadomość bez szyfrowania">(jawnie)</span> '
    end
    -- F10: akcja tylko na wlasnym szyfrowanym dymku (ma licznik ramki)
    if h.dir == "out" and not h.plain and h.counter then
      meta = meta .. '<button class="arkszept-msg-del" title="Usuń wiadomość"'
        .. ' aria-label="Usuń wiadomość" data-event="msg-del" data-entry="'
        .. i .. '">×</button>'
    end
    -- U6c: przycisk reakcji przy dymkach z biezacej epoki sesji (peer
    -- musi rozumiec reakcje — caps bit4); placeholder TTL bez reakcji
    local timedHidden = h.ttlSec and h.dir == "in" and not h.revealed
    local lgR = logic()
    if lgR and lgR.canReact and lgR.canReact(c, h) and not timedHidden then
      meta = meta .. '<button class="arkszept-react-btn"'
        .. ' data-event="react-toggle" data-entry="' .. i .. '"'
        .. ' title="Dodaj reakcję" aria-label="Dodaj reakcję">☺</button>'
    end
    local body
    if delConfirmEntry == h then
      -- inline potwierdzenie w miejscu tresci dymku (F10)
      local row = { '<div class="arkszept-msg-confirm">' }
      row[#row + 1] = '<button class="arkszept-btn" data-event="del-local"'
        .. ' data-entry="' .. i .. '" title="Usuwa wiadomość tylko z Twojej historii">'
        .. "Usuń u siebie</button>"
      if h.recipients then
        -- C2 multicast: DELETE szeregowo per dostarczona noga (counter
        -- per noga z C1); wpis znika lokalnie dopiero gdy wszystkie
        -- dostarczone nogi oznaczono (mcDeleteAll — logika M6c)
        if (lg and lg.sessionActive and lg.sessionActive(c.machine.session) or c.machine.session.active == true) and c.encryptOut then
          row[#row + 1] = '<button class="arkszept-btn arkszept-btn-danger"'
            .. ' data-event="del-all" data-entry="' .. i .. '"'
            .. ' title="Usuwa wiadomość u Ciebie i u wszystkich odbiorców">'
            .. "Usuń u wszystkich odbiorców</button>"
        end
      elseif canDeleteRemote(c, h) then
        row[#row + 1] = '<button class="arkszept-btn arkszept-btn-danger"'
          .. ' data-event="del-remote" data-entry="' .. i .. '"'
          .. ' title="Usuwa wiadomość u Ciebie i u rozmówcy">'
          .. "Usuń u obu stron</button>"
      end
      row[#row + 1] = '<button class="arkszept-icon-btn" data-event="del-cancel"'
        .. ' data-entry="' .. i .. '" title="Zostaw wiadomość">Anuluj</button>'
      row[#row + 1] = "</div>"
      body = table.concat(row)
    elseif h.ttlSec and h.dir == "in" and not h.revealed then
      -- F9: placeholder przed kliknieciem (tresc ukryta; odliczanie od
      -- odczytania, placeholder sam nigdy nie wygasa — AFK-safe)
      cls = cls .. " arkszept-msg-timed"
      body = '<div class="arkszept-msg-timed-body" title="Kliknij, aby odczytać"'
        .. ' data-event="msg-reveal" data-entry="' .. i .. '">'
        .. useIcon("clock")
        .. "<span>Znikająca wiadomość — kliknij, aby odczytać</span></div>"
    else
      body = h.text or ""
    end
    parts[#parts + 1] = table.concat({
      '<div class="', cls, '">',
      meta,
      '<span class="', M.CLASS.msgChan, '">[', h.channel or "szept", ']</span> ',
      body,
      '</div>',
    })
    -- U3: status dymku multicast (zwiniety + rozwiniecie per odbiorca)
    if h.recipients then
      parts[#parts + 1] = buildMcStatus(c, h, i)
    end
    -- U6c: rzad istniejacych reakcji + picker (agregat z nog — C3)
    parts[#parts + 1] = renderReactionsRow(c, h)
    if reactPickerFor == h then
      parts[#parts + 1] = renderReactPicker(c, h, i)
    end
  end
  notify("history")
  return table.concat(parts, "\n")
end

-- --- Widok SAS (weryfikacja odcisku) ---
sasViewOpen = false
M.sasViewOpen = function() return sasViewOpen end

local SAS_CONFIRM = "Potwierdzam zgodność"

function M.renderSasView(c)
  local fp = c and c.machine and c.machine.fp8 or "........"
  if type(fp) == "table" then fp = wire.sasFromFp8(fp) end
  local caption = c and c.machine and c.machine.verified
    and "Kod bezpieczeństwa zweryfikowany."
    or "Porównaj kod z rozmówcą poza grą — zgodność potwierdza poufność połączenia."
  return table.concat({
    '<div class="', M.CLASS.sasView, '">',
    '<button class="', M.CLASS.sasBack, '" data-action="back">',
    '<img src="arrow-back"/></button>',
    '<div>', fp, '</div>',
    '<div>', caption, '</div>',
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

-- --- Sciezki czyszczenia flagi desync (3 wymagane) ---
-- 1. akceptacja oferty w logice (logic.lua doAcceptClick)
-- 2. naprawa szyfrowania (reset-notify) udana
-- 3. odbior akceptacji od rozmowcy zgodnej z naszym fp
-- dg doVerifyClick (index.ts:4612-4618): weryfikacja = flaga MASZYNY
-- (persist), status success; NIE kasuje desync (desync naprawia tylko
-- reset-notify / re-pair).
function M.confirmSas(c)
  if not c or not c.machine then return end
  if c.machine.markVerified then c.machine:markVerified() end
  M.setStatus("Kontakt oznaczony jako zweryfikowany")
end
-- 2. naprawa szyfrowania (reset-notify) udana
function M.markRepairOk(c)
  if c then c.desync = false end
end
-- 3. odbior akceptacji od rozmowcy zgodnej z naszym fp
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
  elseif action == "reject" then
    return logic() and logic().doRejectClick(c)
  elseif action == "cancel-offer" then
    return logic() and logic().doCancelPairOfferClick(c)
  elseif action == "unpair" then
    -- dg 4575: po sukcesie widok SAS znika (parowanie skasowane)
    local r = logic() and logic().doUnpairClick(c)
    if r then M.closeSasView() end
    return r
  elseif action == "reset-notify" then
    -- dg 4606: po sukcesie widok SAS znika (klucze skasowane)
    local r = logic() and logic().doResetNotifyClick(c)
    if r then M.closeSasView() end
    return r
  elseif action == "confirm-sas" then
    M.confirmSas(c)
    return nil
  end
  return nil
end

M.renderBanner = renderBanner
M.renderEmptyOnboarding = renderEmptyOnboarding
M.renderHistory = renderHistory

-- =================== Panel: scroll, layout, kompozer ===================

-- Reguly wygladu 1:1 z rp (UI-v2/v3; stringi literalne pinuja budzet).
-- Kolejnosc istotna: override .arkszept-conv-pane>.arkszept-history
-- MUSI isc po regule gwiazdkowej .arkszept-conv-pane>* (specyficznosc).
local RULES = {
  ".arkszept-root{position:relative;gap:0.25rem;padding:0.45rem;overflow-y:auto;}",
  ".arkszept-conv-pane>*{flex:0 0 auto;}",
  ".arkszept-conv-pane>.arkszept-history{flex:1 1 auto;min-height:1.5rem;}",
  ".arkszept-history{position:relative;flex:1 1 auto;min-height:1.5rem;overflow-y:auto;}",
  ".arkszept-textarea{resize:vertical;min-height:1.6rem;max-height:5rem;overflow-y:auto;box-sizing:border-box;}",
  ".arkszept-status{font-size:12px;text-align:right;overflow:hidden;white-space:nowrap;text-overflow:ellipsis;}",
  ".arkszept-status-row{position:sticky;bottom:0;}",
  ".arkszept-banner{display:flex;align-items:center;gap:0.5rem;flex-wrap:nowrap;padding:0.25rem 0.5rem;font-size:12px;}",
  ".arkszept-banner-text{flex:1 1 auto;min-width:0;white-space:nowrap;overflow:hidden;text-overflow:ellipsis;}",
  ".arkszept-banner .arkszept-btn{min-height:24px;padding:0.15rem 0.5rem;font-size:12px;flex:0 0 auto;}",
  ".arkszept-btn{padding:0.3rem 0.75rem;border:none;border-radius:0.25rem;min-height:28px;}",
  ".arkszept-shield{display:inline-flex;align-items:center;justify-content:center;width:28px;height:28px;}",
  ".arkszept-menu-btn{display:inline-flex;align-items:center;justify-content:center;width:28px;height:28px;}",
  ".arkszept-menu-host{position:absolute;top:2.45rem;left:0.45rem;right:0.45rem;bottom:0.3rem;}",
  -- F-1b: menu jako overlay — scroll wewnetrzny, cele >= 32px (cel dotyku)
  ".arkszept-menu{display:flex;flex-direction:column;gap:0.15rem;border:1px solid var(--arkszept-border);border-radius:0.25rem;background-color:var(--arkszept-bg);padding:0.3rem;pointer-events:auto;max-height:100%;overflow-y:auto;box-shadow:0 0.5rem 1.2rem rgba(0,0,0,0.45);}",
  ".arkszept-menu-item{display:flex;align-items:center;gap:0.4rem;width:100%;min-height:32px;padding:0.4rem 0.6rem;border:none;border-radius:0.25rem;background:none;color:var(--arkszept-text);font-size:13px;text-align:left;cursor:pointer;box-sizing:border-box;}",
  ".arkszept-contact-list{display:flex;flex-direction:column;gap:0.15rem;flex:1 1 auto;min-height:0;overflow-y:auto;}",
  ".arkszept-empty{display:flex;flex-direction:column;align-items:center;justify-content:center;gap:0.35rem;min-height:100%;padding:0.4rem 1rem;text-align:center;box-sizing:border-box;}",
  ".arkszept-empty-icon{order:5;}",
  ".arkszept-empty-icon .arkszept-ic{width:28px;height:28px;}",
  ".arkszept-empty-cta{min-width:7.5rem;}",
  ".arkszept-sasview .arkszept-btn{position:sticky;bottom:0.4rem;}",
  ".arkszept-mini .arkszept-ic{width:14px;height:14px;}",
  ".arkszept-compact{gap:0.2rem;padding:0.35rem;}",
  -- F9: placeholder znikajacej wiadomosci (przerywana ramka, klikalny)
  ".arkszept-msg-timed{cursor:pointer;border:1px dashed var(--arkszept-border);border-radius:0.4rem;}",
  ".arkszept-msg-countdown{color:var(--arkszept-accent);}",
  ".arkszept-ttl{display:flex;flex-direction:column;align-items:stretch;gap:0.3rem;padding:0.4rem;}",
  ".arkszept-ttl-head{display:flex;align-items:center;gap:0.4rem;}",
  ".arkszept-ttl h3{margin:0;font-size:13px;color:var(--arkszept-text);}",
  ".arkszept-ttl p{margin:0 0 0.1rem;color:var(--arkszept-text-dim);font-size:12px;line-height:1.4;}",
  ".arkszept-ttl-item{display:flex;align-items:center;width:100%;min-height:28px;padding:0.3rem 0.6rem;border:1px solid var(--arkszept-border);border-radius:0.25rem;background:none;color:var(--arkszept-text);font-size:13px;text-align:left;cursor:pointer;box-sizing:border-box;}",
  -- F10: przycisk usuwania na wlasnym dymku + inline potwierdzenie
  ".arkszept-msg-del{margin-left:auto;align-self:center;min-height:0;padding:0.1rem 0.3rem;border:none;border-radius:0.2rem;background:none;color:var(--arkszept-text-dim);font-size:13px;line-height:1;cursor:pointer;}",
  ".arkszept-msg-del:hover{color:var(--arkszept-danger);background-color:var(--arkszept-surface-2);}",
  ".arkszept-msg-confirm{display:flex;align-items:center;gap:0.35rem;flex-wrap:wrap;padding:0.2rem 0;}",
  -- U2/W3a: chip nośnika + ustawienia
  ".arkszept-hidden{display:none!important;}",
  ".arkszept-settings{display:flex;flex-direction:column;gap:0.5rem;}",
  -- U3 (UI-v3 pkt 7.2): wiersz Do: + picker odbiorcow + status multicast
  ".arkszept-composer-meta{display:flex;align-items:center;gap:0.5rem;flex-wrap:wrap;font-size:11px;}",
  ".arkszept-picker-host:empty{display:none;}",
  ".arkszept-do-btn{background:none;border:none;color:var(--arkszept-dim);cursor:pointer;font-size:11px;padding:0.15rem 0.25rem;min-height:1.5rem;}",
  ".arkszept-picker{display:flex;flex-direction:column;gap:0.3rem;border:1px solid var(--arkszept-surface-2);border-radius:0.4rem;background:var(--arkszept-bg);padding:0.4rem 0.5rem;margin-bottom:0.25rem;font-size:12px;}",
  ".arkszept-picker-head{font-weight:600;color:var(--arkszept-text);}",
  ".arkszept-picker-radio{display:flex;align-items:center;gap:0.3rem;background:none;border:none;color:var(--arkszept-text);cursor:pointer;text-align:left;padding:0.15rem 0.2rem;font-size:12px;}",
  ".arkszept-picker-radio[aria-checked='true']{color:var(--arkszept-accent);}",
  ".arkszept-pick-list{display:flex;flex-direction:column;gap:0.1rem;max-height:9rem;overflow-y:auto;}",
  ".arkszept-pick-item{display:flex;align-items:center;gap:0.35rem;font-size:12px;color:var(--arkszept-text);}",
  ".arkszept-pick-auto{display:flex;gap:0.3rem;flex-wrap:wrap;}",
  ".arkszept-pick-count{font-size:11px;color:var(--arkszept-dim);}",
  ".arkszept-picker-note{color:var(--arkszept-dim);}",
  -- U3 (UI-v3 pkt 6): status dymku multicast — zwiniety + rozwiniecie
  ".arkszept-mc-status{display:flex;align-items:baseline;gap:0.4rem;flex-wrap:wrap;font-size:11px;color:var(--arkszept-dim);margin-top:0.15rem;}",
  ".arkszept-mc-toggle{background:none;border:none;color:var(--arkszept-accent);cursor:pointer;font-size:11px;padding:0 0.2rem;min-height:1.25rem;}",
  ".arkszept-mc-row{font-size:11px;color:var(--arkszept-dim);padding-left:0.5rem;}",
}
M.RULES = RULES

-- Adapter panelu (mudlet-web): podmieniany w desktopie na host.lua
-- (natywne okno; M10b). Kontrakt: { open(), close(), isOpen() }.
local panel = {}
panel.open = function() panel._open = true end
panel.close = function() panel._open = false end
panel.isOpen = function() return panel._open == true end

-- M10b: host desktopowy podpina wlasny adapter przez setter (dotychczas
-- podmiana byla tylko zapowiedziana w komentarzu — nigdy nie powstala).
function M.setPanelAdapter(adapter)
  if type(adapter) == "table" and type(adapter.open) == "function"
      and type(adapter.close) == "function"
      and type(adapter.isOpen) == "function" then
    panel = adapter
  end
end

-- Natywny host dostarcza rzeczywista pozycje minikonsoli. Bez adaptera
-- zachowujemy poprzedni model dla srodowisk nietekstowych i testow jednostkowych.
local historyAdapter = nil
function M.setHistoryAdapter(adapter)
  if type(adapter) == "table" then historyAdapter = adapter end
end

-- M10b: hook przerysowania — host natywny przemalowuje widgety po
-- kazdej zmianie modelu. Zgloszenia: "history" / "contacts".
-- (przypisanie do forwarda z poczatku pliku — renderHistory jest wyzej)
notify = function(what)
  local cb = M.onRepaint
  if type(cb) == "function" then pcall(cb, what) end
end

local historyPane = { scrollHeight = 0, scrollTop = 0, html = "" }
local root = { height = 0, width = 0 }

local function scrollHeight() return historyPane.scrollHeight or 0 end
local function maxScrollTop() return math.max(0, scrollHeight()) end
local function applyScrollTop(v) historyPane.scrollTop = v end
local function activeRootHtml() return historyPane.html or "" end

-- Budzet prob scrolla przy otwarciu (defekt D9-1: wolny attach na CI).
local OPEN_SCROLL_RETRIES = 30
local OPEN_SCROLL_RETRY_DELAY_MS = 50

local applyScrollForActive -- forward: przypisanie w bloku scrolla
-- (lokal zamiast globalu: reload chunka nie moze podmieniac funkcji
-- widzianych przez inne instancje modulu).

do
-- Cel scrolla zalezny od tresci (F-5b): wiadomosci = dol, empty = gora.
local function scrollHistoryToTarget()
  local empty = string.find(activeRootHtml(), "arkszept-empty", 1, true)
  local scrollTop
  if empty then
    scrollTop = 0 -- empty state = onboarding czytany od gory
  else
    scrollTop = maxScrollTop() -- najnowsze wiadomosci na dole
  end
  applyScrollTop(scrollTop)
end

function applyScrollForActive()
  scrollHistoryToTarget()
end

-- Scheduler scrolla: dopoki scrollHeight == 0 (element poza DOM) czeka
-- realnym czasem (nie wypala budzetu prob w jednym rAF — D9-1).
local function scheduleInitialScroll()
  local attempts = 0
  local function run()
    attempts = attempts + 1
    if attempts > OPEN_SCROLL_RETRIES then return end
    if scrollHeight() == 0 then
      tempTimer(OPEN_SCROLL_RETRY_DELAY_MS / 1000, run)
      return
    end
    scrollHistoryToTarget()
  end
  run()
end

-- Ponowne otwarcie okna tez scrolluje (defekt D8-1: createContent
-- odpala sie tylko przy pierwszym otwarciu; re-open idzie z togglePopup).
local function togglePopup()
  if panel.isOpen() then
    panel.close()
  else
    panel.open()
    scheduleInitialScroll()
  end
end
M.togglePopup = togglePopup
end -- do (pomocnicy scrolla)

-- Puste hosty nie zostawiaja szczelin po gap/padding (F12; adaptacja
-- :empty — QSS nie zna selektora, chowa kod).
local function hideIfEmpty(host)
  if host and host.empty then host.visible = false end
end

do
  -- przykłady QSS :empty dla komponentów bez treści; do-scoping zwalnia
  -- sloty lokalnych main chunka (limit 200 w Lua 5.1)
  local bannerHost = { empty = true }
  local emptyHost = { empty = false }
  local menuHost = { empty = true }
  hideIfEmpty(bannerHost)
  hideIfEmpty(emptyHost)
  hideIfEmpty(menuHost)
end

-- Kompozer: puste pole = 1 linia, autoGrow do 5 rem (F12).
local ONE_REM = 16
local textarea = { rows = 1, scrollHeight = 0, height = 0, text = "" }
textarea.rows = 1 -- domyslne rows=2 trzymaloby puste pole na 2 linie

local function autoGrowTextarea()
  local h = textarea.scrollHeight
  textarea.height = math.min(math.max(h, ONE_REM * 1.6), ONE_REM * 5)
end

-- Budzet layoutu: prog dwoch paneli + tryb compact ponizej 240 px.
local TWO_PANE_MIN_PX = 640
local dataset = { layout = "single", compact = false }
M.dataset = dataset

local AVATAR_COLORS = { "#d99a4e", "#6fbf73", "#9aa0ab", "#e6e8ec" }
M.AVATAR_COLORS = AVATAR_COLORS

-- MP-08/2: kontrakt wizualny 1:1 z norma
-- (docs/PARITY-v1.json#/visualContract) — jedyne zrodlo prawdy palety
-- awatarow i tokenu hoveru listy kontaktow. Swieza tabela (w tym
-- kopia palety) na wywolanie — mutacja wyniku nie zatruwa normy.
-- host.lua czyta barwe awatara i hover z tego deskryptora.
function M.visualContract()
  return {
    avatarColors = { "#d99a4e", "#6fbf73", "#9aa0ab", "#e6e8ec" },
    avatarColorTarget = "letter",
    contactHoverToken = "surface-2",
    -- MP-08/2: token wygladu emoji 1:1 z norma (MP-PARITY-142).
    emojiAppearance = "match-dargoth-size-layout-and-typography",
  }
end

local function measureRootBorderBox()
  -- pomiar border-box (F12): NIE wymiary content-box — compact zmienia
  -- padding i pomiar bez niego dawalby petle sprzezenia
  return { height = root.height or 0, width = root.width or 0 }
end

local function applyCompactMode()
  local rect = measureRootBorderBox()
  dataset.compact = rect.height < 240
end

local function applyLayout()
  local w = root.width or 0
  dataset.layout = w >= TWO_PANE_MIN_PX and "two" or "single"
  applyCompactMode()
end
M.applyLayout = applyLayout

-- Status: jedna linia z ellipsis + title z pelna trescia (W2).
local status = { text = "", title = "" }
M.status = status

local bottomRow = {}
local footer = {}

function M.setStatus(text)
  status.text = text
  status.title = text -- ellipsis bez title = uciety tekst bez tooltipu
end

-- M5a: logika echa (A1/A2) i timeouty pending wyswietlaja status
-- w wierszu stopki — hooki podpinane leniwie (logic laduje sie przed
-- ui, ale bezpieczniej przez globalny dostep jak przy onAction).
local function hookLogicStatus()
  local lg = logic()
  if not lg or lg._statusHooked then return end
  lg._statusHooked = true
  lg.setStatus = function(text, kind) M.setStatus(text) end
  -- B2: leniwie (M.isConversationVisible zdefiniowane nizej w module)
  lg.isConversationVisible = function(c) return M.isConversationVisible(c) end
  -- dg isActiveContact (index.ts:1376): zgodnosc NAZWY z aktywna rozmowa
  lg.isActiveContact = function(c)
    return M.activeContact ~= nil and c ~= nil
      and M.activeContact.name == c.name
  end
  lg.onHistoryChanged = function(c)
    if M.activeContact == c then renderHistory(c) end
    M.renderContactList()
  end
  lg.onPendingTimeout = function(p)
    -- widoczny kontakt odswieza historie; inny liczy niewidziane
    if M.activeContact and p.contactName == M.activeContact.name then
      renderHistory(M.activeContact)
    else
      local c = lg.findContactByName and lg.findContactByName(p.contactName)
      if c then c.unseenCount = (c.unseenCount or 0) + 1 end
    end
    -- lookup przez M: closure powstaje PRZED definicja local
    -- renderContactList nizej — bezposrednie wywolanie szlo w globala
    -- i crashowalo nil-em (latentny blad, wykryty w M12c-1)
    M.renderContactList()
  end
end
hookLogicStatus()

local function attachFooter()
  -- stopka mieszka w wierszu statusu (F-7), nie jako wiersz roota
  bottomRow[#bottomRow + 1] = footer
end

-- =================== Lista kontaktow (U1/W3e) ===================

M.contacts = {}
M.activeContact = nil
local vosReceiver = nil

function M.switchTo(name, startPair)
  -- F6/E3 (dg 4689): brudna forma blokuje przełaczenie rozmowy — guard z
  -- odlozonym przełaczeniem, jak w normie.
  if M.guardDirtyForm(function() M.switchTo(name, startPair) end) then
    return nil
  end
  local previous = M.activeContact
  for i = 1, #M.contacts do
    if M.contacts[i].name == name then
      M.activeContact = M.contacts[i]
      break
    end
  end
  if previous and M.activeContact ~= previous and vosReceiver
      and vosReceiver.deactivateContact then
    vosReceiver:deactivateContact(previous.name)
  end
  if previous and M.activeContact ~= previous and iosController
      and iosController.work and M.activeContact then
    iosController:setRecipient(M.activeContact, function() notify("ios") end)
  end
  -- B2 (rp applyScrollForActive, index.ts:3790): rozmowa otwarta na dole
  -- jest przeczytana. Przywracana pozycja starszej historii zachowuje badge
  -- do chwili jawnego powrotu na dol.
  if M.activeContact and panel and panel.isOpen and panel.isOpen()
      and (tonumber(M.activeContact.scrollTop) or -1) < 0 then
    M.activeContact.unseenCount = 0
  end
  if startPair and M.activeContact then
    M.onAction(M.activeContact, "pair")
  end
  return M.activeContact
end

local function renderContactList()
  local parts = {
    '<input class="arkszept-search" aria-label="Szukaj kontaktu"/>',
    -- 1:1 dg index.ts:8125 / www panel.js:769 — brzmienie katalogowe F1.
    '<div class="arkszept-contact-list" role="listbox" aria-label="Lista kontaktów">',
  }
  for i = 1, #M.contacts do
    local c = M.contacts[i]
    local paired = c.machine and c.machine.state == "sparowany"
    local row = { '<div class="arkszept-row" role="option">' }
    row[#row + 1] = '<span class="arkszept-row-name">' .. c.name .. "</span>"
    if paired then
      -- pigulki statusowe tylko dla sparowanych (W3e)
      if c.bearer == "telepatia" then
        row[#row + 1] = '<span class="arkszept-pill arkszept-pill-tele">telepatia</span>'
      end
      if not c.encryptOut then
        -- jawne wiadomosci: pigulka wlacza szyfrowanie z powrotem
        local pillPlain = "bez szyfr."
        row[#row + 1] = '<button class="arkszept-pill arkszept-pill-plain">'
          .. pillPlain .. "</button>"
      end
      -- zegarek TTL na liscie: bramka szyfrowania (G1) — pozycja po bramce
      local lg0 = logic()
      local ttl0 = lg0 and lg0.loadTtlSec and lg0.loadTtlSec(c.name) or nil
      if c.encryptOut and ttl0 then
        row[#row + 1] = '<img class="arkszept-ico-ttl" src="clock"/>'
      end
      -- U6a/U7b: wyciszenie autoplay glosowek per kontakt — ikona w
      -- wierszu (decyzja ownera: zadnej sekcji "wyciszeni" w Ustawieniach).
      -- W3c: tooltip = nazwa funkcji + stan + akcja; aria-pressed jak rp.
      row[#row + 1] = '<button class="arkszept-mute-toggle"'
        .. ' data-event="mute-toggle" data-name="' .. c.name .. '"'
        .. ' aria-pressed="' .. tostring(not c.voiceMuted) .. '"'
        .. ' title="' .. AUTOPLAY_TIP_PREFIX .. c.name
        .. (c.voiceMuted and " wyciszone — kliknij, aby włączyć"
            or " — kliknij, aby wyciszyć") .. '">'
        .. useIcon(c.voiceMuted and "speaker-off" or "speaker") .. "</button>"
    else
      -- niesparowany = wylacznie pigulka "sparuj" (W3e)
      row[#row + 1] = '<button class="arkszept-pill arkszept-pill-sparuj"'
        .. ' data-event="click">sparuj</button>'
      -- klik: switchTo(c.name, true) — przejscie do rozmowy + start parowania
    end
    row[#row + 1] = "</div>"
    parts[#parts + 1] = table.concat(row)
  end
  parts[#parts + 1] = "</div>"
  notify("contacts")
  return table.concat(parts)
end
M.renderContactList = renderContactList

-- U6a: klik w glosnik w wierszu kontaktu. Klik nie przelacza rozmowy;
-- flaga persistuje przez hook onContactsPersist (wiring: saveContacts).
function M.onMuteToggle(name)
  local c = nil
  for _, k in ipairs(M.contacts) do
    if k.name == name then c = k break end
  end
  if not c then return end
  c.voiceMuted = not c.voiceMuted
  if M.onContactsPersist then M.onContactsPersist() end
  renderContactList()
end

-- =================== IoS: podglad odebranego obrazu w labelu (M7a/M8d) ===================
-- TLabel laduje QPixmap(path) — wbudowane PNG/JPEG dzialaja wszedzie;
-- WebP/AVIF wymagaja qtimageformats (Windows MSYS2 je pakuje, dmg/
-- AppImage/deb/rpm nie — PORT.md V3.1). M8d (E2E AppImage 5.0.1):
-- setBackgroundImage NIE zwraca false przy niewczytanym pliku (res
-- zawsze nil) — detekcja przez getLabelSizeHint (4.15+): po zaladowaniu
-- zwraca wymiary obrazka; po porazce dekodera rozmiar domyslny.
-- Porownujemy z wymiarami z ramki IoS: wykrywalny fallback, zero
-- zgadywania.

function M.showImageEntry(entry, path)
  if not _G.Geyser then
    -- brak powierzchni labeli (tryb konsolowy/testy): wpis zachowany,
    -- podglad niedostepny — NIE blad dekodowania, bez fallbacku
    return true
  end
  local lbl = M.imageLabel
  if not lbl then
    local okL, made = pcall(_G.Geyser.Label.new, _G.Geyser.Label, {
      name = "arkszeptImage", x = 0, y = 0, width = 160, height = 120,
    })
    if not okL or not made then return true end
    lbl = made
    M.imageLabel = lbl
  end
  local okS, res = pcall(lbl.setBackgroundImage, lbl, path)
  if not okS or res == false then return false end
  if _G.getLabelSizeHint and entry.image and entry.image.width
      and entry.image.height then
    local w, h = _G.getLabelSizeHint(lbl.name)
    if w ~= entry.image.width or h ~= entry.image.height then
      -- Qt nie dekoduje formatu (WebP/AVIF bez qtimageformats):
      -- podglad niedostepny, wpis zachowany — fallback w logice
      return false
    end
  end
  if lbl.show then pcall(lbl.show, lbl) end
  M.currentImagePath = path
  return true
end

-- A5 (rp destroy/uninstall): teardown rewinding — zwolnij label ze
-- zdjeciem; wiring wywoluje przy sysUninstallPackage.
function M.rewindImageLabels()
  local lbl = M.imageLabel
  if lbl and lbl.hide then pcall(lbl.hide, lbl) end
  M.currentImagePath = nil
end

-- =================== Menu / Pomoc / Ustawienia (W3b) ===================

local menuOpen = false
settingsOpen = false -- forward z renderHistory (deklaracja wyzej)

local function makeButton(cls, label, icon)
  return '<button class="' .. cls .. '">' .. (icon or "") .. (label or "") .. "</button>"
end

local function onMenuBtn()
  if not M.activeContact then
    helpOpen = true
    return
  end
  -- F6/E3 (dg 4056/4105, www 1959): otwarcie menu nad brudna forma =
  -- guard z odlozonym otwarciem; zamykanie otwartego menu przechodzi.
  if not menuOpen then
    if M.guardDirtyForm(function() onMenuBtn() end) then return end
  end
  menuOpen = not menuOpen
end

local function openSettingsView()
  -- F6/E3 (dg 5246): ustawienia nad brudna forma = guard.
  if M.guardDirtyForm(function() openSettingsView() end) then return end
  -- W3e/W22 (dg 1449-1457, www updateControls): gearBtn.disabled podczas
  -- nagrywania — otwarcie odmowione, nagrywanie nietknięte (norma
  -- zabrania przerywania przez otwarcie; komentarz blokady w
  -- SETTINGS_RECORDING_TEXT). Zwraca false przy odmowie (mierzalny
  -- kontrakt testowy), true po otwarciu.
  if M.isVosRecording() then return false end
  settingsOpen = true
  return true
end

local function closeSettingsView()
  settingsOpen = false
end

-- arkszept-settings-btn: toggle (W3b) — przycisk zamyka otwarte ustawienia
local settingsBtn = makeButton("arkszept-settings-btn", "", useIcon("gear"))
local function onSettingsBtn()
  if settingsOpen then closeSettingsView() else openSettingsView() end
end
M._settingsBtnHandler = onSettingsBtn

-- --- Widok ustawien (W3b/U2): autoplay glosowek + bind nagrywania ---
-- W3d: notka o komponentach 3. stron celowo poza kodem — wystarczy plik
-- notek w repo (nie ma jej w UI).
local VOICE_BIND_HELP -- forward: definicja w sekcji glosowej nizej
local VOICE_AUTOPLAY_KEY = "arkszept.voice_autoplay"
local function loadVoiceAutoplay()
  local value = loadPrefs and loadPrefs(VOICE_AUTOPLAY_KEY)
  if value == nil then return true end
  return value == true
end
local function saveVoiceAutoplay(v)
  if savePrefs then savePrefs(VOICE_AUTOPLAY_KEY, v == true) end
end
M.loadVoiceAutoplay = loadVoiceAutoplay
M.saveVoiceAutoplay = saveVoiceAutoplay

renderSettingsView = function()
  local parts = { '<div class="arkszept-settings">' }
  parts[#parts + 1] = '<div class="arkszept-settings-head">'
    .. '<button class="arkszept-icon-btn arkszept-settings-back" data-event="settings-back"'
    .. ' aria-label="Wróć" title="Wróć">' .. useIcon("arrow-back") .. "</button>"
    .. "<h3>Ustawienia</h3></div>"
  parts[#parts + 1] = '<label title="Automatyczne odtwarzanie przychodzących wiadomości głosowych">'
    .. '<input type="checkbox" data-event="voice-autoplay"'
    .. (loadVoiceAutoplay() and " checked" or "") .. "/>"
    .. "<span>Automatyczne odtwarzanie</span></label>"
  parts[#parts + 1] = '<div class="arkszept-bind-section"><h4>Bind nagrywania</h4>'
    .. "<p>“" .. VOICE_BIND_HELP .. "”</p></div>"
  parts[#parts + 1] = "</div>"
  return table.concat(parts)
end
M.renderSettingsView = renderSettingsView

local function onVoiceAutoplayChange(state)
  saveVoiceAutoplay(state == true)
  M.setStatus(state == true and "Automatyczne odtwarzanie włączone"
    or "Automatyczne odtwarzanie wyłączone")
end
M.onVoiceAutoplayChange = onVoiceAutoplayChange

-- =================== Checkbox "Szyfruj szepty" (fala 5) ===================
-- Per kontakt, RAM-only (storage nie nosi flagi — restart = z powrotem
-- ON). Wylacza TYLKO wychodzace szyfrowanie (WIPE zawsze szyfrowany,
-- rp runWipe bez bramki encryptOut).

local function renderEncryptCheck(c)
  local on = not c or c.encryptOut ~= false
  return '<label class="arkszept-encrypt-check" data-event="encrypt-check">'
    .. '<input type="checkbox" name="encryptCheck"'
    .. (on and " checked" or "") .. ">Szyfruj szepty</label>"
end
M.renderEncryptCheck = renderEncryptCheck

-- WIRE-v2 L10: zmiana checkboxa MUSI przerysowac tarcze w naglowku
-- (renderShield wywolywany tu i w renderowaniu paska parowania).
-- F7 f2: razem ze tarcza przerysowujemy baner i historie (rp
-- renderPairZone = shield + banner + menu + renderHistory w listenerze).
-- dg (index.ts:8156-8165): status ON/OFF werbatim (MSG_CRYPTO_ON 2957).
local MSG_CRYPTO_ON = "Szyfrowanie szeptów włączone"
local function onEncryptCheckChange(c, state)
  if not c then return end
  c.encryptOut = state == true
  M.setStatus(c.encryptOut and MSG_CRYPTO_ON
    or "Szyfrowanie wyłączone — szepty wychodzą jawnie")
  local active = M.activeContact or c
  M.renderShield(active)
  renderBanner(active)
  renderHistory(active)
end
M.onEncryptCheckChange = onEncryptCheckChange

-- =================== Menu kontaktu (UI-v2 par. 2) ===================
-- Akcje kontrolne z atrybucja bledow (A1/fala D w logic.lua); pozycje
-- niebezpieczne z potwierdzeniem "Na pewno?" + Tak/Nie.
local MENU_CONFIRM_TEXT = "Na pewno?"
local CONFIRM_YES = '"Tak"'
local CONFIRM_NO = '"Nie"'

-- MP-04/5 (dg 2974/4208, www 3317/1371): kanoniczne komentarze blokady
-- kontrolek ustawien podczas nagrywania siedza w UI_TEXTS (sekcja
-- nizej) — forward deklaracji ponizej, bo renderContactMenu (nizej)
-- cytuje UI_TEXTS przed definicja tabeli; host.paintMenu/paintTopbar
-- biora eksporty M.* (jedno zrodlo lancucha dla MP-PARITY-138).
-- Uwaga: limit 200 lokalnych chunku glownego Lua 5.1 — bez forward
-- dodatkowe lokale tekstowe przekraczaja limit po instrumentacji.
local UI_TEXTS -- forward: definicja tabeli w sekcji komunikatow nizej

-- MP-09 F4 (#10): menu ROZMOWY 1:1 z dg U2/UI-v3 (index.ts renderMenu
-- L4829-4833): wylacznie akcje rozmowy. Przeniesione poza menu 1:1 z
-- norma: Dodaj kontakt -> stopka listy (U1/U2), Sparuj -> baner amber
-- (empty state i oferta), Nosnik -> chip w naglowku, Znikajace wiadomosci
-- -> ikona TTL w kompozerze (F4 #8/#9), Napraw szyfrowanie -> baner
-- desync. Sekcja sparowana (sas/wipe) jak unpair: paired || desync
-- (www renderMenu 1456-1470, W26-5).
local MENU_ITEMS = {
  -- 4.0.12 (rp index.ts:4217-4233): "Ustawienia" na pierwszej pozycji
  -- menu rozmowy — w trybie 1-panel stopka listy z gearem znika i z
  -- rozmowy nie bylo jak wejsc w ustawienia (1:1 z www W22)
  { action = "settings", label = "Ustawienia" },
  { action = "sas", label = "Zweryfikuj", pairedOnly = true },
  { action = "wipe", label = "Wyczyść rozmowę", confirm = true,
    pairedOnly = true },
  { action = "edit", label = "Edytuj kontakt" },
  { action = "delete-contact", label = "Usuń kontakt", confirm = true },
  { action = "unpair", label = "Usuń parowanie", confirm = true,
    pairedOnly = true },
  { action = "help", label = "Pomoc" },
}

-- Tooltipy pozycji menu 1:1 z dg (index.ts:4217-4289). MP-09 F4 (#10):
-- zbiorczy zestaw pozycji czysto rozmowych (U2/UI-v3) — TTL przeniesione
-- do ikony w kompozerze ma tooltip wlasny w hoscie.
local MENU_TOOLTIPS = {
  settings = "Ustawienia",
  sas = "Otwiera widok kodu bezpieczeństwa",
  wipe = "Czyści historię rozmowy u Ciebie i u rozmówcy",
  unpair = "Kasuje klucze szyfrowania po obu stronach",
  edit = "Zmień dopełniacz lub celownik (np. po zmianie odmiany imienia przez MG)",
  ["delete-contact"] = "Usuń kontakt z listy",
  help = "Co daje parowanie, po co kod bezpieczeństwa, jak działają akcje kasujące",
}
M.MENU_TOOLTIPS = MENU_TOOLTIPS

-- F-1b: menu renderowane do hosta bedacego overlayem wewnatrz roota
-- (position:absolute w RULES; scroll wewnetrzny, cele >= 32px).
-- Widoczność pozycji "tylko sparowane" (norma arkszept_panel.js renderMenu):
-- obie pozycje UNPAIR widoczne wyłącznie gdy paired (aktywna sesja) albo
-- c.desync (klucze rozjechane — naprawa może wymagać kasacji).
local function menuItemVisible(item, c)
  if not item.pairedOnly then return true end
  local lg = logic()
  local paired = c ~= nil and c.machine ~= nil and c.machine.session ~= nil
    and ((lg ~= nil and lg.sessionActive ~= nil
      and lg.sessionActive(c.machine.session))
      or c.machine.session.active == true)
  return paired or (c ~= nil and c.desync == true)
end
M.menuItemVisible = menuItemVisible

-- MP-04/5 (www renderMenu 1449-1457, W3e/W22): dostepnosc pozycji menu
-- obok widocznosci. "Ustawienia" jest NIEPODLOGOWA podczas nagrywania —
-- jedyna druga droga do openSettings obok gearBtn; bez tej blokady gate
-- otwarcia bylby dziurawy (klik pozycji omijalby gearBtn). Pozostale
-- pozycje: dostepnosc bezwarunkowa (blokady TTL siedza w gate otwarcia,
-- wipe w tooltipie G1 jak dotychczas).
local function menuItemEnabled(item, c)
  if item.action == "settings" and M.isVosRecording() then return false end
  return true
end
M.menuItemEnabled = menuItemEnabled

local function renderContactMenu(c)
  local parts = { '<div class="arkszept-menu-host"><div class="arkszept-menu" role="menu">' }
  for _, item in ipairs(MENU_ITEMS) do
    if menuItemVisible(item, c) then
    local cls = "arkszept-menu-item"
    if item.confirm then cls = cls .. " arkszept-menu-danger" end
    -- MP-04/5: pozycja wylaczona = klasa + kanoniczny komentarz blokady
    -- (SETTINGS_RECORDING_TEXT) zamiast tooltipu roboczego.
    local enabled = menuItemEnabled(item, c)
    if not enabled then cls = cls .. " arkszept-menu-disabled" end
    local title = ""
    if not enabled then
      title = ' title="' .. UI_TEXTS.SETTINGS_RECORDING .. '"'
    elseif item.action == "wipe" and c and c.encryptOut == false then
      -- U7a: WIPE = szyfrowana ramka — pozycja bramkowana z powodem
      title = ' title="Wymaga włączonego szyfrowania — włącz „Szyfruj szepty”"'
    elseif MENU_TOOLTIPS[item.action] then
      title = ' title="' .. MENU_TOOLTIPS[item.action] .. '"'
    end
    parts[#parts + 1] = '<button class="' .. cls .. '"' .. title
      .. ' data-menu-action="' .. item.action .. '">' .. item.label .. "</button>"
    end
  end
  parts[#parts + 1] = "</div></div>"
  return table.concat(parts)
end
M.renderContactMenu = renderContactMenu

local function closeMenu()
  menuOpen = false
end
M.closeMenu = closeMenu

-- Dialog potwierdzenia pozycji niebezpiecznych: Na pewno? + Tak/Nie.
-- Tooltipy 1:1 z dg (index.ts:4188-4189).
local function renderConfirm(text)
  return '<div class="arkszept-confirm" data-confirm="1"><span>'
    .. tostring(text or MENU_CONFIRM_TEXT) .. "</span>"
    .. '<button class="arkszept-confirm-yes" data-confirm="yes"'
    .. ' title="Potwierdź akcję">'
    .. CONFIRM_YES .. "</button>"
    .. '<button class="arkszept-confirm-no" data-confirm="no"'
    .. ' title="Anuluj">'
    .. CONFIRM_NO .. "</button></div>"
end
M.renderConfirm = renderConfirm

-- =================== Znikajace wiadomosci (F9) ===================
-- Piec sztywnych presetow; 0 = wylaczone; brak pola dowolnego czasu
-- (precedens WhatsApp: maly popup, zero walidacji). Stan persystowany
-- per kontakt w storage (".disappearing"), brak wpisu = wylaczone
-- (swiadomy opt-in). Zmiana dziala od razu i tylko na wiadomosci
-- wyslane po niej (nieretroaktywnosc — ttlSec leci w ramce 0x05).

local TTL_PRESETS = { 0, 30, 120, 600, 3600 }
local TTL_LABELS = {
  [0] = "Wyłączone",
  [30] = "30 sekund",
  [120] = "2 minuty",
  [600] = "10 minut",
  [3600] = "1 godzina",
}
M.TTL_PRESETS = TTL_PRESETS

ttlMenuOpen = false -- forward z renderHistory (deklaracja wyzej)

-- Chip TTL w naglowku (gdy wlaczone); G1: jawne wiadomosci nie znikaja,
-- wiec przy encryptOut OFF chipa nie ma.
local function renderTtlChip()
  local c = M.activeContact
  if not c then return "" end
  if not c.encryptOut then return "" end -- G1
  local lg = logic()
  local ttlSec = lg and lg.loadTtlSec and lg.loadTtlSec(c.name) or nil
  if not ttlSec then return "" end
  return '<span class="arkszept-ttl-chip">' .. useIcon("clock") .. "</span>"
end
M.renderTtlChip = renderTtlChip

local function openTtlView()
  local c = M.activeContact
  if not c then return end
  -- F6/E3 (dg 4321 / www 1095): preset TTL nad brudna forma = guard.
  if M.guardDirtyForm(function() openTtlView() end) then return end
  -- www updateControls (panel.js 22035f5d, 3706-3719): ttlBtn.disabled
  -- podczas nagrywania — odmowa bez skutkow ubocznych (settingsOpen i
  -- menu nietknięte, nagrywanie nieprzerywane); kanoniczny komentarz
  -- blokady w TTL_TOOL_RECORDING_TEXT.
  if M.isVosRecording() then return false end
  settingsOpen = false
  closeMenu()
  ttlMenuOpen = true
  -- podwidok czytany od gory (jak empty state): naglowek i preset
  -- "Wylaczone" musza byc widoczne bez scrollowania (adaptacja rp
  -- scrollTop = 0 -> applyScrollTop(0))
  applyScrollTop(0)
  return true
end
M.openTtlView = openTtlView

local function closeTtlView()
  ttlMenuOpen = false
end
M.closeTtlView = closeTtlView

-- Podwidok "Znikajace wiadomosci" w strefie historii: piec sztywnych
-- presetow, zaznaczony biezacy; klik = zapis + status + przerysowanie.
renderTtlView = function(c)
  local lg = logic()
  local loadFn = lg and lg.loadTtlSec or nil
  local current = loadFn and loadFn(c.name) or nil
  if not current then current = 0 end
  local parts = { '<div class="arkszept-ttl">' }
  parts[#parts + 1] = '<div class="arkszept-ttl-head">'
    .. '<button class="arkszept-icon-btn arkszept-help-back" data-event="ttl-back"'
    .. ' aria-label="Wróć do rozmowy" title="Wróć do rozmowy">'
    .. useIcon("arrow-back") .. "</button>"
    .. "<h3>Znikające wiadomości</h3></div>"
  parts[#parts + 1] = "<p>Nowe wiadomości znikają po wybranym czasie od odczytania.</p>"
  for _, preset in ipairs(TTL_PRESETS) do
    local cls = "arkszept-ttl-item"
    if current == preset then cls = cls .. " arkszept-ttl-current" end
    local tip = preset == 0 and "Wiadomości nie znikają"
      or "Nowe wiadomości znikają po czasie: " .. TTL_LABELS[preset]:lower()
    parts[#parts + 1] = '<button class="' .. cls .. '" data-event="ttl-preset"'
      .. ' data-ttl="' .. preset .. '" aria-pressed="'
      .. (current == preset and "true" or "false") .. '" title="' .. tip .. '">'
      .. TTL_LABELS[preset] .. "</button>"
  end
  parts[#parts + 1] = "</div>"
  return table.concat(parts)
end
M.renderTtlView = renderTtlView

local function onTtlPresetClick(c, preset)
  if not c then return end
  local storage = require("arkszept.storage")
  preset = tonumber(preset) or 0
  local saved = storage.saveTtlSec(c.name, preset == 0 and nil or preset)
  if not saved then
    -- 1:1 normy (panel www): odmowa zapisu nie zmienia wyboru ani widoku
    M.setStatus("Nie zapisano ustawienia znikających wiadomości — wybór pozostał bez zmian")
    return
  end
  if preset == 0 then
    M.setStatus("Znikające wiadomości wyłączone")
  else
    M.setStatus("Znikające wiadomości: " .. TTL_LABELS[preset])
  end
  renderTtlChip()
  renderHistory(c)
end
M.onTtlPresetClick = onTtlPresetClick

-- =================== Kompozer (U2) ===================

-- W7: etykieta otwierajaca panel pluginu (rp addPopupMenuEntry("ArkSzept")
-- — adapter D6: w Mudlecie odpowiednikiem jest alias /arkszept i tytul
-- panelu). Stara nazwa z working title (guard W7) zakazana w calym drzewie.
M.PANEL_LABEL = "ArkSzept"

M.SEND_LABEL = "Wyślij"
local UNPAIRED_TEXT = "Rozmowa niesparowana"
M.UNPAIRED_TEXT = UNPAIRED_TEXT

-- tooltipy ikon kompozera: czytelne, bez zargonu (W3c)
local TOOL_MIC_TIP = "Wiadomość głosowa — nagrywanie"
local TOOL_FILE_TIP = "Wiadomość głosowa z pliku"

-- U7a: interlock szyfrowania — kontrolki szyfrowane bramkowane z
-- powodami. Obrazy = ramki szyfrowane (silnik IoS dociera z M9 — tool
-- jest stubem, bramka tekstowa zywa od razu).
local TOOL_IMG_TIP = "Wyślij obraz"
local TOOL_IMG_TIP_GATE =
  "Obrazy wymagają szyfrowania — włącz „Szyfruj szepty”"
local TOOL_TTL_TIP = "Znikające wiadomości — wybierz czas"
local TOOL_TTL_TIP_GATE =
  "Znikające wiadomości wymagają szyfrowania — włącz „Szyfruj szepty”"

-- =================== F1: brzmienia kanoniczne panelu (332) ===================
-- Sekcja paritetu tekstowego 1:1 z katalogiem 332 (dg 4.0.25 / www
-- 1.5.16), znak w znak. Część brzmień ma już żywe powierzchnie w tym
-- module (tooltipy banerów, aria-label listy, walidacja formularza —
-- wlutowane wprost); reszta czeka na swoje powierzchnie z logiką
-- kolejnych fal (nagrywanie VoS, podgląd IoS, bindy, stopka). Stałe
-- poniżej zamrażają brzmienia — podmiana na żywe powierzchnie wymaga
-- logiki danej fali, nie jest wolna zmiana tekstu.
-- ---------------------------------------------------------------------------
UI_TEXTS = {
  -- banery strefy rozmowy (dg index.ts:3953, 3356, 8186, 8247)
  VERIFY_BANNER = "Kod bezpieczeństwa do sprawdzenia — porównaj go z rozmówcą poza grą.", -- dg 3953
  CHAN_ENCRYPTED_TIP = "Wiadomość szyfrowana",           -- dg 3356; www 2648
  TTL_CHIP_TIP = "Znikające wiadomości — kliknij, aby zmienić", -- dg 8186; www 866
  NEW_BELOW = "nowe poniżej",                           -- dg 8247
  -- akapity pomocy (dg index.ts:4304-4306; www panel.js:1179-1181)
  HELP_PAIRING = "Sparowanie ustala wspólne klucze szyfrowania z rozmówcą. Od tej chwili wiadomości są szyfrowane — serwer gry nie widzi ich treści.",
  HELP_CODE = "Kod bezpieczeństwa to 16 cyfr wyliczonych z kluczy obu stron. Porównaj go z rozmówcą poza grą — zgodność kodów potwierdza, że nikt się nie podszywa pod rozmowę.",
  HELP_ACTIONS = "„Wyczyść rozmowę” usuwa historię u obu stron. „Usuń parowanie” kasuje klucze — rozmowa przestaje być szyfrowana. „Napraw szyfrowanie” naprawia rozjazd kluczy.",
  -- kompozer (dg index.ts:8259; www panel.js:1984)
  COMPOSER_PLACEHOLDER = "Treść szeptu",                -- dg 8259; www 1984
  -- VoS: bramki i wskaźniki (dg index.ts:4890-4901, 2974, 4208, 7332; www)
  VOS_NEED_PAIR = "Wiadomości głosowe — sparuj najpierw", -- dg 4890; www 3383
  VOS_PEER_OLD = "Rozmówca ma starszą wersję pluginu bez głosu — sparujcie się ponownie po aktualizacji", -- dg 4892; www 3385
  VOS_COOLDOWN_PREFIX = "Kolejna wiadomość głosowa za", -- dg 4901; www 3392
  TTL_TOOL_RECORDING = "Dostępne po zakończeniu nagrywania", -- dg 2974; www 3317
  IMG_TOOL_RECORDING = "Obrazy — dostępne po zakończeniu nagrywania", -- dg 7332; www 3497
  SETTINGS_RECORDING = "Ustawienia — dostępne po zakończeniu nagrywania", -- dg 4208; www 1371
  MIC_ARIA = "Nagraj wiadomość głosową",                -- dg 8045; www 1998
  -- VoS: podgląd przed wysyłką (dg index.ts:6897-6898, 3542; www 3029-3030)
  PLAY = "Odtwórz",                                     -- dg 6897; www 3029
  PLAY_VARIANT_PREFIX = "Odtwórz (",                    -- dg 6897; www 3029
  PLAY_TIP = "Odsłuch zdekodowanej wiadomości — dokładnie to usłyszy odbiorca", -- dg 6898; www 3030
  REPLAY = "Odtwórz ponownie",                          -- dg 3542; www 2860
  -- IoS: tooltipy (www panel.js:3509, 3731)
  IMG_TOOL_TELEPATHY = "Przez telepatię: max 2 linie",  -- dg 7346; www 3509
  IMG_OVERLAY_ARIA = "Podgląd obrazu",                  -- dg 7873; www 3731
  -- natywne-only: brak odpowiednika dg/www (openUrl nie istnieje
  -- po stronie przegladarki); zoomOverlayOpen czyta z fallbackiem
  IMG_OPEN_EXTERNAL = "Otwórz poza Mudletem",
  -- MP-08/2: brzmienia kanoniczne z normy (visualContract/canonicalStrings)
  GUARD_ARIA = "Niezapisane zmiany",
  TELEPATHY_OVERCAP_TIP =
    "Za długie na telepatię — skróć albo przełącz nośnik na szept",
  -- multicast: akcje na nodze (dg index.ts:3599; www 2475)
  MC_DELETE_LEG = "Usuń u odbiorcy",                    -- dg 3599; www 2475
  -- ustawienia: stopka i bind (dg index.ts:8355-8369, 5188-5229; www)
  ENCRYPT_LABEL_TIP = "Wyłącza tylko szyfrowanie wychodzące; ustawienie chwilowe (po restarcie klienta zawsze włączone)", -- dg 8355; www 971
  ENTER_SENDS = "Enter wysyła",                         -- dg 8369
  BIND_CAPTURE_LABEL = "Ustawianie — naciśnij kombinację klawiszy (Esc anuluje)…", -- dg 5188; www 3871
  BIND_SET_TIP = "Przechwycenie następnej kombinacji klawiszy", -- dg 5191; www 3874
  BIND_CLEAR = "Wyczyść bind",                          -- dg 5198; www 3880
  PTT_MODE_TOGGLE = "Przełącznik",                      -- dg 5217; www 3893
  PTT_MODE_TIP = "Tryb przełącznika: naciśnij, aby nagrać, i ponownie, aby zakończyć. PTT: przytrzymaj klawisz i mów — puszczenie kończy nagrywanie", -- dg 5224; www 3899
  PTT_TOGGLED_OFF = "Tryb bindu: przełącznik",         -- dg 5229; www 3904
  BIND_POLICY_INTERFACE = "Nie zapisano bindu — Tab, Enter i Space są zarezerwowane dla interfejsu", -- www panel.js:4295 (MP-06/3)
  -- kontakty: potwierdzenie usunięcia (dg index.ts:5616; www 1544)
  CONTACT_DELETE_CONFIRM = "Usunąć kontakt",            -- dg 5616; www 1544
}
M.UI_TEXTS = UI_TEXTS
-- MP-04/5: eksporty kanonicznych komentarzy blokady dla host.paintMenu
-- i host.paintTopbar (jedno zrodlo: UI_TEXTS).
M.TTL_TOOL_RECORDING_TEXT = UI_TEXTS.TTL_TOOL_RECORDING
M.SETTINGS_RECORDING_TEXT = UI_TEXTS.SETTINGS_RECORDING

local function renderMicGate()
  -- bramka VoS (caps): obecnosc gate'u pilnowana, disabled runtime
  return '<span class="arkszept-gate" data-gate="mic"></span>'
end

local function renderImgGate()
  -- bramka IoS (caps+cooldown)
  return '<span class="arkszept-gate" data-gate="img"></span>'
end

local function renderComposerTools()
  local c = M.activeContact
  local imgTip = (c and c.encryptOut == false) and TOOL_IMG_TIP_GATE or TOOL_IMG_TIP
  return table.concat({
    '<button class="arkszept-tool arkszept-tool-mic" title="', TOOL_MIC_TIP, '">',
    useIcon("mic"), "</button>",
    '<button class="arkszept-tool arkszept-tool-img" data-event="img-pick"'
      .. ' title="', imgTip, '">',
    useIcon("image"), '<span class="arkszept-img-cd"></span>', "</button>",
    '<button class="arkszept-tool arkszept-tool-active" title="Nośnik">',
    useIcon("dots"), "</button>",
    '<button class="arkszept-tool arkszept-tool-emoji" data-event="emoji-toggle"'
      .. ' title="Wstaw emoji" aria-label="Wstaw emoji"'
      .. ' aria-controls="arkszept-emoji-panel" aria-expanded="'
      .. (M.viewState().emojiOpen and "true" or "false") .. '">',
    useIcon("smile"), "</button>",
    renderMicGate(), renderImgGate(),
  })
end
M.renderComposerTools = renderComposerTools

-- F9/U7a + W3cd: przycisk TTL osobno od toolbara ikon, zinlinowany w
-- wierszu kompozera miedzy polem a Wyślij (kolejnosc pinuje
-- konkatenacje — adaptacja D6: brak DOM appendChild); przy encryptOut
-- OFF bramka z powodem (U7a).
local function renderComposerRow(c)
  local tip = (c and c.encryptOut == false) and TOOL_TTL_TIP_GATE or TOOL_TTL_TIP
  return table.concat({
    '<div class="arkszept-composer-input" data-event="composer-input"></div>',
    '<button class="arkszept-tool arkszept-tool-ttl" title="' .. tip .. '"'
      .. ' data-event="ttl-open">' .. useIcon("clock") .. "</button>",
    makeButton("arkszept-send-btn", M.SEND_LABEL),
  })
end
M.renderComposerRow = renderComposerRow

-- =================== Chip nośnika (U2/W3a) ===================
-- W3a: telepatia to czasowy bonus w grze — nośnik NIE persistuje i nie
-- ma master toggle'a; chip chowany przy braku kontaktu (nie martwy
-- disabled); pozycja "Telepatia" zawsze wybieralna.

local bearerMenuOpen = false

local function renderBearerChip()
  local c = M.activeContact
  if not c then
    return '<button class="arkszept-chip arkszept-bearer-chip arkszept-hidden"'
      .. ' aria-expanded="false"></button>'
  end
  local eff = c.bearer == "telepatia" and "telepatia" or "szept"
  local label = eff == "telepatia" and "Telepatia" or "Szept"
  return '<button class="arkszept-chip arkszept-bearer-chip"'
    .. ' title="Nośnik wychodzący — kliknij, aby zmienić"'
    .. ' aria-expanded="' .. (bearerMenuOpen and "true" or "false") .. '"'
    .. ' data-event="bearer-toggle">' .. label .. " ▾</button>"
end
M.renderBearerChip = renderBearerChip

local function renderBearerMenu()
  if not bearerMenuOpen then return "" end
  local c = M.activeContact
  if not c then return "" end
  local eff = c.bearer == "telepatia" and "telepatia" or "szept"
  local parts = { '<div class="arkszept-bearer-menu" role="menu">' }
  for _, opt in ipairs({ "szept", "telepatia" }) do
    local label = opt == "telepatia" and "Telepatia" or "Szept"
    local cls = "arkszept-menu-item"
    if eff == opt then cls = cls .. " arkszept-ttl-current" end
    local tip = "Nośnik wychodzący dla " .. c.name .. ": " .. opt
    parts[#parts + 1] = '<button class="' .. cls .. '" data-event="bearer-pick"'
      .. ' data-bearer="' .. opt .. '" aria-pressed="'
      .. (eff == opt and "true" or "false") .. '" title="' .. tip .. '">'
      .. label .. "</button>"
  end
  parts[#parts + 1] = "</div>"
  return table.concat(parts)
end
M.renderBearerMenu = renderBearerMenu

local function toggleBearerMenu()
  if bearerMenuOpen then
    bearerMenuOpen = false
  else
    if not M.activeContact then return end
    bearerMenuOpen = true
    closeMenu() -- wzajemnie rozlaczne z menu trojkropkowym
  end
end
M.toggleBearerMenu = toggleBearerMenu

local function onBearerPick(opt)
  local c = M.activeContact
  if not c then return end
  c.bearer = opt == "telepatia" and "telepatia" or "szept" -- sesyjny (W3a)
  bearerMenuOpen = false
  -- dg (index.ts:4160): status wyboru nosnika z imieniem kontaktu
  M.setStatus("Nośnik dla " .. c.name .. ": " .. c.bearer)
end
M.onBearerPick = onBearerPick

-- Licznik linii telepatii: estymata arytmetyczna z wire.lua (UI-v3 pkt 7.1)
local TOOLTIP_TOO_LONG =
  "Za długie na telepatię — skróć albo przełącz nośnik na szept"

local function renderLineCounter(textBytes, timed)
  local lg = logic()
  local TELEPATHY_MAX_LINES = lg and lg.TELEPATHY_MAX_LINES or 2
  local n = wire.estimateMsgLines(textBytes or 0, timed == true)
  local cls = "arkszept-accent-text"
  if n > TELEPATHY_MAX_LINES then cls = "arkszept-danger-text" end
  return '<span class="arkszept-line-counter ' .. cls .. '" title="'
    .. (n > TELEPATHY_MAX_LINES and TOOLTIP_TOO_LONG or "") .. '">linie: '
    .. n .. "/" .. TELEPATHY_MAX_LINES .. "</span>"
end
M.renderLineCounter = renderLineCounter

-- =================== Multicast: stan pickera (U3) ===================
-- Stan wyboru odbiorcow (RAM-only, jak w rp — zaznaczenie nie persistuje).
local mcMode = "current" -- "current" | "picked"
local mcPicked = {}      -- imiona (tablica-as-set)
local pickerOpen = false
local mcAutoNote = nil   -- 1d: trwala notka po auto-zaznaczeniu z 0 trafien

-- =================== U7c: panel emoji (czyste UI) ===================
-- Wstawia na kursorze, NIGDY nie wysyla; wspoldzieli host z pickerem
-- Do: — wzajemnie rozlaczne. Ostatnie w prefs adaptera (rp localStorage
-- "arkszept.emoji_recent", max 16 — klucz i limit 1:1).
local emojiOpen = false
local emojiQuery = ""
local EMOJI_RECENT_KEY = "arkszept.emoji_recent"
local EMOJI_RECENT_MAX = 16

-- Port emoji.js: kuratorski zestaw (sekcje + polskie nazwy do szukania).
local function loadEmojiSections()
  local ok, emoji = pcall(require, "arkszept.emoji")
  if ok and emoji and emoji.EMOJI_SECTIONS then return emoji.EMOJI_SECTIONS end
  return {}
end

local function loadEmojiRecent()
  if type(loadPrefs) ~= "function" then return {} end
  local ok, list = pcall(loadPrefs, EMOJI_RECENT_KEY)
  if not ok or type(list) ~= "table" then return {} end
  local out = {}
  for _, x in ipairs(list) do
    if type(x) == "string" then out[#out + 1] = x end
  end
  return out
end

local function pushEmojiRecent(ch)
  local list = {}
  for _, x in ipairs(loadEmojiRecent()) do
    if x ~= ch then list[#list + 1] = x end
  end
  table.insert(list, 1, ch)
  while #list > EMOJI_RECENT_MAX do table.remove(list) end
  if type(savePrefs) == "function" then
    pcall(savePrefs, EMOJI_RECENT_KEY, list)
  end
end

-- Wstawianie na kursorze: pola selectionStart/End zyja na stubie
-- textarea (adapter podmienia na DOM tak jak rp); brak = koniec pola.
local function insertEmoji(ch)
  local ta = textarea
  local text = ta.text or ""
  local startPos = ta.selectionStart or #text
  local endPos = ta.selectionEnd or startPos
  ta.text = string.sub(text, 1, startPos) .. ch .. string.sub(text, endPos + 1)
  local pos = startPos + #ch
  ta.selectionStart = pos
  ta.selectionEnd = pos
  pushEmojiRecent(ch)
  autoGrowTextarea()
end

local function toggleEmojiPanel()
  if not emojiOpen and not M.activeContact then return end
  -- MP-PARITY-109 (PARITY-v1 emoji/dirtyFormRequiresGuard): otwarcie
  -- pickera nad brudna forma = guard z odlozonym otwarciem; zamykanie
  -- otwartego pickera przechodzi bez guardu (jak menu w F6/E3).
  if not emojiOpen then
    if M.guardDirtyForm(function() toggleEmojiPanel() end) then return end
  end
  emojiOpen = not emojiOpen
  emojiQuery = ""
  if emojiOpen then
    -- wzajemnie rozlaczny z pickerem Do: (U7c)
    pickerOpen = false
    -- MP-PARITY-110 (PARITY-v1 emoji/closeOnOpen): otwarcie zamyka
    -- pozostale warstwy — czysta forma inline, settings, help, ttl,
    -- sas, contact-picker (wyzej), menu i bearer-menu.
    if inlineMode == "add" or inlineMode == "edit" then
      M.cancelInline()
    end
    settingsOpen = false
    helpOpen = false
    closeTtlView()
    sasViewOpen = false
    closeMenu()
    bearerMenuOpen = false
  end
end

-- Panel emoji do hosta pickera (rp renderEmojiPanel, index.ts:6623):
-- szukajka + sekcja ostatnich (tylko bez zapytania) + siatka sekcji.
local function renderEmojiPanel()
  local c = M.activeContact
  if not emojiOpen or not c then return "" end
  local parts = { '<div class="arkszept-emoji-panel"'
    .. ' id="arkszept-emoji-panel" role="dialog" aria-label="Wstaw emoji">' }
  parts[#parts + 1] = '<input class="arkszept-emoji-search"'
    .. ' data-event="emoji-search" placeholder="Szukaj emoji…" value="'
    .. (emojiQuery or "") .. '"/>'
  local q = string.lower(string.gsub(emojiQuery or "", "^%s*(.-)%s*$", "%1"))
  local recent = loadEmojiRecent()
  if q == "" and #recent > 0 then
    local rec = {}
    for _, chp in ipairs(recent) do
      rec[#rec + 1] = '<button class="arkszept-emoji-item"'
        .. ' data-event="emoji-pick" data-ch="' .. chp .. '"'
        .. ' title="' .. chp .. '">' .. chp .. "</button>"
    end
    parts[#parts + 1] = '<div class="arkszept-emoji-recent">'
      .. table.concat(rec) .. "</div>"
  end
  local grid = {}
  for _, sec in ipairs(loadEmojiSections()) do
    local items = {}
    for _, it in ipairs(sec.items or {}) do
      if q == "" or string.find(string.lower(it.name or ""), q, 1, true) then
        items[#items + 1] = '<button class="arkszept-emoji-item"'
          .. ' data-event="emoji-pick" data-ch="' .. it.ch .. '"'
          .. ' title="' .. (it.name or it.ch) .. '">' .. it.ch .. "</button>"
      end
    end
    if #items > 0 then
      grid[#grid + 1] = '<div class="arkszept-emoji-head">' .. sec.name .. "</div>"
      grid[#grid + 1] = '<div class="arkszept-emoji-row">'
        .. table.concat(items) .. "</div>"
    end
  end
  parts[#parts + 1] = '<div class="arkszept-emoji-grid">'
    .. table.concat(grid) .. "</div>"
  parts[#parts + 1] = "</div>"
  return table.concat(parts)
end

-- (pierwsze dwa nazwiska alfabetycznie + "+K"); przy nosniku telepatia
-- zawsze biezacy kontakt (multicast zakazany — ARKSZEPT-v1 v1.4).
-- Adaptacja: rp sortuje localeCompare("pl") — port bytowo (determinizm,
-- C-locale); zestaw imion po mcNorm jest ASCII, wiec kolejnosc zgodna.
local function mcLabel()
  local c = M.activeContact
  if not c then return "—" end
  if mcMode ~= "picked" or c.bearer == "telepatia" then return c.name end
  local names = {}
  for name in pairs(mcPicked) do names[#names + 1] = name end
  if #names == 0 then return c.name end
  table.sort(names)
  local head = table.concat({ names[1], names[2] or names[1] }, ", ")
  if #names == 1 then head = names[1] end
  return #names > 2 and (head .. " +" .. (#names - 2)) or head
end

local function renderDoBtn()
  local c = M.activeContact
  if not c then
    return '<button class="arkszept-do-btn" disabled>Odbiorcy: —</button>'
  end
  return '<button class="arkszept-do-btn" data-event="do-toggle"'
    .. ' title="Odbiorcy — kliknij, aby zmienić">Odbiorcy: '
    .. mcLabel() .. " ▾</button>"
end
M.renderDoBtn = renderDoBtn

-- 1d: auto-zaznaczanie NIGDY nie wysyla — tylko ustawia zaznaczenie;
-- wysylka zawsze swiadomym [Wyslij]. Dopasowanie po normalizacji
-- (lowercase + strip diakrytykow) i imieniu jako SLOWIE w opisie —
-- GMCP desc to pelny opis postaci, nigdy czyste imie.
local function mcAutoSelect(names, emptyNote)
  local lg = logic()
  local contacts = (lg and lg.contacts) or M.contacts or {}
  local matched = lg and lg.mcMatchContacts
    and lg.mcMatchContacts(contacts, names) or {}
  mcPicked = {}
  for _, n in ipairs(matched) do mcPicked[n] = true end
  if #matched == 0 then
    -- brak imienia w opisie = brak oficjalnego poznania — 0 jest
    -- POPRAWNE; wracamy na Biezacy kontakt i pokazujemy notke (cicha
    -- porazka zakazana)
    mcMode = "current"
    -- MP-09 #7: dopisek 1:1 z dg (index.ts mcAutoSelect) — 0 trafien to
    -- poprawny wynik przy opisach z gry rozniacych sie od imion kontaktow
    mcAutoNote = string.upper(string.sub(emptyNote, 1, 1))
      .. string.sub(emptyNote, 2)
      .. " — wybrano: 0 (opisy z gry ≠ imiona kontaktów)"
      .. " — wybrano: 0 (opisy z gry ≠ imiona kontaktów)"
  else
    mcMode = "picked"
    mcAutoNote = nil
  end
end
M.mcAutoSelect = mcAutoSelect

-- Picker odbiorcow (UI-v3 pkt 7.2): radio Biezacy/Wybrani + checklista
-- sparowanych (niesparowani disabled z tooltipem) + auto-zaznaczanie
-- z GMCP + licznik + notka.
local function renderPicker()
  local c = M.activeContact
  if not pickerOpen or not c then
    -- U7c: panel emoji dzieli host z pickerem Do: (obie warstwy z tej
    -- funkcji; wzajemna rozlacznosc stanow w toggle*)
    return renderEmojiPanel()
  end
  local lg = logic()
  local contacts = (lg and lg.contacts) or M.contacts or {}
  local parts = { '<div class="arkszept-picker">' }
  parts[#parts + 1] = '<div class="arkszept-picker-head">Odbiorcy</div>'
  local curSel = mcMode == "current"
  parts[#parts + 1] = '<button class="arkszept-picker-radio"'
    .. ' data-event="mc-radio-current" aria-checked="'
    .. (curSel and "true" or "false") .. '">'
    .. (curSel and "● Bieżący kontakt (" or "○ Bieżący kontakt (") .. c.name .. ")</button>"
  parts[#parts + 1] = '<button class="arkszept-picker-radio"'
    .. ' data-event="mc-radio-picked" aria-checked="'
    .. (not curSel and "true" or "false") .. '">'
    .. (not curSel and "● " or "○ ") .. "Wybrani:</button>"
  local list = {}
  for _, k in ipairs(contacts) do
    local paired = k.machine and k.machine.state == "sparowany"
      and k.machine.session and k.machine.session.active
    list[#list + 1] = '<label class="arkszept-pick-item"'
      .. (paired and "" or ' title="Sparuj najpierw"') .. ">"
      .. '<input type="checkbox" data-event="mc-pick" data-name="' .. k.name .. '"'
      .. (mcPicked[k.name] and " checked" or "")
      .. (paired and "" or " disabled") .. "/>" .. k.name .. "</label>"
  end
  parts[#parts + 1] = '<div class="arkszept-pick-list">'
    .. table.concat(list) .. "</div>"
  parts[#parts + 1] = '<div class="arkszept-pick-auto">'
    .. makeButton("arkszept-btn arkszept-pick-team", "Cała drużyna",
        "Zaznacz sparowane kontakty z aktualnej drużyny")
    .. makeButton("arkszept-btn arkszept-pick-location", "Wszyscy na lokacji",
        "Zaznacz sparowane kontakty obecne na lokacji")
    .. "</div>"
  local n = 0
  for _ in pairs(mcPicked) do n = n + 1 end
  parts[#parts + 1] = '<div class="arkszept-pick-count">wybrano: '
    .. n .. " — sparowani</div>"
  if mcAutoNote then
    parts[#parts + 1] = '<div class="arkszept-picker-note">' .. mcAutoNote .. "</div>"
  end
  parts[#parts + 1] = "</div>"
  parts[#parts + 1] = renderEmojiPanel()
  return table.concat(parts)
end
M.renderPicker = renderPicker

-- Meta-wiersz kompozera (UI-v3 pkt 7.1/7.2): picker host nad wierszem,
-- w wierszu licznik linii telepatii + przycisk Do:.
-- IoS (M7a): wiersz sciezki obrazu — Mudlet nie ma natywnego picker
-- plikow, wiec obraz wybiera sie sciezka (PNG/JPEG z dysku, bajty
-- as-is). Wiersz otwiera klik w ikone obrazka w toolbarze.
local imgPathOpen = false
local imgPathText = ""
iosController = nil

local function iosEntryError()
  local lg = logic()
  local left = lg and lg.iosCooldownLeft and lg.iosCooldownLeft() or 0
  if left > 0 then return "Obraz można wysyłać co 120 s — odczekaj" end
  if not iosController then return "Przetwarzanie obrazów nie jest dostępne" end
  local c = M.activeContact
  if not c then return "Wybierz kontakt przed przygotowaniem obrazu" end
  if c.encryptOut == false then return TOOL_IMG_TIP_GATE end
  local m = c.machine
  local active = m and m.session and m.session.active
  if type(active) == "function" then active = active() end
  if not m or m.state ~= "sparowany" or not active then
    return "Obrazy wymagają sparowania kontaktu"
  end
  if math.floor((tonumber(m.peerCaps) or 0) / 2) % 2 ~= 1 then
    return "Rozmówca nie obsługuje obrazów"
  end
  return nil
end

function M.setIosController(controller)
  iosController = controller
  notify("ios")
end

function M.iosProcessFile(path)
  local entryErr = iosEntryError()
  if entryErr then M.setStatus(entryErr); return nil, entryErr end
  local started, err = iosController:startFile(M.activeContact, path, function(_, processErr)
    if processErr then M.setStatus(processErr.message or tostring(processErr)) end
    notify("ios")
  end)
  if not started then M.setStatus(err and err.message or tostring(err or "Błąd obrazu")) end
  notify("ios")
  return started, err
end

function M.iosClipboard()
  local entryErr = iosEntryError()
  if entryErr then M.setStatus(entryErr); return nil, entryErr end
  local started, err = iosController:startClipboard(M.activeContact, function(_, processErr)
    if processErr then M.setStatus(processErr.message or tostring(processErr)) end
    notify("ios")
  end)
  if not started then M.setStatus(err and err.message or tostring(err or "Błąd schowka")) end
  notify("ios")
  return started, err
end

function M.iosSetGray(value)
  if not iosController then return nil, "Brak kontrolera IoS" end
  local result, err = iosController:setGray(value == true, function(_, processErr)
    if processErr then M.setStatus(processErr.message or tostring(processErr)) end
    notify("ios")
  end)
  notify("ios")
  return result, err
end

function M.iosSetCaption(value)
  if not iosController then return nil, { message = "Brak kontrolera IoS" } end
  local result, err = iosController:setCaption(value, function(_, processErr)
    if processErr then M.setStatus(processErr.message or tostring(processErr)) end
    notify("ios")
  end)
  notify("ios")
  return result, err
end

function M.sendIosPreview()
  if not iosController or not iosController.preview then return nil, "Brak podglądu IoS" end
  local result, err = iosController:send()
  if result and result.ok then
    iosController:finishSend()
    imgPathOpen, imgPathText = false, ""
  else
    local message = result and result.reason or err and (err.message or tostring(err))
      or "Nie udało się wysłać obrazu"
    M.setStatus(message)
  end
  notify("ios")
  return result, err
end

function M.cancelIosPreview()
  if not iosController then return false end
  local result = iosController:cancel("user")
  notify("ios")
  return result
end

local function renderImgPathRow()
  if not imgPathOpen then return "" end
  return '<div class="arkszept-img-path-row">'
    .. '<input class="arkszept-img-path" data-event="img-path"'
    .. ' placeholder="Ścieżka do pliku PNG/JPEG"'
    .. ' value="' .. tostring(imgPathText) .. '"/>'
    .. '<button class="arkszept-btn" data-event="img-send"'
    .. ' title="Wyślij obraz — bajty as-is (PNG/JPEG)">Wyślij obraz</button>'
    .. "</div>"
end

local function renderComposerMeta()
  return table.concat({
    '<div class="arkszept-picker-host">' .. renderPicker() .. "</div>",
    renderImgPathRow(),
    '<div class="arkszept-composer-meta">'
      .. renderLineCounter(#(textarea.text or ""), false)
      .. renderDoBtn() .. "</div>",
  })
end
M.renderComposerMeta = renderComposerMeta

-- U3: zwiniety agregat opisuje wynik transportu per odbiorca. Nogi
-- czesciowe maja ikone i powod po rozwinieciu, bez osobnej listy w naglowku.
function buildMcStatus(c, e, i) -- forward z renderHistory (deklaracja wyzej)
  local legs = e.recipients or {}
  local parts = { '<div class="arkszept-mc-status"><span>' }
  local sent, pending, unsent = {}, {}, {}
  for _, l in ipairs(legs) do
    if l.status == "wyslano" then sent[#sent + 1] = l.name
    elseif l.status == "pending" then pending[#pending + 1] = l.name
    elseif l.status == "nie-wyslano" then unsent[#unsent + 1] = l.name end
  end
  local bits = {}
  if #sent > 0 then bits[#bits + 1] = "✓ wysłano: " .. table.concat(sent, ", ") end
  if #pending > 0 then bits[#bits + 1] = "⏳ " .. table.concat(pending, ", ") end
  if #unsent > 0 then bits[#bits + 1] = "✗ " .. table.concat(unsent, ", ") end
  parts[#parts + 1] = table.concat(bits, "  ·  ")
  parts[#parts + 1] = '</span><button class="arkszept-mc-toggle"'
    .. ' data-event="mc-toggle" data-entry="' .. i .. '"'
    .. ' title="Rozwiń statusy per odbiorca">'
    .. (e.mcExpanded and "zwiń" or "rozwiń") .. "</button></div>"
  if e.mcExpanded then
    for _, l in ipairs(legs) do
      local icon = l.status == "wyslano" and "✓"
        or (l.status == "pending" and "⏳" or "✗")
      local info = l.plain and " (jawnie)" or ""
      if l.deleted then info = info .. " — wysłano żądanie usunięcia"
      elseif l.reason then info = info .. " — " .. l.reason end
      parts[#parts + 1] = '<div class="arkszept-mc-row">' .. icon .. " "
        .. l.name .. info .. "</div>"
    end
  end
  parts[#parts + 1] = "</div>"
  return table.concat(parts)
end
M.buildMcStatus = buildMcStatus

-- A5: reset stanu wyboru odbiorcow (wzorzec destroy() z rp: bez tego
-- restart pluginu wisi z zaznaczeniami po kontaktach, ktorych juz nie
-- ma w pamieci). Wywoluje go wiring przy sysUninstallPackage.
local function resetMcState()
  mcMode = "current"
  mcPicked = {}
  pickerOpen = false
  mcAutoNote = nil
end
M.resetMcState = resetMcState

local function togglePicker()
  if not pickerOpen and not M.activeContact then return end
  pickerOpen = not pickerOpen
  if pickerOpen then
    -- U7c: wzajemnie rozlaczny z panelem emoji
    emojiOpen = false
    emojiQuery = ""
  end
end
M.togglePicker = togglePicker

-- Dispatcher zdarzen kompozera/pickera (kliki z data-event; adapter
-- panelu podpina je pod klawiature/mysz). auto-zaznaczenie idzie
-- wylacznie przez te przyciski — NIGDY nie wysyla.
function M.onComposerEvent(event, arg)
  if event == "do-toggle" then
    togglePicker()
  elseif event == "mc-radio-current" then
    mcMode = "current"
    mcAutoNote = nil
  elseif event == "mc-radio-picked" then
    mcMode = "picked"
    mcAutoNote = nil
  elseif event == "mc-pick" then
    -- arg = {name=..., checked=bool}; reczna zmiana kasuje notke 1d
    if arg and arg.name then
      mcPicked[arg.name] = arg.checked and true or nil
      mcMode = "picked"
      mcAutoNote = nil
    end
  elseif event == "pick-team" then
    local okG, gmcp_objects = pcall(require, "arkszept.gmcp_objects")
    local names = okG and gmcp_objects.getTeamMembers() or {}
    mcAutoSelect(names, "Drużyna: brak sparowanych kontaktów do zaznaczenia")
  elseif event == "pick-location" then
    local okG, gmcp_objects = pcall(require, "arkszept.gmcp_objects")
    local objs = okG and gmcp_objects.getObjectsOnLocation() or {}
    local names = {}
    for _, o in ipairs(objs) do
      -- B1 1:1 z dg (index.ts:5109-5116): __category "player" = my sami;
      -- inni gracze bez druzyny siedza w "rest-noncombat" — bez filtra
      -- allowlist; wybor robia nazwy kontaktow w mcAutoSelect.
      if o.__category ~= "player" then
        names[#names + 1] = o.desc or ""
      end
    end
    mcAutoSelect(names, "Lokacja: brak sparowanych kontaktów do zaznaczenia")
  elseif event == "emoji-toggle" then
    toggleEmojiPanel()
  elseif event == "emoji-pick" then
    -- wstawienie na kursorze + recent; wysylka zawsze swiadomym [Wyslij]
    if arg and arg.ch then insertEmoji(arg.ch) end
  elseif event == "emoji-search" then
    emojiQuery = (arg and arg.q) or ""
  elseif event == "img-pick" then
    -- IoS: wiersz sciezki wzajemnie rozlaczny z pickerem multicastu
    -- i panelem emoji (warstwy wewnetrzne kompozera)
    imgPathOpen = not imgPathOpen
    if not imgPathOpen and iosController then iosController:cancel("close") end
    if imgPathOpen then
      pickerOpen = false
      emojiOpen = false
      emojiQuery = ""
    end
  elseif event == "img-path" then
    if type(arg) == "table" then imgPathText = tostring(arg.text or "")
    else imgPathText = tostring(arg or "") end
  elseif event == "img-send" then
    M.iosProcessFile(imgPathText)
  elseif event == "img-clipboard" then
    M.iosClipboard()
  elseif event == "img-gray" then
    M.iosSetGray(not (iosController and iosController.preview
      and iosController.preview.gray))
  elseif event == "img-caption" then
    M.iosSetCaption(arg and arg.text or "")
  elseif event == "img-send-preview" then
    M.sendIosPreview()
  elseif event == "img-cancel" then
    M.cancelIosPreview()
  end
end

-- =================== Wiadomosci glosowe: PTT, blur, bind (W3e) ===================

local PTT_KEY = "arkszept.voice_ptt"
-- MP-03/5: PTT jest per postac (rp: prefiks name + ":" jak w normie —
-- LS_CURRENT_CHAR_KEY w character_context.js). Surowa nazwa z GMCP bez
-- fallbacku "_wspolny" z logiki; brak postaci = stary wspolny klucz.
local function charPrefPrefix()
  local g = rawget(_G, "gmcp")
  local name = g and g.Char and g.Char.Name and g.Char.Name.name
  if type(name) ~= "string" then return "" end
  name = name:gsub("^%s+", ""):gsub("%s+$", "")
  if name == "" then return "" end
  return name .. ":"
end
local function loadVoicePtt()
  return loadPrefs and loadPrefs(charPrefPrefix() .. PTT_KEY) == true or false
end
local function saveVoicePtt(v)
  if savePrefs then savePrefs(charPrefPrefix() .. PTT_KEY, v == true) end
end
M.loadVoicePtt = loadVoicePtt
M.saveVoicePtt = saveVoicePtt

-- F4/D1: bind nagrywania 1:1 z norma (dg index.ts:2032-2086 / www logic
-- 1909-1930). Pref globalny; ksztalt {code,ctrl,alt,shift}; load odrzuca
-- brak/zly code (nie-string lub pusty), pola boolowskie przymuszone;
-- save(nil) kasuje zapis.
local VOICE_BIND_KEY = "arkszept.voice_bind"
local function loadVoiceBind()
  local raw = loadPrefs and loadPrefs(VOICE_BIND_KEY) or nil
  if type(raw) ~= "table" then return nil end
  if type(raw.code) ~= "string" or raw.code == "" then return nil end
  -- koercja truthy jak w normie (!!p.ctrl): dowolna wartosc logiczna
  return { code = raw.code, ctrl = not not raw.ctrl, alt = not not raw.alt,
    shift = not not raw.shift }
end

local function saveVoiceBind(b)
  if not savePrefs then return end
  if b == nil then
    savePrefs(VOICE_BIND_KEY, nil)
    return
  end
  -- zapis normalizowany; walidacja code nalezy do load (jak w normie)
  savePrefs(VOICE_BIND_KEY, { code = b.code, ctrl = not not b.ctrl,
    alt = not not b.alt, shift = not not b.shift })
end

-- formatVoiceBind 1:1 (dg 2075-2086 / www panel 3782-3793): "brak";
-- strip przedrostkow Digit/Key; kolejnosc CTRL+ALT+SHIFT; join "+".
local function formatVoiceBind(b)
  if not b then return "brak" end
  local key = tostring(b.code or "")
  if string.sub(key, 1, 5) == "Digit" then key = string.sub(key, 6)
  elseif string.sub(key, 1, 3) == "Key" then key = string.sub(key, 4) end
  local parts = {}
  if b.ctrl then parts[#parts + 1] = "CTRL" end
  if b.alt then parts[#parts + 1] = "ALT" end
  if b.shift then parts[#parts + 1] = "SHIFT" end
  parts[#parts + 1] = key
  return table.concat(parts, "+")
end

M.loadVoiceBind = loadVoiceBind
M.saveVoiceBind = saveVoiceBind
M.formatVoiceBind = formatVoiceBind

-- F4/D3: stan przechwycenia bindu w Ustawieniach. Wachlarz tempKey
-- rejestruje host (warstwa natywna); tu tylko flaga dla renderu i dispatchu.
local voiceBindCaptureOn = false
local function setVoiceBindCapture(on)
  voiceBindCaptureOn = on == true
end
local function voiceBindCapture()
  return voiceBindCaptureOn
end
M.setVoiceBindCapture = setVoiceBindCapture
M.voiceBindCapture = voiceBindCapture

-- =================== MP-04/4: zoom obrazu (warstwa) ===================
-- Zoom jest wierzcholkiem stosu Escape i pierwsza pozycja listy
-- blokujacej bind glosowy (www panel.js onDocKeydown, commit 22035f5d:
-- zoomUrl || form-guard || pendingMenuConfirm || reactPickerFor ||
-- delConfirmEntry). Otwarcie domyka warstwy przejsciowe 1:1 z normowym
-- closeTransientLayers (panel.js 4204). Render overlaya wykonuje host
-- przez adapter (natywna labelka, UI-D10); klik w overlay zamyka zoom
-- w modelu, a adapter.close sprzata kanoniczna kopie pliku.
-- Stan zoomu w jednym agregacie: main chunk ui.lua pracuje pod limitem
-- 200 zmiennych lokalnych Lua 5.1 (luac -p na instrumencie) — osobne
-- lokale zoomOpen/zoomAdapter/closeZoom przekroczylyby limit.
local zoom = { open = false, adapter = nil }
function M.setZoomAdapter(a)
  if type(a) == "table" then zoom.adapter = a end
end

M.closeZoom = function()
  if not zoom.open then return false end
  zoom.open = false
  if zoom.adapter and type(zoom.adapter.close) == "function" then
    pcall(zoom.adapter.close)
  end
  return true
end
M.zoomOpen = function() return zoom.open end

-- MP-PARITY-125..130 (PARITY-v1 layers/imageZoomAccessibility):
-- kanoniczny deskryptor dostepnosci zoomu — zrodlo prawdy modelu.
-- Natywnie brak ARIA i API fokusu na labelach (UI-MUDLET.md): role,
-- ariaModal, initialFocus, focusTrap i restoreFocus sa realizowane
-- strukturalnie (osobne okno labeli, modalBlock, brak fokusu do
-- przeniesienia — linia komend nietknieta), a ariaLabel tooltipem
-- labeli (host.lua zoomOverlayOpen czyta ja stad). Zwrot zawsze swieza
-- kopia — deskryptor nie jest mutowalny z zewnatrz.
function M.zoomAccessibility()
  return {
    role = "dialog",
    ariaModal = true,
    -- MP-08/2: etykieta ze wspolnego zrodla kanonicznego
    -- (MP-PARITY-140) — rejestr M.canonicalStrings, nie druga kopia.
    ariaLabel = UI_TEXTS.IMG_OVERLAY_ARIA,
    initialFocus = true,
    focusTrap = true,
    restoreFocus = true,
  }
end

function M.openZoom(entry)
  -- norma openZoom: closeTransientLayers przed otwarciem; kazda galaz
  -- tylko zamyka/anuluje — nigdy nie zatwierdza akcji.
  M.closeZoom()
  if emojiOpen then
    emojiOpen = false
    emojiQuery = ""
  end
  closeMenu()
  bearerMenuOpen = false
  pickerOpen = false
  reactPickerFor = nil
  delConfirmEntry = nil
  M.removeInlineGuard()
  zoom.open = true
  local ok = true
  -- pcall laczy odmowe adaptera (false) i awarie (error) w jedna galaz:
  -- kazdy skladnik and/or jest osiagalny z testu.
  if zoom.adapter and type(zoom.adapter.open) == "function" then
    local pOk, res = pcall(zoom.adapter.open, entry)
    ok = pOk and res ~= false
  end
  if not ok then zoom.open = false end
  return ok
end

-- F4/D6: "Enter wysyla" — globalny pref, domyslnie true (dg index.ts:
-- 2011-2027 / www logic 1985-1997). Natywnie pole komend jest
-- jednoliniowe: brak Ctrl/Shift+Enter i nowej linii (R3), wiec
-- enterSends=false oznacza Enter bez wysylki, tekst zostaje.
local ENTER_SENDS_KEY = "arkszept.enter_sends"
local function loadEnterSends()
  local v = loadPrefs and loadPrefs(ENTER_SENDS_KEY)
  if v == nil then return true end
  return v == true
end

local function saveEnterSends(v)
  if savePrefs then savePrefs(ENTER_SENDS_KEY, v == true) end
end

M.loadEnterSends = loadEnterSends
M.saveEnterSends = saveEnterSends

-- F4/D4+D7: guard modalny dispatchu bindu (dg 2280-2304 / www 4062-4074).
-- Warstwy przejmujace klawiature: ZOOM obrazu (MP-04/4, www: zoomUrl —
-- pierwsza pozycja listy), picker reakcji, confirm usuwania wpisu,
-- tryb confirmDelete formularza, overlay sciezki obrazu IoS. Menu i emoji
-- celowo NIE (niemodalne w normie). Guard niezapisanych zmian formularza
-- (fala 6, inlineGuardShown) tez blokuje — dg 2295 / www 4050.
-- Guard pol tekstowych (TEXTAREA/INPUT) jest nieosiagalny natywnie —
-- brak API fokusu (R4/D7).
function M.modalBlock()
  if zoom.open then return true end
  if reactPickerFor ~= nil then return true end
  if delConfirmEntry ~= nil then return true end
  if inlineMode == "confirmDelete" then return true end
  if imgPathOpen then return true end
  -- F6/E4: guard niezapisanych zmian domyka hak z Fali 4 (dg 2295 /
  -- www 4050) — bind glosowy nie strzela nad guardem.
  if inlineGuardShown then return true end
  return false
end

local vosController = nil
vosReceiver = nil
local vosRecording = false
local vosPttKey = nil

-- MP-04/5: dostep do stanu nagrywania dla gate'ow otwarcia ustawien/TTL
-- i host.paintMenu/paintTopbar; brak forward-lokala (limit 200 lokalnych
-- chunku Lua 5.1 po instrumentacji) — gate'i cytaja M.isVosRecording.
-- Setter nie jest potrzebny: stan plynie wylacznie przez
-- startVosRecording/finishVosRecording.
M.isVosRecording = function() return vosRecording end

local function vosTargets()
  local c = M.activeContact
  if not c then return {}, "solo" end
  if mcMode == "picked" and (c.bearer or "szept") == "szept" then
    local names = {}
    for name in pairs(mcPicked) do names[#names + 1] = name end
    table.sort(names)
    if #names > 0 then return names, #names > 1 and "multi" or "solo" end
  end
  return { c.name }, "solo"
end

-- drabinka 1.1.0: plan drabinki z aktualnych celow glosowych (1:1 z
-- vosLadderPlan + vosBudgetLines, arkszept_logic.js www@49ce0962): liczba
-- odbiorcow -> tier linii -> budzet -> cap nagrania (mikrofon:
-- voiceCapMs = min(twardy stop, cap najgorszego rungu); plik:
-- voiceFileCapMs = cap podlogi plikowej 12k). Solo-telepatia ma budzet
-- TELEPATHY_MAX_LINES (cap 15 460 ms). opusEligible = ktorykolwiek cel
-- ma caps 0x20 (bez bit5 Opus i tak nie przeszedlby pickera).
-- Czy ktorakolwiek cel ma caps 0x20 (bit5 = Opus); pusta lista celow
-- daje false.
local function findFirstOpusEligible(lg, names)
  for _, name in ipairs(names) do
    local rc = lg.findContactByName(name)
    local caps = rc and rc.machine and rc.machine.peerCaps or 0
    if math.floor(caps / 32) % 2 == 1 then return true end
  end
  return false
end

local function currentVosLadderPlan(source)
  local names, mode = vosTargets()
  local n = #names
  if n == 0 then return nil end
  local lines = vos.voiceTierLines(n)
  if n == 1 and M.activeContact
      and (M.activeContact.bearer or "szept") == "telepatia" then
    local lg = logic()
    local maxLines = lg and lg.TELEPATHY_MAX_LINES or 2
    lines = math.min(lines, maxLines)
  end
  local budget = wire.voiceBudgetBytes(lines)
  local eligible = false
  local lg = logic()
  if lg and type(lg.findContactByName) == "function" then
    eligible = findFirstOpusEligible(lg, names)
  end
  if source == "file" then
    return { capMs = vos.voiceFileCapMs(budget), budgetBytes = budget,
      opusEligible = eligible }
  end
  return { capMs = vos.voiceCapMs(budget, mode), budgetBytes = budget,
    opusEligible = eligible }
end

local function vosEntryError()
  local lg = logic()
  local left = lg and lg.vosCooldownLeft and lg.vosCooldownLeft() or 0
  if left > 0 then return "Wiadomość głosową można wysyłać co 120 s — odczekaj" end
  if not vosController then return "Nagrywanie głosowe nie jest dostępne" end
  if not M.activeContact then return "Wybierz kontakt przed nagraniem wiadomości głosowej" end
  return nil
end

-- MP-05/4: kanoniczny tooltip blokady czasowej 1:1 z normy (cdTxt
-- w norm-panel.js): sekundy zaokrąglone w górę, format m:ss.
function M.vosCooldownTip(leftMs)
  local ms = tonumber(leftMs) or 0
  if ms < 0 then ms = 0 end
  local sec = math.ceil(ms / 1000)
  return UI_TEXTS.VOS_COOLDOWN_PREFIX .. " "
    .. math.floor(sec / 60) .. ":" .. string.format("%02d", sec % 60)
end

-- MP-08/2: odliczanie cooldownu IoS na przycisku obrazu (norma: span
-- arkszept-img-cd z cdTxt w norm-panel.js). Ta sama regula co VoS:
-- ceil calkowitych sekund, split m:ss; wektory PARITY
-- textAndMedia/iosCooldown, pusty tekst przy <= 0 (MP-PARITY-064..077).
function M.iosCdText(leftMs)
  local ms = tonumber(leftMs) or 0
  if ms <= 0 then return "" end
  local sec = math.ceil(ms / 1000)
  return math.floor(sec / 60) .. ":" .. string.format("%02d", sec % 60)
end

function M.setVosController(controller)
  vosController = controller
  vosRecording = false
  vosPttKey = nil
  notify("vos")
end

function M.setVosReceiver(receiver)
  vosReceiver = receiver
end

function M.vosReplay(contact, entry)
  if not vosReceiver or not contact or not entry or not entry.voice then
    return nil, "Odtwarzanie wiadomości głosowej nie jest dostępne"
  end
  local status = vosReceiver:enqueue(contact, entry, true)
  return status ~= "invalid" and status ~= nil or nil, status
end

local function startVosRecording(options)
  local entryErr = vosEntryError()
  if entryErr then M.setStatus(entryErr); return nil, entryErr end
  options = options or {}
  local _, mode = vosTargets()
  local callbackErr = nil
  local session, err = vosController:startRecording({
    mode = mode, ptt = options.ptt == true, watchFocus = true,
    bind = options.bind or "F5", ladderPlan = currentVosLadderPlan("mic"),
  }, function(_, startErr)
    if not startErr then return end
    callbackErr = startErr
    vosRecording = false
    vosPttKey = nil
    M.setStatus(startErr.message or tostring(startErr))
    notify("vos")
  end)
  if callbackErr then return nil, callbackErr end
  if not session then
    M.setStatus(err and err.message or tostring(err or "Nie udało się rozpocząć nagrywania"))
    return nil, err
  end
  vosRecording = true
  -- MP-PARITY-099 (PARITY-v1 recordingStart.closeViews): pomyslny
  -- start zamyka widoki ttl, settings, sas i help — 1:1 z voiceRecordStart
  -- w panelu www (pin 22035f5d). Jedno miejsce dla kliki i bindu, bo oba
  -- przechodza przez te funkcje (MP-PARITY-098). Odmowa wyzej (entryErr)
  -- zostawia widoki nietkniete — negative w test_recording_start_views.
  closeTtlView()
  closeSettingsView()
  M.closeSasView()
  M.closeHelp()
  notify("vos")
  return true
end

local function finishVosRecording(reason)
  if not vosRecording or not vosController then return false end
  if vosController.starting then
    -- MP-05/1: norma finishVoice na vosStarting — cichy abort pending
    -- startu (PTT release/blur/Escape/zamkniecie); bez statusu, bez
    -- preview; spoznione potwierdzenie startu nie rodzi nagrania.
    vosRecording = false
    vosPttKey = nil
    vosController:cancel()
    notify("vos")
    return nil, "przerwane"
  end
  -- Flaga schodzi przed wywolaniem adaptera: blur/keyup i pozne zdarzenia
  -- natywne sa idempotentne takze przy synchronicznym callbacku.
  vosRecording = false
  local started, err = vosController:finishRecording(reason or "stop", function(_, finishErr)
    if finishErr then M.setStatus(finishErr.message or tostring(finishErr)) end
    notify("vos")
  end)
  if not started then
    M.setStatus(err and err.message or tostring(err or "Nie udało się zakończyć nagrywania"))
    notify("vos")
    return nil, err
  end
  notify("vos")
  return true
end

function M.vosToggleRecording()
  if vosRecording then return finishVosRecording("stop") end
  vosPttKey = nil
  return startVosRecording({ ptt = false })
end

function M.vosPttDown(key, repeated)
  if repeated or vosPttKey ~= nil or vosRecording then return false end
  local started, err = startVosRecording({ ptt = true, bind = key })
  if started then vosPttKey = key end
  return started, err
end

function M.vosPttUp(key)
  if vosPttKey ~= key then return false end
  vosPttKey = nil
  return finishVosRecording("keyup")
end

local function onWindowBlur()
  vosPttKey = nil
  if vosRecording then finishVosRecording("blur") end -- G3: blur stopuje nagrywanie
end
M.onWindowBlur = onWindowBlur

function M.vosProcessFile(path)
  local entryErr = vosEntryError()
  if entryErr then M.setStatus(entryErr); return nil, entryErr end
  if type(path) ~= "string" or path == "" then return nil, "Wybierz plik audio" end
  local _, mode = vosTargets()
  local started, err = vosController:processFile(path, mode, function(_, processErr)
    if processErr then M.setStatus(processErr.message or tostring(processErr)) end
    notify("vos")
  end, currentVosLadderPlan("file"))
  if not started then
    M.setStatus(err and err.message or tostring(err or "Nie udało się przetworzyć pliku"))
    return nil, err
  end
  notify("vos")
  return true
end

function M.cancelVosPreview()
  if not vosController or not vosController.preview then return false end
  local result = vosController:cancel()
  notify("vos")
  return result
end

function M.vosSetCaption(caption)
  if not vosController or not vosController.preview then return nil, "Brak podglądu VoS" end
  local result, err = vosController:setCaption(caption)
  if result then notify("vos") end
  return result, err
end

function M.vosPreviewPlay(codecId)
  if not vosController or not vosController.preview then return nil, "Brak podglądu VoS" end
  local result, err = vosController:playVariant(codecId, function(_, playErr)
    if playErr then M.setStatus(playErr.message or tostring(playErr)) end
    notify("vos")
  end)
  return result, err
end

function M.sendVosPreview()
  local entryErr = vosEntryError()
  if entryErr then M.setStatus(entryErr); return nil, entryErr end
  if not vosController.preview then return nil, "Brak podglądu VoS" end
  local names = vosTargets()
  local lg = logic()
  if not lg or not lg.sendVosPreview then return nil, "Wysyłka VoS nie jest dostępna" end
  local result = lg.sendVosPreview(M.activeContact, vosController, names, function()
    notify("vos")
  end)
  notify("vos")
  return result
end

-- U8d + MP-04/3: Escape zamyka dokładnie jedną najwyższą warstwę i
-- stopuje propagację (adaptacja D6: brak DOM; stopPropagation przez
-- adapter, gdy dostępny, a handler zwraca "handled" do keybinda).
-- Kolejność 1:1 z normą (www panel.js onDocKeydown, commit 22035f5d):
-- wierzch stosu, nie kolejność historyczna widoków; każda gałąź tylko
-- zamyka/anuluje — nigdy nie zatwierdza akcji. Zoom (MP-04/4) jest
-- wierzchołkiem stosu — www: zoomUrl przed emoji.
local function onRootKeydown(ev)
  -- G2: przytrzymany klawisz nie powtarza akcji. Uwaga: ev.repeat z
  -- guarda M4 (tekstowo) to slowo kluczowe Lua — kod czyta ev["repeat"].
  if ev["repeat"] then return end
  local escape = ev.key == "Escape"
  if not escape then return false end
  local function consume()
    if ev.stopPropagation then ev.stopPropagation() end
    return true
  end
  local c = M.activeContact
  if zoom.open then
    M.closeZoom()
    return consume()
  end
  if emojiOpen then
    emojiOpen = false
    emojiQuery = ""
    return consume()
  end
  if menuOpen then
    closeMenu()
    return consume()
  end
  if bearerMenuOpen then
    bearerMenuOpen = false
    return consume()
  end
  if pickerOpen then
    pickerOpen = false
    return consume()
  end
  if reactPickerFor or delConfirmEntry then
    -- warstwy wiadomości: picker reakcji / potwierdzenie usunięcia
    reactPickerFor = nil
    delConfirmEntry = nil
    if c then renderHistory(c) end
    return consume()
  end
  if inlineGuardShown then
    -- F6/E3: guard widoczny -> Escape działa jak Wróć
    M.removeInlineGuard()
    return consume()
  end
  if iosController and iosController.encoding then
    iosController:cancel("user")
    M.setStatus("Przetwarzanie obrazu przerwane")
    notify("ios")
    return consume()
  end
  if vosController and vosController.processingFile then
    -- dekodowanie pliku w locie: abort + kanoniczny status (1:1 voiceAbort);
    -- voiceAbort czyści też stan nagrywania (jeden abort czyści oba).
    vosRecording = false; vosPttKey = nil
    vosController:cancel()
    M.setStatus("Przetwarzanie pliku audio przerwane")
    notify("vos")
    return consume()
  end
  if iosController and iosController.preview then
    M.cancelIosPreview()
    return consume()
  end
  if vosController and (vosController.preview or vosRecording
      or vosController.preparing) then
    if vosController.starting then
      -- MP-05/1: pending start (1:1 www onDocKeydown -> finishVoiceFromUi
      -- przy voicePending): cichy abort, bez komunikatu o przerwaniu.
      vosRecording = false
      vosPttKey = nil
      vosController:cancel()
      notify("vos")
      return consume()
    end
    if not vosRecording and vosController.preparing then
      -- kończenie nagrania w locie (encode): dokończenie nie jest
      -- przerywane — 1:1 z finishVoice na vosStopping zwracającym
      -- obietnicę zamykania; klawisz konsumowany, stan nietknięty.
      return consume()
    end
    -- nagrywanie lub podgląd: abort (1:1 z voiceAbort); status tylko
    -- dla nagrywania (norma: wasRecording -> "Nagrywanie przerwane").
    local wasRecording = vosRecording
    vosRecording = false
    vosPttKey = nil
    vosController:cancel()
    if wasRecording then M.setStatus("Nagrywanie przerwane") end
    notify("vos")
    return consume()
  end
  if sasViewOpen then
    M.closeSasView()
    return consume()
  end
  if helpOpen then
    M.closeHelp()
    return consume()
  end
  if ttlMenuOpen then
    closeTtlView()
    return consume()
  end
  if settingsOpen then
    closeSettingsView()
    return consume()
  end
  if inlineMode == "add" or inlineMode == "edit" then
    -- F6/E3 (dg 2227 / www 1773/1823): brudno -> guard zamiast zamykania;
    -- czysto -> cancelInline.
    if M.inlineDirty() then
      M.showInlineGuard(function() end)
    else
      M.cancelInline()
    end
    return consume()
  end
  return false
end

-- MP-04/3: zamknięcie okna panelu (host M.close) przechodzi przez model.
-- Brudna forma blokuje zamknięcie (guard z odłożoną próbą — po zapisie/
-- odrzuceniu warstwa hosta zużywa guardAction i zamyka ponownie).
-- Dekodowanie pliku przerywane, nagrywanie domyka się do podglądu
-- (jak blur), podglądy IoS/VoS zostają zachowane (stan produktu),
-- warstwy ulotne są zamykane. Zwraca true, gdy zamknięcie może iść dalej.
function M.windowCloseOrder(afterBlocked)
  if inlineMode == "add" or inlineMode == "edit" then
    if M.inlineDirty() then
      M.showInlineGuard(afterBlocked or function() end)
      return false
    end
    M.cancelInline()
  end
  if vosController then
    if vosController.processingFile then
      vosController:cancel()
      notify("vos")
    elseif vosRecording then
      finishVosRecording("close")
    end
  end
  closeMenu()
  bearerMenuOpen = false
  pickerOpen = false
  emojiOpen = false
  emojiQuery = ""
  ttlMenuOpen = false
  M.closeHelp()
  closeSettingsView()
  sasViewOpen = false
  imgPathOpen = false
  imgPathText = ""
  reactPickerFor = nil
  delConfirmEntry = nil
  M.closeZoom()
  return true
end

-- mysz zawsze przelacznikiem; tryb PTT (przytrzymaj) tylko z bindu.
-- F4/D4: prawdziwy toggle (dg voiceBindToggle / www 4062-4074): nagrywa
-- albo konczy — ta sama bramka co kontrolka mikrofonu (vosToggleRecording).
local function voiceBindToggle()
  return M.vosToggleRecording()
end
M.voiceBindToggle = voiceBindToggle

VOICE_BIND_HELP = "Klawisz szybkiego nagrywania wiadomości głosowej"
local VOICE_PTT_LABEL = "PTT (przytrzymaj)"
local VOICE_SECTION = "Wiadomości głosowe"
local VOICE_MSG_NOUN = "wiadomość głosowa"
AUTOPLAY_TIP_PREFIX = "Automatyczne odtwarzanie wiadomości głosowych od "
M.VOICE_BIND_HELP = VOICE_BIND_HELP
M.VOICE_PTT_LABEL = VOICE_PTT_LABEL
M.AUTOPLAY_TIP_PREFIX = AUTOPLAY_TIP_PREFIX

-- adapter nasluchow (mudlet-web): podmieniany na eventy Mudleta
local function connect(ev, fn) end
connect("blur", onWindowBlur)
-- F4/D5: Mudlet nie dostarcza zdarzen keyup ani stanu zwyklego klawisza —
-- puszczenie PTT wykrywa natywny watchdog ciszy/auto-powtorzen +
-- holdingModifiers (host.lua), ktory domyka nagrywanie przez vosPttUp.
M.onRootKeydown = onRootKeydown

-- F8/C1: klik w tlo (PARITY-v1 layers/outsideClick). Natywnie brak
-- DOM: brak zdarzenia do preventDefault/stopPropagation (MP-PARITY-119/
-- 120, wer §169) i brak etykiety tla (wer §181 G–I). Model przyjmuje
-- jedynie decyzje domkniecia: warstwy tranzytne 1:1 ze zbiorem
-- closeTransientLayers — zoom, emoji, menu, menu nosnika, picker Do:,
-- picker reakcji, potwierdzenie kasowania wpisu, guard formularza,
-- tryb confirmDelete — zawsze bez wywolywania akcji. Guard zamyka sie
-- z porzuceniem odlozonej akcji, forma i jej szkic zostaja (dirtyGuard
-- close-and-preserve-draft); confirmDelete cofa tryb bez usuwania
-- kontaktu (contactDeleteConfirmation close-and-preserve-contact).
-- Widoki pelne (settings, ttl, help, sas), forma add/edit, wiersz
-- sciezki obrazu i nagrywanie NIE sa tranzytowe — nietknięte.
-- Zwrot: wskazowka przemalowania dla hosta, NIE konsumpcja zdarzenia.
function M.onOutsideClick()
  local closed = false
  local c = M.activeContact
  if zoom.open then
    M.closeZoom()
    closed = true
  end
  if emojiOpen then
    emojiOpen = false
    emojiQuery = ""
    closed = true
  end
  if menuOpen then
    closeMenu()
    closed = true
  end
  if bearerMenuOpen then
    bearerMenuOpen = false
    closed = true
  end
  if pickerOpen then
    pickerOpen = false
    closed = true
  end
  if reactPickerFor ~= nil or delConfirmEntry ~= nil then
    reactPickerFor = nil
    delConfirmEntry = nil
    if c then renderHistory(c) end
    closed = true
  end
  if inlineGuardShown then
    M.removeInlineGuard()
    closed = true
  end
  if inlineMode == "confirmDelete" then
    M.cancelInline()
    closed = true
  end
  return closed
end

-- autoGrow: 4 sciezki — input, obie sciezki sendText, emoji (multicast
-- jedzie przez sendText; insertEmoji w sekcji emoji — 1 wywolanie)
local function onComposerInput()
  textarea.text = composerText or ""
  autoGrowTextarea()
end

local sendMulticast -- forward: definicja ponizej (sendText ja wywoluje)

local function sendText()
  -- MP-04/1 (UI-MUDLET#native-composer, ZASADY-TRANSPORTU §7): szkic
  -- jest czyszczony dopiero po zaakceptowanej wysylce. Odmowa (ok=false),
  -- wyjatek, wynik czesciowy i brak werdyktu zachowuja tekst; wyjatek
  -- propaguje, ale pole zostaje nietkniete, bo czyszczenie nastepuje
  -- wylacznie po ok=true. Drugi zwrot: accepted (kontrakt hosta).
  autoGrowTextarea()
  local out = textarea.text
  local lg = logic()
  local c = M.activeContact
  local accepted = false
  -- U3 (UI-v3 pkt 7.2): jawny wybor "Wybrani" przy nosniku szept =
  -- multicast szeregowy; telepatia zawsze 1:1 (picker zablokowany)
  if lg and lg.sendMulticast and c and mcMode == "picked"
      and (c.bearer or "szept") == "szept" then
    local res = sendMulticast(out)
    accepted = res ~= nil and res.ok == true
  elseif lg and lg.sendText and c then
    -- M5a: wysylka przez logike (A1 — pendingSends pod "nazwa:msgId",
    -- echa kontrolne/wiadomosci rozstrzyga handleEcho)
    local res = lg.sendText(c, out)
    accepted = res ~= nil and res.ok == true
  end
  if accepted then
    textarea.text = ""
    -- po wyslaniu/czyszczeniu pole wraca do 1 linii
    autoGrowTextarea()
  end
  return out, accepted
end
M.onComposerInput = onComposerInput
M.sendText = sendText

-- U3: wysylka multicastu z kompozera — cele z pickera, jeden dymek u
-- hosta, nogi szeregowo w logice (M6a).
function sendMulticast(text) -- forward z sendText (deklaracja wyzej)
  local lg = logic()
  local c = M.activeContact
  if not lg or not lg.sendMulticast or not c then return end
  local names = {}
  for name in pairs(mcPicked) do names[#names + 1] = name end
  table.sort(names)
  local res = lg.sendMulticast(c, text, names)
  -- 1d: reczna wysylka nie zamyka pickera ani nie kasuje zaznaczenia;
  -- czyszczenie pola wykonuje sendText po werdykcie ok
  return res
end
M.sendMulticast = sendMulticast

-- =================== Przelaczniki SAS z przerysowaniem ===================

local function openSasView(c)
  sasViewOpen = true
  renderHistory(c or M.activeContact)
  renderBanner(c or M.activeContact)
end

local function closeSasView()
  sasViewOpen = false
  renderHistory(M.activeContact)
  applyScrollForActive()
  renderBanner(M.activeContact)
end
M.openSasView = openSasView
M.closeSasView = closeSasView

-- dg onShieldClick (index.ts:3874-3898): tarcza dziala jak przelacznik
-- widoku SAS (B4); w stanach bez parowania/szyfrowania daje status
-- z wyjasnieniem zamiast otwierac widok.
local function onShieldClick(c)
  c = c or M.activeContact
  if not c or not c.machine then return end
  -- F6/E3 (dg 3850 / www 1247): widok SAS nad brudna forma = guard.
  if M.guardDirtyForm(function() onShieldClick(c) end) then return end
  if sasViewOpen then closeSasView() return end
  local m = c.machine
  local paired = m.state == "sparowany" and logic() ~= nil
    and logic().sessionActive(m.session)
  if paired and c.encryptOut == false then
    M.setStatus("Szyfrowanie wyłączone — wiadomości wychodzą jawnie")
    return
  end
  if not paired then
    M.setStatus("Ta rozmowa nie jest jeszcze szyfrowana — kliknij Sparuj")
    return
  end
  settingsOpen = false
  openSasView(c)
end
M.onShieldClick = onShieldClick

-- --- Dispatcher zdarzen historii (kliki z data-event wpisow) ---
-- F9: msg-reveal (placeholder czasowy); F10: msg-del / del-local /
-- del-remote / del-cancel (inline potwierdzenie usuwania).
local function onHistoryEvent(c, event, idx, arg)
  local h = c and c.history and c.history[tonumber(idx) or 0] or nil
  local lg = logic()
  if event == "msg-reveal" and h then
    if lg and lg.revealTimed then lg.revealTimed(c, h) end
    renderHistory(c)
  elseif event == "msg-del" and h then
    delConfirmEntry = h
    renderHistory(c)
  elseif event == "del-cancel" then
    delConfirmEntry = nil
    renderHistory(c)
  elseif event == "del-local" and h then
    delConfirmEntry = nil
    if lg and lg.removeEntry then lg.removeEntry(c, h) end
    renderHistory(c)
  elseif event == "del-remote" and h then
    delConfirmEntry = nil
    if lg and lg.doDeleteRemote then lg.doDeleteRemote(c, h) end
    renderHistory(c)
  elseif event == "mc-toggle" and h then
    h.mcExpanded = not h.mcExpanded
    renderHistory(c)
  elseif event == "react-toggle" and h then
    -- U6c: ten sam wpis zamyka picker, inny przenosi
    reactPickerFor = reactPickerFor ~= h and h or nil
    renderHistory(c)
  elseif event == "react-pick" and h then
    reactPickerFor = nil
    if lg and lg.sendReaction then
      lg.sendReaction(c, h, tonumber(arg and arg.emoji) or 0)
    end
    renderHistory(c)
  elseif event == "del-all" and h then
    -- C2: zdalne kasowanie per noga, szeregowo w logice
    delConfirmEntry = nil
    if lg and lg.mcDeleteAll then lg.mcDeleteAll(c, h) end
    renderHistory(c)
  end
end
M.onHistoryEvent = onHistoryEvent

-- F9 sweep (wiring co 1 s): przerysowanie po cichym usunieciu wygaslych
function M.renderActiveHistory()
  renderContactList()
  if M.activeContact then renderHistory(M.activeContact) end
end

-- =================== M10b: kontrakt widoku dla hosta desktopowego ===================
-- Model pozostaje wlascicielem stanu (1:1 z rp); host natywny (host.lua)
-- jest glucha powierzchnia: czyta viewState + dane kontaktow, klikania
-- kieruje do M.onAction / M.onComposerEvent / M.onHistoryEvent /
-- M.onMenuAction. Zero HTML po stronie hosta.

-- Pelny obraz otwartych warstw (rp: te same flagi steruja gauntletem
-- renderHistory). Host maluje overlay wg priorytetu jak model.
-- 4.0.13 (rp contactPreview, index.ts:3073-3079): podglad ostatniego
-- wpisu w wierszu listy; TTL maskuje tresc ("znikająca wiadomość").
function M.contactPreview(c)
  local last = c and c.history and c.history[#c.history] or nil
  if not last then return "—" end
  if last.ttlSec then return "znikająca wiadomość" end
  if not last.text then return "• • •" end
  return (tostring(last.text):gsub("\n.*$", ""))
end

-- B2 (rp historyModalOpen/renderNewBelow, index.ts:3780-3788/3644-3649):
-- modale podmieniaja strefe historii — wiadomosc przychodzaca pod
-- modalem liczy sie do "nowe ponizej", bo user jej nie widzi.
function M.historyModalOpen()
  return settingsOpen or helpOpen or ttlMenuOpen or sasViewOpen
    or inlineMode ~= nil or false
end

-- Rozmowa "widoczna" (odpowiednik wasAtBottom z rp): aktywna + panel
-- otwarty + zaden modal + rzeczywisty dol minikonsoli. Wiring/inner uzywaja
-- do bramkowania licznika nieprzeczytanych (rp appendHistory,
-- index.ts:3734-3753).
function M.isConversationVisible(c)
  if not c or M.activeContact ~= c then return false end
  if not (panel and panel.isOpen and panel.isOpen()) then return false end
  if M.historyModalOpen() then return false end
  return not (historyAdapter and historyAdapter.isAtBottom)
    or historyAdapter.isAtBottom(c) == true
end

-- Klik chipa "nowe ponizej" (rp index.ts:8132-8136): natywny adapter
-- przewija minikonsole na dol, a potem repaint zachowuje ten stan.
function M.markRead(c)
  if c and historyAdapter and historyAdapter.scrollToBottom then
    historyAdapter.scrollToBottom(c)
  end
  if c then c.unseenCount = 0 end
end

function M.viewState()
  return {
    menuOpen = menuOpen,
    settingsOpen = settingsOpen,
    ttlMenuOpen = ttlMenuOpen,
    sasViewOpen = sasViewOpen,
    helpOpen = helpOpen,
    inlineMode = inlineMode,
    bearerMenuOpen = bearerMenuOpen,
    pickerOpen = pickerOpen,
    emojiOpen = emojiOpen,
    imgPathOpen = imgPathOpen,
    iosPreparing = iosController and iosController.status == "processing" or false,
    iosStatus = iosController and iosController.status or nil,
    iosEncoding = iosController and iosController.encoding or false,
    iosGrayRecalc = iosController and iosController.grayRecalc or false,
    iosPreview = iosController and iosController.preview or nil,
    reactPickerFor = reactPickerFor,
    delConfirmEntry = delConfirmEntry,
    mcMode = mcMode,
    mcPicked = mcPicked,
    mcAutoNote = mcAutoNote,
    vosRecording = vosRecording,
    vosPreparing = vosController and vosController.preparing == true or false,
    vosStarting = vosController and vosController.starting == true or false,
    vosPreview = vosController and vosController.preview or nil,
    vosPttActive = vosPttKey ~= nil,
    vosCooldownLeft = (function()
      local lg = logic()
      return lg and lg.vosCooldownLeft and lg.vosCooldownLeft() or 0
    end)(),
    iosCooldownLeft = (function()
      local lg = logic()
      return lg and lg.iosCooldownLeft and lg.iosCooldownLeft() or 0
    end)(),
  }
end

-- Publiczne przełączniki warstw (dotychczas lokalne handlery klikniec
-- HTML; host natywny wywoluje je z callbackow labeli).
function M.toggleMenu() onMenuBtn() end
M.openSettingsView = openSettingsView
M.closeSettingsView = closeSettingsView
-- F6/E3: przełaczenie trybu formy z brudnym stanem = guard z odlozonym
-- przełaczeniem (rekurencja przez akcje, jak dg 5338-5342); czysto ->
-- normalnie, swieza forma zaczyna od pustych wartosci.
function M.setInlineMode(mode)
  if M.guardDirtyForm(function() M.setInlineMode(mode) end) then return end
  inlineMode = mode
  inlineValues = nil
end

-- F6 (dg 5333-5335): cancel czyści guard; akcja odlozona zostaje — zuzywa
-- ja warstwa hosta (Zapisz: submit juz zamknal forme, akcje trzeba
-- wykonac), a removeInlineGuard kasuje ja wprost (Wróć).
function M.cancelInline()
  inlineMode = nil
  inlineGuardShown = false
end

-- --- Formularze kontaktu 1:1 z rp (index.ts buildAddInline /
-- buildEditInline / confirmAddContact / confirmEditContact /
-- confirmDeleteContact). W porcie dotychczas byly martwe stubby
-- (sam input "Imie", zero zapisu) — tu pelna walidacja i zapis.
local NAME_RE = "^[A-Za-z]+$"
M.NAME_RE = NAME_RE

local function trimEdges(s)
  return (tostring(s or ""):gsub("^%s+", ""):gsub("%s+$", ""))
end

local function normalizeName(s)
  local lower = string.lower(s)
  return string.upper(string.sub(lower, 1, 1)) .. string.sub(lower, 2)
end
M.normalizeName = normalizeName

-- rp validateFormFields: brakujace pola i niepoprawne znaki; zwrot
-- (ok, errMsg) zamiast DOM errEl. Teksty bledow 1:1.
function M.validateContactFields(fields)
  local missing, invalid = {}, {}
  for _, f in ipairs(fields) do
    if f.value == "" then
      missing[#missing + 1] = f.label
    elseif not string.match(f.value, NAME_RE) then
      invalid[#invalid + 1] = f.label
    end
  end
  if #missing == 0 and #invalid == 0 then return true, nil end
  local parts = {}
  if #missing > 0 then parts[#parts + 1] = "Uzupełnij: " .. table.concat(missing, ", ") end
  for _, l in ipairs(invalid) do
    -- Imię wprost: brzmienie katalogowe F1 znak w znak (www panel.js:1676;
    -- runtime identyczny z konkatenacją etykieta + przyrostek).
    parts[#parts + 1] = (l == "Imię"
        and "Imię: tylko litery, bez polskich znaków i spacji (a–z)")
      or (l .. ": tylko litery, bez polskich znaków i spacji (a–z)")
  end
  return false, table.concat(parts, "; ")
end

-- rp confirmAddContact: trzy formy wymagane; istniejacy kontakt =
-- przelaczenie zamiast duplikatu.
function M.submitAddForm(rawName, rawGenitive, rawDative)
  local name = trimEdges(rawName)
  local genitive = trimEdges(rawGenitive)
  local dative = trimEdges(rawDative)
  local ok, err = M.validateContactFields({
    { label = "Imię", value = name },
    { label = "Dopełniacz", value = genitive },
    { label = "Celownik", value = dative },
  })
  if not ok then return false, err end
  local normName = normalizeName(name)
  local lg = logic()
  local existing = lg and lg.findContactCi and lg.findContactCi(normName) or nil
  if not existing then
    for _, k in ipairs(M.contacts) do
      if k.name == normName then existing = k break end
    end
  end
  if existing then
    M.cancelInline()
    M.switchTo(existing.name)
    M.setStatus("Kontakt już jest na liście — przełączono na niego")
    return true, nil
  end
  local okW, wiring = pcall(require, "arkszept.wiring")
  if not (okW and wiring and wiring.addContact) then
    return false, "Wewnętrzny błąd: moduł kontaktów niedostępny"
  end
  local c = wiring.addContact(normName, string.lower(genitive),
    string.lower(dative))
  M.cancelInline()
  M.switchTo(c.name)
  M.setStatus("")
  return true, nil
end

-- rp confirmEditContact: tylko dopelniacz + celownik (mianownik
-- read-only — maszyna v2 snapshotowana pod nazwa).
function M.submitEditForm(c, rawGenitive, rawDative)
  if not c then return false, "Brak aktywnego kontaktu" end
  local genitive = trimEdges(rawGenitive)
  local dative = trimEdges(rawDative)
  local ok, err = M.validateContactFields({
    { label = "Dopełniacz", value = genitive },
    { label = "Celownik", value = dative },
  })
  if not ok then return false, err end
  c.genitive = string.lower(genitive)
  c.dative = string.lower(dative)
  local okS, storage = pcall(require, "arkszept.storage")
  if okS and storage and storage.saveContacts then
    storage.saveContacts(M.contacts)
  end
  M.cancelInline()
  M.setStatus("Zapisano formy kontaktu dla " .. c.name)
  return true, nil
end

-- rp confirmDeleteContact: snapshot maszyny + rekord + przelaczenie
-- na pierwszy z pozostalych; realizacja w wiring (wlasciciel listy).
function M.deleteActiveContact()
  local c = M.activeContact
  if not c then return end
  local okW, wiring = pcall(require, "arkszept.wiring")
  if okW and wiring and wiring.deleteContact then
    wiring.deleteContact(c.name)
  end
end

-- Rejestry dla hosta (rp: te same zbiory steruja menu i presetami).
M.MENU_ITEMS = MENU_ITEMS
M.MENU_CONFIRM_TEXT = MENU_CONFIRM_TEXT
M.SAS_CONFIRM = SAS_CONFIRM
M.TTL_LABELS = TTL_LABELS

attachFooter()

return M
