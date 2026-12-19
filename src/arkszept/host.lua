-- arkszept/host.lua — fizyczny binding panelu desktop (M10b).
--
-- Model (ui.lua) jest wlascicielem stanu i zachowan 1:1 z rp; host jest
-- glucha powierzchnia natywna: czyta ui.viewState() + dane kontaktow,
-- klikniecia kieruje do zamknietego zbioru handlerow modelu
-- (onAction / onComposerEvent / onHistoryEvent / toggle* / submit*Form).
-- Zero HTML po stronie hosta.
--
-- Realizacja UI-D1..D12 z docs/UI-MUDLET.md:
-- - okno natywne (openUserWindow + moveWindow/resizeWindow; surowy
--   odpowiednik Geyser.UserWindow, zgodny z Mudlet 5.0.1),
-- - rozmiar startowy 45% szer. glownego okna, clamp 350-700 (UI-D1),
-- - historia w minikonsoli, re-render ostatnich 200 wpisow (UI-D6),
-- - tooltipy natywne (UI-D7), ikony PNG z paczki (UI-D9) z fallbackiem
--   unicode, gdy pliki niedostepne (mudlet-web/brak ekstrakcji),
-- - modale = overlay w oknie panelu (UI-D12),
-- - leniwe tworzenie widgetow: ZERO wywolan API widgetow przed
--   pierwszym otwarciem panelu (bramka: test_host).
--
-- Prefs (loadPrefs/savePrefs): host instaluje globalne funkcje, ktorych
-- model oczekuje (dotychczas NIGDZIE nie zdefiniowane — autoplay/PTT/
-- emoji-recent byly niemozliwe do utrwalenia). Plik per profil:
-- <getMudletHomeDir()>/arkszept/prefs.lua przez table.save/table.load
-- (ten sam kontrakt co storage.lua).

local okU, ui = pcall(require, "arkszept.ui")
if not okU then
  return { _error = "arkszept.host: brak arkszept.ui" }
end

-- Fala 3: zamrożone brzmienia notek IoS (IOS_TEXTS = ios_state.js 1:1).
local okIosPrev, iosPreviewModule = pcall(require, "arkszept.ios_preview")
local IOS_TEXTS = okIosPrev and iosPreviewModule.IOS_TEXTS or {}

local M = {}

-- F1: brzmienia kanoniczne tooltipow gripu zmiany rozmiaru (www
-- arkszept_panel.js:4672-4673) — znak w znak z katalogiem 332. Port
-- uzywa okna natywnego Mudleta (brak gripu HTML); stałe trzymaja
-- brzmienia na wypadek wlasnej powierzchni zmiany rozmiaru.
local GRIP_TIP_RESIZE = "Zmień rozmiar"
local GRIP_TIP_RESIZE_WINDOW = "Zmień rozmiar okna"

-- =================== Prefs (globalne loadPrefs/savePrefs) ===================

local PREFS_FILE = "prefs.lua"

local function prefsPath()
  local base = getMudletHomeDir and getMudletHomeDir() or "."
  return base .. "/arkszept/" .. PREFS_FILE
end

local function prefsReadAll()
  local f = io.open(prefsPath(), "rb")
  if not f then return {} end
  f:close()
  local data = {}
  local ok = pcall(table.load, prefsPath(), data)
  if not ok then return {} end
  return data
end

local function prefsWriteAll(data)
  if lfs and lfs.mkdir then
    pcall(lfs.mkdir, (getMudletHomeDir and getMudletHomeDir() or ".")
      .. "/arkszept")
  end
  return pcall(table.save, prefsPath(), data) == true
    or pcall(table.save, prefsPath(), data) ~= false
end

local function installPrefs()
  if type(_G.loadPrefs) ~= "function" then
    _G.loadPrefs = function(key) return prefsReadAll()[key] end
  end
  if type(_G.savePrefs) ~= "function" then
    _G.savePrefs = function(key, value)
      local data = prefsReadAll()
      data[key] = value
      return prefsWriteAll(data)
    end
  end
end

-- =================== Ikony (UI-D9) + fallback unicode ===================

-- Glify awaryjne (kolejnosc i nazwy = ARKSZEPT_ICONS w ui.lua).
local GLYPHS = {
  ["lock-open"] = "🔓", ["lock-closed"] = "🔒", ["lock-slashed"] = "⦸",
  ["shield-exclaim"] = "🛡!", ["shield-check"] = "🛡✓",
  ["plus"] = "+", ["dots"] = "⋮", ["arrow-back"] = "←",
  ["check"] = "✓", ["clock"] = "⏱", ["star"] = "★",
  ["telepathy"] = "≋", ["mic"] = "🎙", ["image"] = "🖼",
  ["gear"] = "⚙", ["file"] = "📄", ["help"] = "?",
  ["speaker"] = "🔊", ["speaker-off"] = "🔇", ["smile"] = "☺",
}

local iconBaseCache = nil

-- Katalog ikon po ekstrakcji .mpackage: Mudlet rozpakowuje pakiet do
-- katalogu profilu; sprawdzamy obie znane lokalizacje (ostatnia miala
-- byc potwierdzona smoke'em AppImage — fallback unicode pokrywa reszte).
local function iconBase()
  if iconBaseCache ~= nil then return iconBaseCache or nil end
  local home = getMudletHomeDir and getMudletHomeDir() or "."
  local candidates = {
    home .. "/arkadia_mudlet_arkszept/icons/",
    home .. "/icons/",
  }
  for _, dir in ipairs(candidates) do
    local probe = io.open(dir .. "dots-dim-16.png", "rb")
    if probe then
      probe:close()
      iconBaseCache = dir
      return dir
    end
  end
  iconBaseCache = false
  return nil
end

-- Sciezka PNG ikony albo nil (fallback na glif).
local function iconPath(name, variant, size)
  local base = iconBase()
  if not base then return nil end
  local p = base .. name .. "-" .. (variant or "dim") .. "-"
    .. tostring(size or 16) .. ".png"
  local f = io.open(p, "rb")
  if not f then return nil end
  f:close()
  return p
end
M._iconPath = iconPath

local function glyph(name) return GLYPHS[name] or "?" end
M._glyph = glyph

-- testy/diagnostyka: ponowna detekcja katalogu ikon
function M._resetIconCache() iconBaseCache = nil end

-- =================== Tokeny / QSS ===================

local TOK = ui.ARKSZEPT_TOKENS

-- MP-04/2 (MP-PARITY-057/139): kanoniczny tooltip overcapu — ten sam
-- string co w logice (powod odmowy) i w liczniku modelu.
-- MP-08/2: zrodlem kanonicznym jest rejestr modelu (M.canonicalStrings,
-- MP-PARITY-140..141 — jedno brzmienie w jednym miejscu); stala ponizej
-- to wylacznie fallback przy rejestrze bez klucza (straz typu).
local TELEPATHY_TOOLTIP_FALLBACK =
  "Za długie na telepatię — skróć albo przełącz nośnik na szept"

local function telepathyTooltip()
  local cs = ui.canonicalStrings and ui.canonicalStrings() or nil
  return tostring((cs and cs.telepathyOvercapTooltip)
    or TELEPATHY_TOOLTIP_FALLBACK)
end

local function qssLabel(fg, bg, extra)
  return "QLabel{ color: " .. fg .. "; background-color: " .. bg .. ";"
    .. " border: none; " .. (extra or "") .. " }"
end

local function hoverColor()
  -- MP-08/2: token hoveru z kontraktu wizualnego modelu (MP-PARITY-135);
  -- fallback kanoniczny przy deskryptorze bez tokena (straz typu).
  local vc = ui.visualContract and ui.visualContract() or nil
  local tok = vc and vc.contactHoverToken or "surface-2"
  local key = string.gsub(tostring(tok), "%-", "")
  return TOK[key] or TOK.surface2
end

local function qssButton(fg, bg)
  return "QLabel{ color: " .. fg .. "; background-color: " .. bg .. ";"
    .. " border: none; padding: 2px 6px; }"
    .. "QLabel:hover{ background-color: " .. hoverColor() .. "; }"
end

-- decho: fg[:bg] jako "r,g,b[:r,g,b]"
local function rgb(hex)
  return string.format("%d,%d,%d",
    tonumber(string.sub(hex, 2, 3), 16),
    tonumber(string.sub(hex, 4, 5), 16),
    tonumber(string.sub(hex, 6, 7), 16))
end

-- U1 flat-row: skladowe koloru 0-255 dla setBackgroundColor
-- (rgb() daje string decha, nie liczby)
local function rgbNums(hex)
  return tonumber(string.sub(hex, 2, 3), 16),
    tonumber(string.sub(hex, 4, 5), 16),
    tonumber(string.sub(hex, 6, 7), 16)
end

-- =================== Stan hosta ===================

local WIN = "arkszeptPanel"
local attached = false
local winCreated = false
local winW, winH = 0, 0
local winX, winY = 0, 0 -- MP-06/4 G-J: ostatnia pozycja zadana moveWindow
local filterText = ""   -- UI-D2: filtr listy (alias /arkszept szukaj)
local pendingConfirm = nil -- akcja menu czekajaca na Tak/Nie (host-side)
local formMirror = {}   -- mirror pol formularza (brak getCommandLine na <4.15)
local imgPreviewPath = nil
-- F4/D2-D5: natywny bind glosowy. voiceBindKeyId — zarejestrowany tempKey
-- bindu; voiceBindCaptureIds — wachlarz capture; pttWatch* — watchdog PTT.
local voiceBindKeyId = nil
local voiceBindCaptureIds = nil
local pttWatchId = nil
local pttWatchCode = nil
local pttLastPress = nil
-- MP-06/3 G-B: czas ostatniego zdarzenia bindu (debounce auto-powtorzen).
local voiceBindLastEvent = nil
-- MP-06/3 G-D (rp www panel.js:4293-4297): klawisze zastrzezone dla
-- interfejsu — niedozwolone jako bind glosowy. Meta/AltGraph brak:
-- wachlarz capture sklada sumy wylacznie z ctrl/alt/shift, wiec eventy
-- z bitami Meta/GroupSwitch nie dopasowuja zadnego slotu (polityka
-- osiagana strukturalnie, jak lekcje R).
local VOICE_CAPTURE_RESERVED = {
  Tab = true, Enter = true, NumpadEnter = true, Space = true,
}
local vosRecordingSince = nil
local vosTimerActive = false
local vosCaptionPreview = nil
local iosCaptionPreview = nil

-- Rejestr zarzadzanych widgetow (reuse slotow: Mudlet nie ma deleteLabel).
local created = {}  -- name -> true
local zoneNames = {} -- zone -> {name,...}

local function track(zone, name)
  created[name] = true
  zoneNames[zone] = zoneNames[zone] or {}
  zoneNames[zone][name] = true
end

local function hideZone(zone)
  for name in pairs(zoneNames[zone] or {}) do
    if created[name] then hideWindow(name) end
  end
end

local function ensureLabel(zone, name, x, y, w, h, text, css)
  if not created[name] then
    createLabel(WIN, name, x, y, w, h, 1)
    created[name] = true
  else
    moveWindow(name, x, y)
    resizeWindow(name, w, h)
  end
  track(zone, name)
  if css then setLabelStyleSheet(name, css) end
  if text ~= nil then echo(name, text) end
  showWindow(name)
  return name
end

local function ensureConsole(zone, name, x, y, w, h)
  if not created[name] then
    createMiniConsole(WIN, name, x, y, w, h)
    created[name] = true
  else
    moveWindow(name, x, y)
    resizeWindow(name, w, h)
  end
  track(zone, name)
  showWindow(name)
  return name
end

local function ensureCmdLine(zone, name, x, y, w, h, css)
  if not created[name] then
    createCommandLine(WIN, name, x, y, w, h)
    created[name] = true
  else
    moveWindow(name, x, y)
    resizeWindow(name, w, h)
  end
  track(zone, name)
  if css then setCmdLineStyleSheet(name, css) end
  showWindow(name)
  return name
end

-- Ikona na labelu: PNG gdy dostepny, inaczej glif unicode.
local function paintIcon(name, icon, variant, size, cssFallback)
  local p = iconPath(icon, variant, size or 16)
  if p then
    setBackgroundImage(name, p)
  else
    echo(name, glyph(icon))
    if cssFallback then setLabelStyleSheet(name, cssFallback) end
  end
end

-- =================== Layout ===================

local TOP_H = 30
local BAN_H = 26
local COMPOSER_H = 32
local VOS_BAR_H = 30
local VOS_PREVIEW_H = 68
local IOS_PREVIEW_H = 180
local STATUS_H = 18
local ROW_H = 34

-- U1 flat-row (UI-D9): typografia historii i kalibracja paddingu.
local HIST_FONT = "DejaVu Sans Mono"
local HIST_FONT_SIZE = 12
-- Szerokosc znaku celowo ZAWYZONA (~0.625em) wzgledem realnego
-- advance DejaVu (~0.602em): zawyzanie zawsze skraca padding (bezpieczny
-- brak zawijania pustej doklejki), kosztem waskiego paska tla konsoli
-- po prawej. Wpisy dluzsze niz konsola zawijaja sie naturalnie.
local HIST_CHAR_W = HIST_FONT_SIZE * 0.625

-- MP-06/4 G-J: viewport okna glownego z jednym punktem odczytu
-- (computeSize, ensureWindow i clamp biora ten sam rozmiar; degenerate
-- odczyt 0 zostaje z fallbackiem 1000x700 jak w normie rp).
local function viewportSize()
  local mw, mh = 1000, 700
  if getMainWindowSize then
    local a, b = getMainWindowSize()
    if type(a) == "number" and a > 0 then mw, mh = a, b end
  end
  return mw, mh
end

-- MP-06/4 G-J: geometria okna 1:1 z normy W29 (rp panel.js L709-777).
-- Klucz wg konwencji arkszept.*; clamp jedna bramka dla restore, resize
-- i persist. Minimum portu (UI-D1) 350x300 powyzej minimum normy dg
-- 280x250 — natywne okno nie ma gripu HTML.
local WIN_GEOM_KEY = "arkszept.win_geom"
local WIN_MIN_W, WIN_MIN_H = 350, 300

local function clampWinGeom(w, h, x, y)
  local vw, vh = viewportSize()
  w = math.min(vw, math.max(1, w))
  h = math.min(vh, math.max(1, h))
  x = math.min(math.max(0, x), math.max(0, vw - w))
  y = math.min(math.max(0, y), math.max(0, vh - h))
  return w, h, x, y
end

local function loadWinGeom()
  local g = type(loadPrefs) == "function" and loadPrefs(WIN_GEOM_KEY) or nil
  if type(g) ~= "table" then return nil end
  if type(g.w) ~= "number" or type(g.h) ~= "number"
      or type(g.x) ~= "number" or type(g.y) ~= "number" then return nil end
  local w, h, x, y = clampWinGeom(math.max(WIN_MIN_W, math.floor(g.w)),
    math.max(WIN_MIN_H, math.floor(g.h)),
    math.max(0, math.floor(g.x)), math.max(0, math.floor(g.y)))
  return { w = w, h = h, x = x, y = y }
end

-- Persist geometrii odczytanej z okna (getWindowGeometry dostepne od
-- Mudlet 5.0); brak API albo odmowa odczytu = brak zapisu, jak w normie
-- nieudany JSON.parse. Drag systemowy okna floating nie generuje
-- zdarzenia — prawdziwe x/y domyka wywolanie przy zamknieciu panelu.
local function saveWinGeom()
  if type(getWindowGeometry) ~= "function" or type(savePrefs) ~= "function" then
    return false
  end
  local x, y, w, h = getWindowGeometry(WIN)
  if type(x) ~= "number" or type(y) ~= "number"
      or type(w) ~= "number" or type(h) ~= "number" then return false end
  savePrefs(WIN_GEOM_KEY, { w = w, h = h, x = x, y = y })
  return true
end

-- MP-09 F2 (#5): domyslny rozmiar 1:1 z norma W29 (rp WIN_DEFAULT_W/H
-- L720-722: 360x560; www .wrap L183, szerokosc 1:1 z dg initialWidth).
-- Wczesniejszy rozmiar proporcjonalny (45%/60% viewportu) dawal na
-- typowych ekranach za niskie okno startowe — pasek stanu byl obciany.
local function computeSize()
  return 360, 560
end

local function ensureWindow()
  if winCreated then return end
  local g = loadWinGeom()
  if g then
    winW, winH, winX, winY = g.w, g.h, g.x, g.y
  else
    winW, winH = computeSize()
    winX = math.floor((select(1, viewportSize()) - winW) / 2)
    winY = 40
  end
  winW, winH, winX, winY = clampWinGeom(winW, winH, winX, winY)
  openUserWindow(WIN, false, false, "floating")
  resizeWindow(WIN, winW, winH)
  moveWindow(WIN, winX, winY)
  created[WIN] = true
  winCreated = true
end

local function layoutMode()
  local w = winW > 0 and winW or select(1, computeSize())
  -- UI-D4: preset waska|szeroka|auto przez prefs; auto = prog 640 px
  local preset = type(loadPrefs) == "function"
    and loadPrefs("arkszept.width_mode") or nil
  if preset == "waska" then return "single" end
  if preset == "szeroka" then return "two" end
  return w >= 640 and "two" or "single"
end
M._layoutMode = layoutMode

-- =================== Malowanie: pasek gorny ===================

-- logicMod uzywane juz w paintTopbar/paintList (chip TTL, dg 4836-4848
-- / zegarek listy 3142-3148); definicja nizej (sekcja historii) — forward
-- jak pairTooltipOf
local logicMod

-- readCmd uzywane w paintTopbar (chip licznika linii MP-04/2 czyta szkic
-- kompozera); definicja nizej (sekcja kompozera) — forward jak logicMod
local readCmd

local function paintTopbar()
  local zone = "top"
  hideZone(zone) -- chipy warunkowe (dg): chowane, gdy bramka przestaje grac
  -- U3 (UI-D15): tlo paska — jedna pelnoszerokosciowa belka surface.
  -- Tworzona PRZED pozostalymi elementami strefy: w Mudlecie kolejnosc
  -- tworzenia labeli wyznacza warstwy, wiec belka zawsze lezy pod
  -- chipami/ikoneami topbara.
  ensureLabel(zone, WIN .. "/top/bg", 0, 0, winW, TOP_H, nil,
    qssLabel(TOK.text, TOK.surface))
  local c = ui.activeContact
  local x = 4
  local sx = winW - 92
  local chipLeft = sx
  if c then
    -- chip nosnika (dg renderBearerChip 4805-4816)
    local bearerW = 88
    local bx = sx - bearerW
    local bearerChip = ensureLabel(zone, WIN .. "/top/bearer", bx, 3,
      bearerW, 24, (c.bearer == "telepatia" and "Telepatia" or "Szept")
        .. " ▾",
      qssButton(TOK.textDim, TOK.surface) .. " QLabel{ font-size: 11px; }")
    setLabelToolTip(bearerChip, "Nośnik wychodzący — kliknij, aby zmienić")
    setLabelClickCallback(bearerChip, function()
      ui.toggleBearerMenu()
      M.repaint()
    end)
    chipLeft = bx - 4
    -- chip TTL (dg renderTtlChip 4836-4848): tylko szyfrowane z ustawionym
    -- presetem (G1: jawne wiadomosci nie znikaja)
    local lg = logicMod()
    local ttlSec = lg and lg.loadTtlSec and lg.loadTtlSec(c.name) or nil
    if c.encryptOut ~= false and ttlSec and ui.TTL_LABELS[ttlSec] then
      local ttlW = 100
      local tx = chipLeft - ttlW
      local ttlChip = ensureLabel(zone, WIN .. "/top/ttl", tx, 3, ttlW, 24,
        "⏱ " .. ui.TTL_LABELS[ttlSec],
        qssButton(TOK.textDim, TOK.surface) .. " QLabel{ font-size: 11px; }")
      -- MP-04/5 (www updateControls 22035f5d, 3706-3719): natywny chip
      -- TTL = odpowiednik ttlBtn — kanoniczny komentarz blokady podczas
      -- nagrywania; klik i tak trafia w gate openTtlView (odmowa bez
      -- przerwania nagrywania).
      local ttlTip = "Znikające wiadomości: "
        .. ui.TTL_LABELS[ttlSec] .. " — kliknij, aby zmienić"
      if ui.isVosRecording and ui.isVosRecording() then
        ttlTip = ui.TTL_TOOL_RECORDING_TEXT or ttlTip
      end
      setLabelToolTip(ttlChip, ttlTip)
      setLabelClickCallback(ttlChip, function()
        ui.openTtlView()
        M.repaint()
      end)
      chipLeft = tx - 4
    end
    -- MP-04/2 (MP-PARITY-054..057, MP-HOST-002): natywny licznik linii
    -- telepatii w pasku stanu obok chipow nosnika/TTL. Model trzyma go
    -- w wierszu meta kompozera (ui.renderComposerMeta zawsze zawiera
    -- licznik), a w porcie meta jest inline, wiec wiersz kompozera nie
    -- pomiescilby licznika przy waskich panelach — mierzalny kontrakt
    -- natywnego E2E wymaga, zeby kompozer byl klikalny na calej
    -- szerokosci. Estymata bezramkowa z bajtow szkicu — ta sama funkcja
    -- co w logice (logic.estimateMsgLines = wire.estimateMsgLines);
    -- stan bledu i kanoniczny tooltip powyzej dwoch linii. Blokada przed
    -- wysylka jest w logice, wiec model i host maja identyczna regule.
    local lgL = logicMod()
    local draftL = readCmd(WIN .. "/composer/input")
    local maxL = lgL and lgL.TELEPATHY_MAX_LINES or 2
    local estL = lgL and lgL.estimateMsgLines
      and lgL.estimateMsgLines(#draftL, false) or 1
    local overL = estL > maxL
    local linesW = 76
    local lx = chipLeft - linesW
    local linesChip = ensureLabel(zone, WIN .. "/top/lines", lx, 3,
      linesW, 24, "linie: " .. estL .. "/" .. maxL,
      qssButton(overL and TOK.danger or TOK.accent, TOK.surface)
        .. " QLabel{ font-size: 11px; }")
    setLabelToolTip(linesChip, overL and telepathyTooltip() or "")
    chipLeft = lx - 4
    local back = ensureLabel(zone, WIN .. "/top/back", x, 3, 24, 24, nil,
      qssButton(TOK.text, TOK.surface))
    paintIcon(back, "arrow-back", "dim", 16,
      qssButton(TOK.text, TOK.surface) .. " QLabel{ font-size: 14px; }")
    setLabelToolTip(back, "Wróć do listy rozmów") -- dg 7781
    setLabelClickCallback(back, function()
      ui.activeContact = nil
      M.repaint()
    end)
    x = x + 28
    -- backBadge (dg renderBackBadge 3654-3662): suma nieprzeczytanych
    -- z pozostalych rozmow, chowany przy 0
    local n = 0
    for _, k in ipairs(ui.contacts) do
      if k ~= c then n = n + (k.unseenCount or 0) end
    end
    if n > 0 then
      ensureLabel(zone, WIN .. "/top/backbadge", x - 10, 2, 20, 12,
        tostring(n),
        qssLabel(TOK.surface, TOK.danger, "font-size: 9px; text-align: center;"))
    end
  end
  local title = ensureLabel(zone, WIN .. "/top/title", x, 3,
    math.max(40, chipLeft - x - 4), 24,
    c and c.name or "ArkSzept",
    qssLabel(TOK.text, TOK.surface, "font-weight: bold; font-size: 14px;"))
  -- tarcza: ikona + tooltip z modelu (dg renderShield 3835-3872), klik
  -- routuje przez ui.onShieldClick (dg 3874-3898); bez kontaktu chowana
  if c then
    local icon, tip = ui.renderShield(c)
    local shield = ensureLabel(zone, WIN .. "/top/shield", sx, 3, 24, 24, nil,
      qssButton(TOK.text, TOK.surface))
    paintIcon(shield, icon, icon == "shield-check" and "accent" or "dim",
      16, qssButton(TOK.text, TOK.surface) .. " QLabel{ font-size: 14px; }")
    setLabelToolTip(shield, tip)
    setLabelClickCallback(shield, function()
      ui.onShieldClick()
      M.repaint()
    end)
  end
  local gear = ensureLabel(zone, WIN .. "/top/gear", sx + 28, 3, 24, 24, nil,
    qssButton(TOK.text, TOK.surface))
  paintIcon(gear, "gear", "dim", 16,
    qssButton(TOK.text, TOK.surface) .. " QLabel{ font-size: 14px; }")
  setLabelToolTip(gear, "Ustawienia")
  setLabelClickCallback(gear, function()
    local vs = ui.viewState()
    if vs.settingsOpen then ui.closeSettingsView()
    else ui.openSettingsView() end
    M.repaint()
  end)
  local menu = ensureLabel(zone, WIN .. "/top/menu", sx + 56, 3, 24, 24, nil,
    qssButton(TOK.text, TOK.surface))
  paintIcon(menu, c and "dots" or "help", "dim", 16,
    qssButton(TOK.text, TOK.surface) .. " QLabel{ font-size: 14px; }")
  setLabelToolTip(menu, c and "Menu akcji" or "Pomoc")
  setLabelClickCallback(menu, function()
    ui.toggleMenu()
    M.repaint()
  end)
end

-- =================== Malowanie: baner ===================

-- Mapowanie akcji banera (model zwraca strukture; rp: baner offer ma
-- Akceptuj + Odrzuc — M11).
local function paintBanner()
  local zone = "ban"
  hideZone(zone)
  local c = ui.activeContact
  local b = c and ui.renderBanner(c) or nil
  if not b then return 0 end
  -- B6: baner oferty ma dwa przyciski (Akceptuj + Odrzuc, rp
  -- index.ts:3946-3964) — tekst kurczony, oba CTA z tooltipami dg
  local twoBtns = b.action2 ~= nil
  local textW = twoBtns and (winW - 216) or (winW - 160)
  local lbl = ensureLabel(zone, WIN .. "/ban/text", 4, TOP_H + 2,
    textW, BAN_H - 4, b.text,
    qssLabel(TOK.text, TOK.surface2, "font-size: 12px;"))
  setLabelToolTip(lbl, b.title or b.text)
  local actionFn = nil
  if b.kind == "offer" then
    actionFn = function() ui.onAction(c, "accept") end
  elseif b.kind == "own-offer" then
    actionFn = function() ui.onAction(c, "cancel-offer") end
  elseif b.kind == "sas" then
    actionFn = function() ui.openSasView(c) M.repaint() end
  elseif b.kind == "unpaired" then
    -- dg 4000-4003: baner niesparowanej rozmowy z historia -> CTA Sparuj
    actionFn = function() ui.onAction(c, "pair") end
  else -- desync / crossed
    actionFn = function() ui.onAction(c, "reset-notify") end
  end
  if b.action and actionFn then
    local bx = twoBtns and (winW - 208) or (winW - 152)
    local bw = twoBtns and 96 or 148
    local btn = ensureLabel(zone, WIN .. "/ban/action", bx,
      TOP_H + 2, bw, BAN_H - 4, b.action,
      qssButton(TOK.bg, TOK.accent))
    if b.actionTooltip then setLabelToolTip(btn, b.actionTooltip) end
    setLabelClickCallback(btn, function()
      actionFn()
      M.repaint()
    end)
  end
  if twoBtns and b.kind == "offer" then
    local rej = ensureLabel(zone, WIN .. "/ban/reject", winW - 106,
      TOP_H + 2, 100, BAN_H - 4, b.action2,
      qssButton(TOK.bg, TOK.accent))
    if b.action2Tooltip then setLabelToolTip(rej, b.action2Tooltip) end
    setLabelClickCallback(rej, function()
      ui.onAction(c, "reject")
      M.repaint()
    end)
  end
  return BAN_H
end

-- =================== Malowanie: lista kontaktow ===================

local function contactMatches(c)
  if filterText == "" then return true end
  return string.find(string.lower(c.name), string.lower(filterText), 1, true)
    ~= nil
end

-- MP-09 #7: sparowany 1:1 z dg isPaired (index.ts) — stan sparowany I
-- aktywna sesja. Kontrakt modelu portu: session.active to funkcja;
-- testy/fixture i norma dg: bool — helper ujednolica oba.
local function sessionActive(machine)
  -- wywolujacy czytaja machine.state przed wywolaniem (wiersz listy,
  -- picker multicastu), wiec machine jest zawsze tabela; brak sesji
  -- albo sesja bez aktywnosci jest dopuszczalny i daje false.
  if type(machine.session) ~= "table" then return false end
  local act = machine.session.active
  if act == true then return true end
  if type(act) == "function" then return act() == true end
  return false
end

local function paintList(y0, y1, x0, w)
  local zone = "list"
  hideZone(zone)
  local y = y0
  if filterText ~= "" then
    local f = ensureLabel(zone, WIN .. "/list/filter", x0 + 4, y, w - 40, 20,
      "Filtr: " .. filterText, qssLabel(TOK.textDim, TOK.bg, "font-size: 11px;"))
    local clear = ensureLabel(zone, WIN .. "/list/filterx", x0 + w - 32, y,
      28, 20, "[×]", qssButton(TOK.text, TOK.bg))
    setLabelToolTip(clear, "Wyczyść filtr")
    setLabelClickCallback(clear, function()
      M.setFilter("")
    end)
    y = y + 22
  end
  local idx = 0
  for _, c in ipairs(ui.contacts) do
    if contactMatches(c) then
      idx = idx + 1
      if y + ROW_H > y1 then break end
      local base = WIN .. "/list/" .. idx
      -- MP-08/2: paleta awatara z kontraktu wizualnego modelu
      -- (MP-PARITY-133); fallback lokalna paleta przy deskryptorze
      -- bez avatarColors (straz typu).
      local vcAv = ui.visualContract and ui.visualContract() or nil
      local avColors = (vcAv and vcAv.avatarColors) or ui.AVATAR_COLORS
      local color = avColors[(idx - 1) % #avColors + 1]
      local av = ensureLabel(zone, base .. "/av", x0 + 4, y + 3, 26, 26,
        string.upper(string.sub(c.name, 1, 1)),
        qssLabel(TOK.bg, color, "font-weight: bold; text-align: center;"))
      -- MP-09 #7: sparowany 1:1 z dg renderContactList (isPaired
      -- index.ts); sam stan bez aktywnej sesji = pigulka "sparuj".
      local paired = c.machine ~= nil and c.machine.state == "sparowany"
        and sessionActive(c.machine)
      -- U3 (UI-D15): etykieta imienia szeroka na caly wiersz — smuga
      -- surface (klikalny obszar wiersza poza awatarem i akcjami).
      local nm = ensureLabel(zone, base .. "/name", x0 + 36, y + 3,
        w - 40, 26, c.name, qssButton(TOK.text, TOK.surface))
      setLabelClickCallback(nm, function()
        ui.switchTo(c.name)
        M.repaint()
      end)
      local px = x0 + w - 80
      if paired then
        -- zegarek TTL (dg 3142-3148): wskaznik przy szyfrowanej rozmowie
        -- z ustawionym presetem (G1: jawne nie znikaja)
        local lg = logicMod()
        local ttlSec = lg and lg.loadTtlSec and lg.loadTtlSec(c.name) or nil
        if c.encryptOut ~= false and ttlSec then
          local clk = ensureLabel(zone, base .. "/ttlclk", px - 24, y + 6,
            18, 18, nil, qssButton(TOK.text, TOK.surface))
          paintIcon(clk, "clock", "dim", 14,
            qssButton(TOK.text, TOK.surface) .. " QLabel{ font-size: 12px; }")
          setLabelToolTip(clk, "Znikające wiadomości włączone")
        end
        if c.bearer == "telepatia" then
          local tp = ensureLabel(zone, base .. "/tele", px, y + 6, 60, 16,
            "telepatia", qssLabel(TOK.accent, TOK.bg, "font-size: 10px;"))
          setLabelToolTip(tp, "Nośnik: telepatia") -- dg 3153
        elseif c.encryptOut == false then
          local plain = ensureLabel(zone, base .. "/plain", px, y + 6, 60, 16,
            "bez szyfr.", qssButton(TOK.textDim, TOK.bg))
          setLabelToolTip(plain,
            "Szyfrowanie wyłączone — wiadomości do " .. c.name
            .. " idą jawnie; kliknij, aby włączyć szyfrowanie") -- dg 3173
          setLabelClickCallback(plain, function()
            ui.onEncryptCheckChange(c, true)
            M.repaint()
          end)
        end
        local mt = ensureLabel(zone, base .. "/mute", x0 + w - 20, y + 3,
          18, 26, nil, qssButton(TOK.text, TOK.surface))
        paintIcon(mt, c.voiceMuted and "speaker-off" or "speaker", "dim", 16,
          qssButton(TOK.text, TOK.surface) .. " QLabel{ font-size: 12px; }")
        setLabelToolTip(mt, ui.AUTOPLAY_TIP_PREFIX .. c.name
          .. (c.voiceMuted and " wyciszone — kliknij, aby włączyć"
              or " — kliknij, aby wyciszyć"))
        setLabelClickCallback(mt, function()
          ui.onMuteToggle(c.name)
          M.repaint()
        end)
      else
        local sp = ensureLabel(zone, base .. "/sparuj", px, y + 6, 76, 18,
          "sparuj", qssButton(TOK.bg, TOK.accent))
        setLabelToolTip(sp, "Brak parowania z " .. c.name
          .. " — kliknij, aby sparować") -- dg 3161
        setLabelClickCallback(sp, function()
          ui.switchTo(c.name, true)
          M.repaint()
        end)
      end
      -- 4.0.13 (rp renderContactList 3082-3207): podglad ostatniego
      -- wpisu pod imieniem (TTL maskowany przez contactPreview)
      ensureLabel(zone, base .. "/prev", x0 + 36, y + 20, w - 40, 13,
        ui.contactPreview(c),
        qssLabel(TOK.textDim, TOK.surface, "font-size: 10px;"))
      -- badge nieprzeczytanych po prawej; aktywna rozmowa bez badge'a
      -- (rp index.ts:3199-3207)
      if c ~= ui.activeContact and (c.unseenCount or 0) > 0 then
        ensureLabel(zone, base .. "/badge", x0 + w - 32, y + 10, 28, 14,
          tostring(c.unseenCount),
          qssLabel(TOK.bg, TOK.danger, "font-size: 9px; text-align: center;"))
      end
      y = y + ROW_H
    end
  end
  if idx == 0 then
    ensureLabel(zone, WIN .. "/list/empty", x0 + 4, y + 8, w - 8, 40,
      filterText ~= "" and "Brak wyników dla filtra"
        or "Brak kontaktów — dodaj pierwszy przyciskiem „+ Dodaj kontakt”",
      qssLabel(TOK.textDim, TOK.bg, "font-size: 12px;"))
  end
  -- Stopka listy 1:1 z dg (U1/U2): [+ Dodaj kontakt] + [⚙ Ustawienia]
  -- — stale widoczna, dziala tez bez aktywnego kontaktu.
  local fy = y1 - 28
  local add = ensureLabel(zone, WIN .. "/list/add", x0 + 4, fy, w - 44, 24,
    "+ Dodaj kontakt", qssButton(TOK.bg, TOK.accent))
  setLabelToolTip(add, "Dodaj kontakt")
  setLabelClickCallback(add, function()
    ui.setInlineMode("add")
    M.repaint()
  end)
  local gear = ensureLabel(zone, WIN .. "/list/gear", x0 + w - 36, fy, 32, 24,
    nil, qssButton(TOK.text, TOK.surface))
  paintIcon(gear, "gear", "dim", 16,
    qssButton(TOK.text, TOK.surface) .. " QLabel{ font-size: 13px; }")
  setLabelToolTip(gear, "Ustawienia")
  setLabelClickCallback(gear, function()
    -- W3b: gear dziala jak toggle — ponowny klik zamyka ustawienia
    if ui.viewState().settingsOpen then
      ui.closeSettingsView()
    else
      ui.openSettingsView()
    end
    M.repaint()
  end)
end

-- =================== Malowanie: historia (minikonsola, UI-D6) ===================

-- pairTooltip z logiki (stan maszyny decyduje o tresci); definicja nizej
local pairTooltipOf

local HISTORY_RENDER_CAP = 200
local showAllHistoryFor = nil -- kontakt z rozwinietą pelna historia

logicMod = function()
  local ok, lg = pcall(require, "arkszept.logic")
  return ok and lg or nil
end

-- session.active w maszynie wire.lua to closure (wire.lua:928); atrapy
-- testowe ustawiaja boolean (jak getter JS w dg) — obsluga obu przez
-- logic.sessionActive
local function sessionActiveOf(c)
  local lg = logicMod()
  return c ~= nil and c.machine ~= nil and lg ~= nil
    and lg.sessionActive ~= nil and lg.sessionActive(c.machine.session)
end

-- U1 flat-row: dlugosc w ZNAKACH (UTF-8) — bajty kontynuacji 0x80-0xBF
-- nie licza sie jako znaki; padding liczony w znakach, bo konsola
-- zawija i pozycjonuje po znakach, nie bajtach.
local function charsLen(s)
  local n = 0
  for i = 1, string.len(s) do
    local b = string.byte(s, i)
    if b < 128 or b > 191 then n = n + 1 end
  end
  return n
end

-- U1 flat-row: dopelnienie wiersza spacjami do pelnej szerokosci
-- konsoli; kolor dopelnienia = tlo wiersza (przez to niewidoczne).
-- Klamp chroni przed ujemna dlugoscia dla wpisow szerszych niz
-- konsola — takie zawijaja sie naturalnie (UI-D9).
local function padRow(cons, lineLen, availChars, bg)
  local pad = availChars - lineLen
  if pad < 0 then pad = 0 end
  if pad > 0 then
    decho(cons, "<" .. rgb(TOK.textDim) .. ":" .. rgb(bg) .. ">"
      .. string.rep(" ", pad))
  end
end

local function paintHistoryEntry(c, i, h, cons, availChars)
  local lg = logicMod()
  local vs = ui.viewState()
  local nowMs = lg and lg.nowMs and lg.nowMs() or 0
  local dirBg = h.dir == "out" and TOK.surface2 or TOK.surface
  local chan = h.channel or "szept"
  local pad = "  "

  -- F10: inline potwierdzenie usuwania w miejscu tresci (1:1 z modelem)
  if vs.delConfirmEntry == h then
    local head = pad .. "Usuń wiadomość? "
    decho(cons, "<" .. rgb(TOK.text) .. ":" .. rgb(dirBg) .. ">" .. head)
    local lineLen = charsLen(head)
    echoLink(cons, "[Usuń u siebie]", function()
      ui.onHistoryEvent(c, "del-local", i)
    end, "Usuwa wiadomość tylko z Twojej historii")
    lineLen = lineLen + charsLen("[Usuń u siebie]")
    if h.recipients then
      if sessionActiveOf(c) and c.encryptOut then
        echo(cons, " ")
        lineLen = lineLen + 1
        echoLink(cons, "[Usuń u wszystkich odbiorców]", function()
          ui.onHistoryEvent(c, "del-all", i)
        end, "Usuwa wiadomość u Ciebie i u wszystkich odbiorców")
        lineLen = lineLen + charsLen("[Usuń u wszystkich odbiorców]")
      end
    elseif lg and lg.canReact and true then
      -- canDeleteRemote nie jest eksportowane — replika bramki modelu
      local canRemote = h.counter and h.epoch and lg.epochOf
        and h.epoch == lg.epochOf(c)
        and sessionActiveOf(c)
        and c.encryptOut ~= false
      if canRemote then
        echo(cons, " ")
        lineLen = lineLen + 1
        echoLink(cons, "[Usuń u obu stron]", function()
          ui.onHistoryEvent(c, "del-remote", i)
        end, "Usuwa wiadomość u Ciebie i u rozmówcy")
        lineLen = lineLen + charsLen("[Usuń u obu stron]")
      end
    end
    echo(cons, " ")
    lineLen = lineLen + 1
    echoLink(cons, "[Anuluj]", function()
      ui.onHistoryEvent(c, "del-cancel", i)
    end, "Zostaw wiadomość")
    lineLen = lineLen + charsLen("[Anuluj]")
    padRow(cons, lineLen, availChars, dirBg)
    echo(cons, "\n")
    return
  end

  local timedHidden = h.ttlSec and h.dir == "in" and not h.revealed
  if timedHidden then
    -- F9: placeholder przed kliknieciem; sam nigdy nie wygasa (AFK-safe)
    decho(cons, "<" .. rgb(TOK.textDim) .. ":" .. rgb(dirBg) .. ">" .. pad)
    local lineLen = charsLen(pad)
    echoLink(cons, "⏱ Znikająca wiadomość — kliknij, aby odczytać", function()
      ui.onHistoryEvent(c, "msg-reveal", i)
    end, "Kliknij, aby odczytać")
    lineLen = lineLen
      + charsLen("⏱ Znikająca wiadomość — kliknij, aby odczytać")
    padRow(cons, lineLen, availChars, dirBg)
    echo(cons, "\n")
    return
  end

  -- U2 (UI-D14): rzad pomocniczy — kolumna czasu + kanal + meta
  -- zagregowane " · " na tle bg. Rzad jest podrzedny wobec rzedu
  -- wiadomosci: bez dopelniania (tlo konsoli = bg), mniejsza
  -- hierarchia kolorow. Pustych rzedow nie ma — [kanal] zawsze obecny.
  local helper = {}
  if h.ts then helper[#helper + 1] = os.date("%H:%M", h.ts) end
  helper[#helper + 1] = "[" .. chan .. "]"
  if h.bearer == "telepatia" then helper[#helper + 1] = "≋ telepatia" end
  if h.expiresAt then
    local s = math.max(0, math.ceil((h.expiresAt - nowMs) / 1000))
    helper[#helper + 1] = "zniknie za " .. math.floor(s / 60) .. ":"
      .. string.format("%02d", s % 60)
  end
  decho(cons, "<" .. rgb(TOK.textDim) .. ":" .. rgb(TOK.bg) .. ">"
    .. "    " .. table.concat(helper, " · "))
  echo(cons, "\n")

  -- U2: znacznik kierunku zamiast etykiety kanalu (kanal mieszka w
  -- rzedzie pomocniczym); werbatim z rp dla (jawnie) ponizej.
  local glyph = h.dir == "out" and "▸" or (h.dir == "in" and "◂" or "•")
  local head = pad .. glyph .. " "
  decho(cons, "<" .. rgb(TOK.textDim) .. ":" .. rgb(dirBg) .. ">" .. head)
  local lineLen = charsLen(head)
  -- W25-F6b 1:1 (dg L3402-3408): znacznik (jawnie) przy wpisach
  -- jawnych — out i in; werbatim z rp, jak w ui.renderHistory.
  if h.plain then
    decho(cons, "<" .. rgb(TOK.textDim) .. ":" .. rgb(dirBg) .. ">(jawnie) ")
    lineLen = lineLen + charsLen("(jawnie) ")
  end
  if h.image then
    -- IoS: podglad na zadanie (UI-D10; miniatura labela ponizej historii)
    local lbl = lg and lg.imageLabelText
      and lg.imageLabelText(h.image.width, h.image.height, h.image.caption)
      or "obraz"
    echoLink(cons, "[🖼 " .. lbl .. "]", function()
      M.previewImage(h)
    end, "Pokaż podgląd obrazu")
    lineLen = lineLen + charsLen("[🖼 ") + charsLen(lbl) + 1
  elseif h.kind == "system" then
    decho(cons, "<" .. rgb(TOK.textDim) .. ":" .. rgb(dirBg) .. ">"
      .. tostring(h.text or ""))
    lineLen = lineLen + charsLen(tostring(h.text or ""))
  elseif h.dir == "info" then
    -- dg 3477-3485 + CSS 2816-2818: wpisy info kolorowane wg kind
    -- (c-info=accent, c-success=ok, c-error=danger)
    local fg = h.kind == "success" and TOK.ok
      or h.kind == "error" and TOK.danger or TOK.accent
    decho(cons, "<" .. rgb(fg) .. ":" .. rgb(dirBg) .. ">"
      .. tostring(h.text or ""))
    lineLen = lineLen + charsLen(tostring(h.text or ""))
  else
    decho(cons, "<" .. rgb(TOK.text) .. ":" .. rgb(dirBg) .. ">"
      .. tostring(h.text or ""))
    lineLen = lineLen + charsLen(tostring(h.text or ""))
  end
  -- akcje wpisu: usun (wlasne szyfrowane z licznikiem) + reakcja
  if h.dir == "out" and not h.plain and h.counter then
    echo(cons, " ")
    lineLen = lineLen + 1
    echoLink(cons, "×", function()
      ui.onHistoryEvent(c, "msg-del", i)
    end, "Usuń wiadomość")
    lineLen = lineLen + charsLen("×")
  end
  if lg and lg.canReact and lg.canReact(c, h) then
    echo(cons, " ")
    lineLen = lineLen + 1
    echoLink(cons, "☺", function()
      ui.onHistoryEvent(c, "react-toggle", i)
    end, "Dodaj reakcję")
    lineLen = lineLen + charsLen("☺")
  end
  if h.voice and (h.dir == "in" or h.dir == "out") then
    echo(cons, " ")
    lineLen = lineLen + 1
    echoLink(cons, "[Odtwórz ponownie]", function()
      local ok, err = ui.vosReplay(c, h)
      if not ok and err then ui.setStatus(err.message or tostring(err)) end
    end, "Odtwórz wiadomość głosową jeszcze raz")
    lineLen = lineLen + charsLen("[Odtwórz ponownie]")
  end
  padRow(cons, lineLen, availChars, dirBg)
  echo(cons, "\n")

  -- rzad reakcji (agregat z nog przy multicascie — C3)
  local items = h.reactions or {}
  if h.recipients then
    items = {}
    for _, l in ipairs(h.recipients) do
      for _, r in ipairs(l.reactions or {}) do
        items[#items + 1] = r
      end
    end
  end
  if #items > 0 then
    local okW, wire = pcall(require, "arkszept.wire")
    local em = okW and wire.REACTION_EMOJIS or {}
    local bits = {}
    for _, r in ipairs(items) do
      bits[#bits + 1] = (em[r.emoji + 1] or "?") .. " " .. tostring(r.from)
    end
    decho(cons, "<" .. rgb(TOK.textDim) .. ":" .. rgb(TOK.bg) .. ">    "
      .. table.concat(bits, " · ") .. "\n")
  end
  -- picker reakcji otwarty dla wpisu
  if vs.reactPickerFor == h then
    local okW, wire = pcall(require, "arkszept.wire")
    local em = okW and wire.REACTION_EMOJIS or {}
    echo(cons, "    ")
    for j = 0, #em - 1 do
      echoLink(cons, em[j + 1], function()
        ui.onHistoryEvent(c, "react-pick", i, { emoji = j })
      end, "Reaguj: " .. em[j + 1])
      echo(cons, " ")
    end
    echo(cons, "\n")
  end
  -- U3: status multicastu (zwiniety/rozwiniety)
  if h.recipients then
    local legs = h.recipients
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
    decho(cons, "<" .. rgb(TOK.textDim) .. ":" .. rgb(TOK.bg) .. ">    "
      .. table.concat(bits, "  ·  ") .. " ")
    echoLink(cons, h.mcExpanded and "[zwiń]" or "[rozwiń]", function()
      ui.onHistoryEvent(c, "mc-toggle", i)
    end, "Rozwiń statusy per odbiorca")
    echo(cons, "\n")
    if h.mcExpanded then
      for _, l in ipairs(legs) do
        local icon = l.status == "wyslano" and "✓"
          or (l.status == "pending" and "⏳" or "✗")
        local info = l.plain and " (jawnie)" or ""
        if l.deleted then info = info .. " — wysłano żądanie usunięcia"
        elseif l.reason then info = info .. " — " .. l.reason end
        decho(cons, "<" .. rgb(TOK.textDim) .. ":" .. rgb(TOK.bg) .. ">      "
          .. icon .. " " .. l.name .. info .. "\n")
      end
    end
  end
end

local HISTORY_CONSOLE = WIN .. "/hist/console"
local historyContact = nil
local historyGeomH = nil

local function nativeHistoryMetrics()
  if not created[HISTORY_CONSOLE] or type(getScroll) ~= "function"
      or type(getLineCount) ~= "function" or type(getRowCount) ~= "function" then
    return nil
  end
  local okTop, top = pcall(getScroll, HISTORY_CONSOLE)
  local okLines, lines = pcall(getLineCount, HISTORY_CONSOLE)
  local okRows, rows = pcall(getRowCount, HISTORY_CONSOLE)
  if not (okTop and okLines and okRows and type(top) == "number"
      and type(lines) == "number" and type(rows) == "number") then
    return nil
  end
  -- Semantyka getScroll w Mudlecie 5.1.x (Host::windowScroll zwraca
  -- buffer.mCursorY; TTextEdit::imageTopLine: widok = cursorY - rows ..
  -- cursorY): zwrot to numer DOLNEGO widocznego wiersza bufora, nie
  -- pierwszego. Dol to cursorY == lastLine; prog 48 px (rp atBottomFn
  -- L3253-3255) liczy sie od konca bufora — pozycja w obrebie samego
  -- viewportu nie jest dolem. Bez geometrii albo bez wierszy zostaje
  -- dokladny dol (0 px).
  local atBottom = top >= lines
  if not atBottom and historyGeomH and rows > 0 then
    atBottom = (lines - top) * (historyGeomH / rows) <= 48
  end
  return {
    scrollTop = top,
    lineCount = lines,
    rowCount = rows,
    maxScrollTop = lines,
    atBottom = atBottom,
  }
end

-- Odczyt rzeczywistej pozycji minikonsoli dla asercji i adaptera modelu.
-- Funkcja nie przewija okna ani nie zmienia historii kontaktu.
function M.historyViewState()
  local metrics = nativeHistoryMetrics()
  local c = ui.activeContact
  if not metrics then
    return { scrollTop = 0, lineCount = 0, rowCount = 0,
      maxScrollTop = 0, atBottom = true, contact = c,
      newBelow = (c and c.unseenCount or 0) > 0 }
  end
  metrics.contact = c
  -- MP-06/1 (rp renderNewBelowFn L3310-3317, norma 1c): pill widoczny
  -- takze po zwyklym odsunieciu od dolu bez nieprzeczytanych — wtedy
  -- sama strzalka. Gating na modalach realizuje malowanie (overlay +
  -- podglady), metryki opisuja stan konsoli.
  metrics.newBelow = c ~= nil
    and ((c.unseenCount or 0) > 0 or not metrics.atBottom)
  return metrics
end

-- Przed kazdym repaintem zapamietujemy pozycje kontaktu, ktory jest jeszcze
-- w minikonsoli. Dzieki temu overlay, zmiana kontaktu i nowa wiadomosc nie
-- gubia miejsca czytania. Wartosc -1 oznacza dokladnie dol rozmowy.
-- MP-06/2 (rp historyModalOpenFn L3300-3305 + guard onHistoryScrollFn
-- L3323): zerowanie licznika przy dole tylko gdy strefa historii jest
-- widoczna — modal albo podglad (vos/ios) blokuje, jak w normie.
local function scrollBottomZeroingBlocked()
  local vs = ui.viewState and ui.viewState() or {}
  return (vs.settingsOpen or vs.helpOpen or vs.ttlMenuOpen
      or vs.sasViewOpen or vs.inlineMode ~= nil or false)
    or vs.vosPreview ~= nil or vs.iosPreview ~= nil
end

-- MP-06/5: warstwa zdarzeniowa scrolla historii w czasie rzeczywistym.
-- Norma rp onHistoryScrollFn L3322-3331 wykonuje kontrakt przy KAZDYM
-- evencie scrolla; minikonsole nie ma zdarzen scrolla (Event Engine ich
-- nie emituje), wiec plan PLAN-FALE.md przewiduje wlasna natywna
-- warstwe: wheel callback na konsoli (setLabelWheelCallback dziala na
-- labelu i minikonsoli, event.angleDeltaY) plus obserwator pollingowy
-- tempTimer dla pozostalych zrodel pozycji (pasek scrolla). Minikonsole
-- zostaje powierzchnia tekstu — pelny parytet renderowania MP-06/2
-- bez zmian.
local HISTORY_WHEEL_STEP = 3
local HISTORY_WATCH_DELAY = 0.25
local scrollWatchId = nil
local historyScrollSeen = nil

function M.historyScrollEvent()
  local metrics = nativeHistoryMetrics()
  if not metrics then return end
  local prev = historyScrollSeen
  historyScrollSeen = { top = metrics.scrollTop, bottom = metrics.atBottom }
  local c = ui.activeContact
  if not c then return end
  if scrollBottomZeroingBlocked() then return end
  c.scrollTop = metrics.atBottom and -1 or metrics.scrollTop
  -- rp onHistoryScrollFn L3327-3329: zejscie na dol zeruje nieprzeczytane
  if metrics.atBottom and (c.unseenCount or 0) > 0 then
    c.unseenCount = 0
  end
  -- pill odswieza sie repaintem; repaint tylko przy zmianie stanu dolka
  if prev and metrics.atBottom ~= prev.bottom then
    M.repaint()
  end
end

local function armScrollWatch()
  if scrollWatchId ~= nil then return end
  -- Bez guarda M.isOpen: funkcja jest wywolywana wylacznie przy
  -- otwartym panelu — z M.open po openState = true oraz z callbacku
  -- timera za wlasnym guardem zamknietego panelu (martwa galaz).
  if type(tempTimer) ~= "function" then return end
  scrollWatchId = tempTimer(HISTORY_WATCH_DELAY, function()
    scrollWatchId = nil
    if not M.isOpen() then return end
    if created[HISTORY_CONSOLE] then
      local metrics = nativeHistoryMetrics()
      if metrics then
        local seen = historyScrollSeen
        if not seen or seen.top ~= metrics.scrollTop
            or seen.bottom ~= metrics.atBottom then
          M.historyScrollEvent()
        end
      end
    end
    armScrollWatch()
  end)
end

local function captureHistoryScroll()
  local c = historyContact
  local metrics = nativeHistoryMetrics()
  if not c or not metrics then return end
  c.scrollTop = metrics.atBottom and -1 or metrics.scrollTop
  -- MP-06/2 (rp onHistoryScrollFn L3322-3331): zejscie na dol zeruje
  -- nieprzeczytane. Minikonsole nie ma zdarzen scrolla — granica
  -- obserwacji to repaint i zamkniecie okna (capture).
  if metrics.atBottom and (c.unseenCount or 0) > 0
      and not scrollBottomZeroingBlocked() then
    c.unseenCount = 0
  end
end

local function restoreHistoryScroll(c, cons)
  if type(scrollTo) ~= "function" then return end
  local target = tonumber(c.scrollTop) or -1
  if target < 0 then
    scrollTo(cons)
  else
    scrollTo(cons, target)
  end
end

local function paintHistory(c, x0, y0, w, h)
  local zone = "hist"
  hideZone(zone)
  local cons = ensureConsole(zone, HISTORY_CONSOLE, x0, y0, w, h)
  historyGeomH = h
  if type(enableScrollBar) == "function" then enableScrollBar(cons) end
  -- U1 flat-row: tlo i typografia z tokenow — konsola do tej pory
  -- jechala na domyslnym tle i czcionce profilu (pasiak UI-D6)
  local br, bgg, bb = rgbNums(TOK.bg)
  setBackgroundColor(cons, br, bgg, bb)
  setFont(cons, HIST_FONT)
  setFontSize(cons, HIST_FONT_SIZE)
  local availChars = math.floor(w / HIST_CHAR_W)
  clearWindow(cons)
  local n = #c.history
  local from = 1
  if showAllHistoryFor ~= c and n > HISTORY_RENDER_CAP then
    from = n - HISTORY_RENDER_CAP + 1
    echoLink(cons, "Wczytaj starsze (" .. tostring(n - HISTORY_RENDER_CAP)
      .. ")", function()
        showAllHistoryFor = c
        M.repaint()
      end, "Pokaż pełną historię z dysku")
    echo(cons, "\n")
  end
  -- empty state: onboarding dla niesparowanego z pusta historia.
  -- U2 (UI-D14): karta surface — wiersze pelnoszerokosciowe jak rzedy
  -- wiadomosci, CTA wewnatrz karty.
  if c.machine and c.machine.state == "niesparowany" and n == 0 then
    local function cardRow(text)
      local line = "  " .. text
      decho(cons, "<" .. rgb(TOK.textDim) .. ":" .. rgb(TOK.surface)
        .. ">" .. line)
      padRow(cons, charsLen(line), availChars, TOK.surface)
      echo(cons, "\n")
    end
    cardRow("")
    cardRow("🔒 ArkSzept — szyfrowane szepty end-to-end")
    cardRow("Ta rozmowa nie jest jeszcze sparowana.")
    cardRow("")
    decho(cons, "<" .. rgb(TOK.textDim) .. ":" .. rgb(TOK.surface) .. ">"
      .. "  ")
    local linkLen = charsLen("  ")
    echoLink(cons, "[„Sparuj”]", function()
      ui.onAction(c, "pair")
      M.repaint()
    end, pairTooltipOf(c))
    linkLen = linkLen + charsLen("[„Sparuj”]")
    padRow(cons, linkLen, availChars, TOK.surface)
    echo(cons, "\n")
    cardRow("")
  else
    for i = from, n do
      paintHistoryEntry(c, i, c.history[i], cons, availChars)
    end
  end
  historyContact = c
  restoreHistoryScroll(c, cons)
  -- MP-06/2 (rp applyScrollForActive L3276-3278): pozycja przywrocona
  -- powyzej nowego dna domyka sie do dolu i trwale zapisuje -1;
  -- zejscie na dol po przywroceniu zeruje nieprzeczytane. paintHistory
  -- maluje tylko bez modala; podglady blokuja zerowanie jak w capture.
  local after = nativeHistoryMetrics()
  if after then
    if after.atBottom then
      c.scrollTop = -1
      if (c.unseenCount or 0) > 0 and not scrollBottomZeroingBlocked() then
        c.unseenCount = 0
      end
    else
      c.scrollTop = after.scrollTop
    end
  end
  -- MP-06/5: kalibracja obserwatora po kazdym malowaniu — pozycja
  -- przywrocona przez restoreHistoryScroll nie wywola zbednego evencia
  -- przy pierwszym tiku. Brak metryk zostawia kalibracje pusta: pierwszy
  -- tik z dzialajacym odczytem wykonuje kontrakt od zera.
  if after then
    historyScrollSeen = { top = after.scrollTop, bottom = after.atBottom }
  end
  -- Wheel zdarza sie tylko przy otwartym, widocznym oknie (jak w www),
  -- wiec callback maluje sie przy kazdym przemalowaniu konsoli.
  if type(setLabelWheelCallback) == "function" then
    setLabelWheelCallback(cons, function(event)
      if not M.isOpen() then return end
      local delta = type(event) == "table"
        and tonumber(event.angleDeltaY) or nil
      if not delta or delta == 0 then return end
      if delta > 0 then
        if type(scrollUp) == "function" then
          scrollUp(cons, HISTORY_WHEEL_STEP)
        end
      else
        if type(scrollDown) == "function" then
          scrollDown(cons, HISTORY_WHEEL_STEP)
        end
      end
      M.historyScrollEvent()
    end)
  end
end

pairTooltipOf = function(c)
  local lg = logicMod()
  if lg and lg.pairTooltip then return lg.pairTooltip(c) end
  return "Sparuj"
end

-- Zoom obrazu (MP-04/4): overlay jest warstwa modelu ui — wierzcholek stosu
-- Escape i pierwsza pozycja listy blokujacej bind glosowy. Host dostarcza
-- adapter renderujacy natywna labelke (UI-D10); klik w overlay zamyka zoom
-- w modelu, a adapter.close sprzata kanoniczna kopie. Overlay ma wlasna
-- kopie kanonicznego PNG: TTL/ewiccja oryginalnego wpisu nie usuwa obrazu
-- spod otwartego zoomu; kopia znika dopiero przy zamknieciu.
local function zoomOverlayClose()
  hideZone("imgprev")
  -- Bez strażnika imgPreviewPath: model wywołuje close tylko przy
  -- otwartym zoomie, a natywne otwarcie zawsze stawia imgPreviewPath;
  -- storage.removeImageFiles z nil w polu path zwraca false bez efektów
  -- (filtr type(path) == "string"), więc wywołanie bez ścieżki jest
  -- bezpieczne i nie zostaje martwa gałąź niedająca się pokryć testem.
  local okS, storage = pcall(require, "arkszept.storage")
  if okS and storage.removeImageFiles then storage.removeImageFiles({ path = imgPreviewPath }) end
  imgPreviewPath = nil
end

local function zoomOverlayOpen(h)
  local okS, storage = pcall(require, "arkszept.storage")
  local overlayPath = okS and storage.saveImagePreview
    and storage.saveImagePreview("overlay", h.image.path) or nil
  if not overlayPath then return false end
  local zone = "imgprev"
  -- Geometria 1:1 z norma (www panel.js .img-zoom L607-609): warstwa
  -- na CAŁY panel (inset: 0), tlo ciemne (rgba(0,0,0,0.85) -> token bg,
  -- najciemniejszy w palecie), klik w dowolne miejsce zamyka. Obraz w
  -- rozmiarze NATURALNYM capped do 96% panelu, wycentrowany, BEZ
  -- powiekszania (norma: max-width/max-height, nie object-fit:contain).
  local scrim = ensureLabel(zone, WIN .. "/imgprev/scrim",
    0, 0, winW, winH, "",
    qssLabel(TOK.text, TOK.bg, "border: 0;"))
  setLabelClickCallback(scrim, function() ui.closeZoom() end)
  local maxW = math.floor(winW * 0.96)
  local maxH = math.floor(winH * 0.96)
  -- Brak wymiarow w wpisie (stara wiadomosc): cap box zamiaru — gałąź
  -- fallbacku, norma nie zna tego stanu (DOM zna naturalSize z pliku).
  local natW = tonumber(h.image.width) or maxW
  local natH = tonumber(h.image.height) or maxH
  local w = math.min(natW, maxW)
  local hh = math.min(natH, maxH)
  local x = math.floor((winW - w) / 2)
  local y = math.floor((winH - hh) / 2)
  local lbl = ensureLabel(zone, WIN .. "/imgprev/preview",
    x, y, w, hh, "",
    qssLabel(TOK.text, TOK.bg, "border: 1px solid " .. TOK.border .. ";"))
  -- Kanoniczny lancuch dostepnosci normy (aria-label) zastapiony
  -- natywnie tooltipem — UI-MUDLET.md: brak ARIA na labelach. Etykieta
  -- czytana z deskryptora modelu (MP-PARITY-127); fallback kanoniczny,
  -- gdy deskryptor nie dostarcza ariaLabel (straż typu, stara atrapa).
  local a11y = ui.zoomAccessibility and ui.zoomAccessibility() or nil
  local a11yLabel = a11y and a11y.ariaLabel or nil
  setLabelToolTip(lbl, tostring(a11yLabel or "Podgląd obrazu")
    .. " — kliknij, aby zamknąć")
  setLabelClickCallback(lbl, function() ui.closeZoom() end)
  local ok = setBackgroundImage(lbl, overlayPath)
  if ok ~= false and getLabelSizeHint and h.image.width and h.image.height then
    local gw, gh = getLabelSizeHint(lbl)
    if gw ~= h.image.width or gh ~= h.image.height then ok = false end
  end
  if ok == false then
    echo(lbl, " Podgląd niedostępny — plik: " .. tostring(overlayPath))
  end
  -- "Otwórz poza Mudletem": dodatek natywny BEZ odpowiednika dg/www
  -- (w przegladarce obraz juz jest w przegladarce; openUrl istnieje
  -- tylko po stronie klienta). Otwiera kanoniczna kopie w przegladarce
  -- systemowej; zoom zostaje otwarty. Etykieta ze wspolnego zrodla
  -- (UI_TEXTS), fallback kanoniczny jak w guardAccessibility.
  local extText = ui.UI_TEXTS and ui.UI_TEXTS.IMG_OPEN_EXTERNAL
    or "Otwórz poza Mudletem"
  local EW, EH = 160, 22
  local ext = ensureLabel(zone, WIN .. "/imgprev/external",
    winW - EW - 12, winH - EH - 12, EW, EH, extText,
    qssLabel(TOK.text, TOK.surface2,
      "border: 1px solid " .. TOK.border .. ";"))
  setLabelToolTip(ext, "Otwiera obraz w przegladarce systemowej")
  setLabelClickCallback(ext, function()
    if openUrl then pcall(openUrl, "file://" .. overlayPath) end
  end)
  imgPreviewPath = overlayPath
  return true
end

-- Podglad obrazu na zadanie (UI-D10) przez model: otwarcie zoomu
-- (closeTransientLayers w modelu) i przemalowanie zamknietych warstw.
function M.previewImage(h)
  if not h or not h.image or not h.image.path then return end
  if ui.openZoom and ui.openZoom(h) then
    M.repaint()
  end
end

M.closeImagePreview = function()
  if ui.closeZoom then ui.closeZoom() end
end

-- =================== Malowanie: kompozer + status ===================

local CMD_COMPOSER = WIN .. "/composer/input"
local CMD_VOS_CAPTION = WIN .. "/vos/caption"
local CMD_IMGPATH = WIN .. "/imgpath/input"
local CMD_IOS_CAPTION = WIN .. "/ios/caption"
local CMD_FORM_NAME = WIN .. "/form/name"
local CMD_FORM_GEN = WIN .. "/form/gen"
local CMD_FORM_DAT = WIN .. "/form/dat"
local CMD_EMOJI_Q = WIN .. "/emoji/query"

function readCmd(name)
  -- Mirror ma pierwszenstwo: setCmdLineAction czysci pole po Enterze,
  -- wiec getCmdLine zwrociloby "" mimo wpisanej wartosci.
  local m = formMirror[name]
  if type(m) == "string" and m ~= "" then return m end
  if getCmdLine then
    local ok, t = pcall(getCmdLine, name)
    if ok and type(t) == "string" and t ~= "" then return t end
  end
  return m or ""
end

local function submitComposer(text)
  -- MP-04/1: linia komend jest czyszczona dopiero po zaakceptowanej
  -- wysylce. Przy odmowie/wyjatku szkic zostaje: Mirror (i Mudlet przy
  -- setCmdLineAction) zjada tekst linii przy Enterze, wiec puste pole
  -- dostaje szkic z powrotem przez appendCmdLine.
  local draft = text or readCmd(CMD_COMPOSER)
  _G.composerText = draft
  ui.onComposerInput()
  local sentOk, _, accepted = pcall(ui.sendText)
  if not sentOk then accepted = false end
  if accepted then
    clearCmdLine(CMD_COMPOSER)
  else
    -- getCmdLine jest opcjonalne (natywnie nil — Mirror/Mudlet zjadaja
    -- tekst linii przy Enterze); brak odczytu = puste pole = przywroc.
    local lineNow = ""
    if getCmdLine then
      local okR, t = pcall(getCmdLine, CMD_COMPOSER)
      if okR and type(t) == "string" then lineNow = t end
    end
    if lineNow == "" and draft ~= "" and appendCmdLine then
      appendCmdLine(CMD_COMPOSER, draft)
    end
  end
  M.repaint()
end

-- Wskaznik odliczania IoS (MP-08/2) tyka poza repaintem klikniec;
-- paintComposer siedzi przed definicja, wiec forward declaration.
local scheduleVosRepaint
local function paintComposer(x0, y, w)
  local zone = "comp"
  hideZone(zone)
  local c = ui.activeContact
  if not c then return end
  local x = x0 + 4
  -- Do: (multicast; telepatia zawsze 1:1 — picker zablokowany, UI-v3 7.2)
  local bearer = c.bearer or "szept"
  local doBtn = ensureLabel(zone, WIN .. "/comp/do", x, y + 4, 34, 22, "Do:",
    qssButton(bearer == "telepatia" and TOK.textDim or TOK.text, TOK.surface))
  setLabelToolTip(doBtn, bearer == "telepatia"
    and "Telepatia jest 1:1 — wysyłka do wielu odbiorców działa tylko szeptem"
    or "Wybierz odbiorców (multicast)")
  if bearer ~= "telepatia" then
    setLabelClickCallback(doBtn, function()
      ui.onComposerEvent("do-toggle")
      M.repaint()
    end)
  end
  x = x + 40
  local encOn = c.encryptOut ~= false
  local enc = ensureLabel(zone, WIN .. "/comp/enc", x, y + 4, 76, 22,
    (encOn and "[x] " or "[ ] ") .. "Szyfruj",
    qssButton(encOn and TOK.accent or TOK.textDim, TOK.surface))
  setLabelToolTip(enc, "Szyfruj szepty (per rozmowa)")
  setLabelClickCallback(enc, function()
    ui.onEncryptCheckChange(c, not encOn)
    M.repaint()
  end)
  x = x + 82
  -- F4/D6: checkbox "Enter wysyla" obok "Szyfruj" (dg 8364-8372 /
  -- www panel 987-989), globalny pref; klik przełącza i przemalowuje.
  local ensOn = ui.loadEnterSends and ui.loadEnterSends() or false
  local ens = ensureLabel(zone, WIN .. "/comp/enter", x, y + 4, 88, 22,
    (ensOn and "[x] " or "[ ] ")
      .. (ui.UI_TEXTS and ui.UI_TEXTS.ENTER_SENDS or "Enter wysyła"),
    qssButton(ensOn and TOK.accent or TOK.textDim, TOK.surface))
  setLabelClickCallback(ens, function()
    ui.saveEnterSends(not ensOn)
    M.repaint()
  end)
  x = x + 94
  local bw = 26
  local sendW = 64
  local cmdW = w - (x - x0) - bw * 2 - sendW - 16
  ensureCmdLine(zone, CMD_COMPOSER, x, y + 4, cmdW, 22,
    "QPlainTextEdit{ color: " .. TOK.text .. "; background-color: "
    .. TOK.surface .. "; border: 1px solid " .. TOK.border .. "; }")
  if not M._composerActionSet then
    M._composerActionSet = true
    setCmdLineAction(CMD_COMPOSER, function(text)
      -- F4/D6: "Enter wysyla" (dg 8553-8564 / www 4388-4396) — sam Enter
      -- wysyla iff enterSends; off = Enter bez wysylki, tekst zostaje.
      if ui.loadEnterSends and not ui.loadEnterSends() then return end
      submitComposer(type(text) == "string" and text or nil)
    end)
  end
  x = x + cmdW + 4
  -- 4.0.9 pkt 2 (rp index.ts:3020-3029): emoji jedzie wylacznie po
  -- szyfrze — gate jak Wyslij (canSend = kontakt + (sparowany lub
  -- jawny tryb); busy nie istnieje w porcie — wysylki synchroniczne)
  -- plus encOn: zwyklym szeptem emoji nie dojdzie.
  local cE = ui.activeContact
  local encOn = cE == nil or cE.encryptOut ~= false
  -- session.active w maszynie wire.lua to closure; atrapy testowe
  -- ustawiaja boolean (jak getter JS w rp)
  local sessA = cE and cE.machine and cE.machine.session
    and cE.machine.session.active or nil
  local pairedE = cE ~= nil and cE.machine ~= nil
    and cE.machine.state == "sparowany"
    and ((type(sessA) == "function" and sessA()) or sessA == true)
  local canSendE = cE ~= nil and (pairedE or not encOn)
  local emojiEnabled = canSendE and encOn
  local em = ensureLabel(zone, WIN .. "/comp/emoji", x, y + 4, bw, 22, nil,
    qssButton(emojiEnabled and TOK.text or TOK.textDim, TOK.surface))
  paintIcon(em, "smile", "dim", 16,
    qssButton(emojiEnabled and TOK.text or TOK.textDim, TOK.surface)
    .. " QLabel{ font-size: 13px; }")
  setLabelToolTip(em, not canSendE
    and "Emoji wymagają szyfrowania — sparuj kontakt, aby używać"
    or (not encOn
      and "Emoji działają tylko przy szyfrowaniu — włącz „Szyfruj szepty”"
      or "Wstaw emoji"))
  -- callback zawsze (Mudlet: label trzyma stary callback, gdy go nie
  -- nadpisac) — gate wewnatrz, jak disabled w rp
  setLabelClickCallback(em, function()
    if not emojiEnabled then return end -- 4.0.9: gate jak toolEmoji.disabled
    ui.onComposerEvent("emoji-toggle")
    M.repaint()
  end)
  x = x + bw + 2
  -- MP-08/2 (MP-PARITY-064..077): wskaznik odliczania cooldownu IoS
  -- na przycisku obrazu (norma: span arkszept-img-cd z cdTxt). Pusty
  -- tekst przy braku cooldownu; tooltip bramki z biezacym odliczaniem.
  local iosLeft = 0
  if type(ui.iosCdText) == "function" then
    -- viewState gwarantuje liczbe (iosCooldownLeft z logiki lub 0),
    -- wiec dodatkowy fallback "or 0" byl martwa galazia — usuniety
    -- zgodnie z precedensem MP-06/2 (pokrycie wykrylo).
    iosLeft = ui.viewState().iosCooldownLeft
  end
  local iosCd = iosLeft > 0 and ui.iosCdText(iosLeft) or ""
  -- Norma pokazuje cdTxt ZAMIAST ikony. resetBackgroundImage w Mudlet
  -- 5.1.1 nie zdejmuje rastra z setBackgroundImage (dowod natywny:
  -- ios_label_experiment zostawil ikone mimo echo+reset), wiec ikona
  -- i odliczanie to dwie nakladajace sie etykiety przelaczane
  -- show/hideWindow — jedyna zdeterminizowana przelaczka w 5.1.1.
  local im = ensureLabel(zone, WIN .. "/comp/img", x, y + 4, bw, 22, "",
    qssButton(TOK.text, TOK.surface))
  -- Padding 2px 6px z qssButton zostawilby w 26px etykiecie tylko 14px
  -- na tekst ("1:45" ma ~21px) i ucinal ostatnia cyfre — odliczenanie
  -- ma padding 2px 1px, inaczej identyczny wyglad guzika.
  local imcd = ensureLabel(zone, WIN .. "/comp/imgcd", x, y + 4, bw, 22,
    iosCd, qssButton(TOK.text, TOK.surface)
      .. " QLabel{ font-size: 10px; padding: 2px 1px; }")
  local imgClick = function()
    ui.onComposerEvent("img-pick")
    M.repaint()
  end
  setLabelClickCallback(im, imgClick)
  setLabelClickCallback(imcd, imgClick)
  setLabelToolTip(im, iosCd ~= ""
    and ("Obraz można wysyłać co 120 s — odczekaj " .. iosCd)
    or "Przygotuj obraz — konwersja i podgląd przed wysyłką")
  setLabelToolTip(imcd, "Obraz można wysyłać co 120 s — odczekaj " .. iosCd)
  if iosCd == "" then
    paintIcon(im, "image", "dim", 16,
      qssButton(TOK.text, TOK.surface) .. " QLabel{ font-size: 13px; }")
    showWindow(im)
    hideWindow(imcd)
  else
    echo(imcd, iosCd)
    hideWindow(im)
    showWindow(imcd)
  end
  x = x + bw + 4
  -- MP-09 F4 (#8/#9): ikona TTL w rzedzie narzedzi kompozera 1:1 z dg
  -- U2/UI-v3 pkt 7 (ttlBtn index.ts L7649, montaz w composerRow L7892;
  -- www 1062-1072). Zegar otwiera widok presetow — bramki jak w
  -- openTtlView (kontakt, guard formy, brak nagrywania); tooltip
  -- jak www 3305 przy wylaczonym szyfrowaniu.
  local ttlB = ensureLabel(zone, WIN .. "/comp/ttl", x, y + 4, bw, 22, "",
    qssButton(TOK.text, TOK.surface))
  paintIcon(ttlB, "clock", "dim", 16,
    qssButton(TOK.text, TOK.surface) .. " QLabel{ font-size: 13px; }")
  setLabelToolTip(ttlB, encOn
    and "Znikające wiadomości — wybierz czas"
    or "Znikające wiadomości wymagają szyfrowania — włącz „Szyfruj szepty”")
  setLabelClickCallback(ttlB, function()
    if ui.openTtlView then ui.openTtlView() end
    M.repaint()
  end)
  x = x + bw + 2
  local send = ensureLabel(zone, WIN .. "/comp/send", x, y + 4, sendW, 22,
    "Wyślij", qssButton(TOK.bg, TOK.accent))
  setLabelClickCallback(send, function() submitComposer() end)
  -- Odliczanie IoS ma tykac co sekunde tak jak wskazniki VoS.
  if iosLeft > 0 and scheduleVosRepaint then scheduleVosRepaint() end
end

-- VoS ma osobny wiersz, aby mikrofon i plik nie zabieraly szerokosci polu
-- tekstowego. Podglad doklada wlasna sekcje dopiero po przygotowaniu PCM.
function scheduleVosRepaint()
  if vosTimerActive or type(tempTimer) ~= "function" then return end
  vosTimerActive = true
  tempTimer(0.25, function()
    vosTimerActive = false
    if not attached or not winCreated or not M.isOpen() then return end
    local state = ui.viewState()
    if state.vosRecording or state.vosPreparing
        or (state.vosCooldownLeft or 0) > 0
        or (state.iosCooldownLeft or 0) > 0 then
      M.repaint()
    end
  end)
end

local function paintVos(x0, y, w, vs)
  local zone = "vos"
  hideZone(zone)
  if not ui.activeContact then return end
  local cooldown = math.max(0, math.ceil((vs.vosCooldownLeft or 0) / 1000))
  local blocked = cooldown > 0
  local micW = w >= 300 and 94 or 78
  local audioW = w >= 300 and 90 or 72
  local x = x0 + 4
  -- MP-HOST-006: etykieta PTT z aktualnego bindu (formatVoiceBind 1:1
  -- z normy; "brak" przy braku zapisu), nie sztywne F5.
  local voiceBindLabel = ui.formatVoiceBind(ui.loadVoiceBind())
  local mic = ensureLabel(zone, WIN .. "/comp/mic", x, y + 3, micW, 24,
    vs.vosRecording and "■ Stop"
      or (ui.loadVoicePtt() and ("PTT " .. voiceBindLabel) or "🎙 Mikrofon"),
    qssButton(vs.vosRecording and TOK.danger
      or (blocked and TOK.textDim or TOK.text), TOK.surface))
  -- blocked == true gwarantuje dodatni numer vosCooldownLeft (guard
  -- wylicza blocked z tej samej wartosci), wiec tu nie ma fallbacku.
  setLabelToolTip(mic, blocked
    and ui.vosCooldownTip(vs.vosCooldownLeft)
    or (ui.loadVoicePtt()
      and ("Mysz przełącza nagrywanie; " .. voiceBindLabel
        .. " działa jako push-to-talk")
      or "Rozpocznij lub zakończ nagrywanie mikrofonem"))
  setLabelClickCallback(mic, function()
    ui.vosToggleRecording()
    M.repaint()
  end)
  x = x + micW + 4
  local audio = ensureLabel(zone, WIN .. "/comp/audio", x, y + 3,
    audioW, 24, "Plik audio",
    qssButton(blocked and TOK.textDim or TOK.text, TOK.surface))
  setLabelToolTip(audio, blocked
    and ui.vosCooldownTip(vs.vosCooldownLeft)
    or "Wybierz plik audio do obowiązkowego podglądu")
  setLabelClickCallback(audio, function()
    if (ui.viewState().vosCooldownLeft or 0) > 0 then
      ui.vosProcessFile(nil) -- wspolny komunikat cooldown, bez otwierania dialogu
    elseif type(invokeFileDialog) ~= "function" then
      ui.setStatus("Wybór pliku audio nie jest dostępny")
    else
      local path = invokeFileDialog(true, "Wybierz plik audio")
      if type(path) == "string" and path ~= "" then ui.vosProcessFile(path) end
    end
    M.repaint()
  end)
  x = x + audioW + 4

  if vs.vosRecording and not vosRecordingSince then
    vosRecordingSince = os.time()
  elseif not vs.vosRecording then
    vosRecordingSince = nil
  end
  local statusText = "VoS: podgląd przed wysyłką"
  if vs.vosRecording then
    -- MP-HOST-005: kropka + czas m:ss bez dodatkowej etykiety (norma:
    -- www panel recBar = rec-dot + rec-time; UI-D11: tempTimer 250 ms).
    local elapsed = math.max(0, os.time() - (vosRecordingSince or os.time()))
    statusText = string.format("● %d:%02d",
      math.floor(elapsed / 60), elapsed % 60)
  elseif vs.vosPreparing then
    statusText = "Przygotowywanie podglądu…"
  elseif blocked then
    statusText = "VoS: odczekaj " .. cooldown .. " s"
  elseif vs.vosPreview then
    statusText = "Podgląd gotowy — nic nie wysłano"
  end
  local status = ensureLabel(zone, WIN .. "/vos/status", x, y + 3,
    math.max(50, x0 + w - 4 - x), 24, statusText,
    qssLabel(vs.vosRecording and TOK.danger or TOK.textDim, TOK.bg,
      "font-size: 11px;"))
  setLabelToolTip(status, statusText)

  local preview = vs.vosPreview
  if preview then
    local lg = logicMod()
    local info = lg and lg.voiceLabelText
      and lg.voiceLabelText(preview.durationMs, preview.caption)
      or "wiadomość głosowa"
    if preview.sourceName then info = preview.sourceName .. " · " .. info end
    local infoLabel = ensureLabel(zone, WIN .. "/vos/info", x0 + 4, y + 30,
      w - 8, 18, info, qssLabel(TOK.text, TOK.bg, "font-size: 11px;"))
    setLabelToolTip(infoLabel, info)

    ensureCmdLine(zone, CMD_VOS_CAPTION, x0 + 4, y + 50, w - 8, 22,
      "QPlainTextEdit{ color: " .. TOK.text .. "; background-color: "
      .. TOK.surface .. "; border: 1px solid " .. TOK.border .. "; }")
    if vosCaptionPreview ~= preview then
      vosCaptionPreview = preview
      formMirror[CMD_VOS_CAPTION] = preview.caption or ""
      clearCmdLine(CMD_VOS_CAPTION)
      if appendCmdLine and preview.caption and preview.caption ~= "" then
        appendCmdLine(CMD_VOS_CAPTION, preview.caption)
      end
    end
    if not created[CMD_VOS_CAPTION .. "/act"] then
      created[CMD_VOS_CAPTION .. "/act"] = true
      setCmdLineAction(CMD_VOS_CAPTION, function(text)
        formMirror[CMD_VOS_CAPTION] = type(text) == "string" and text or ""
        local ok, err = ui.vosSetCaption(formMirror[CMD_VOS_CAPTION])
        if not ok and err then ui.setStatus(err.message or tostring(err)) end
        M.repaint()
      end)
    end

    local bx = x0 + 4
    local codecId = preview.dietPath and 6 or 0
    local play = ensureLabel(zone, WIN .. "/vos/play", bx, y + 74, 76, 24,
      "Odsłuch", qssButton(TOK.text, TOK.surface2))
    setLabelToolTip(play, "Odsłuchaj dokładny wariant kodeka; to nie wysyła wiadomości")
    setLabelClickCallback(play, function()
      local ok, err = ui.vosPreviewPlay(codecId)
      if not ok and err then ui.setStatus(err.message or tostring(err)) end
      M.repaint()
    end)
    bx = bx + 82
    local send = ensureLabel(zone, WIN .. "/vos/send", bx, y + 74, 86, 24,
      "Wyślij VoS", qssButton(TOK.bg, TOK.accent))
    setLabelToolTip(send, "Świadomie zaakceptuj podgląd i wyślij wiadomość głosową")
    setLabelClickCallback(send, function()
      ui.sendVosPreview()
      M.repaint()
    end)
    bx = bx + 92
    local cancel = ensureLabel(zone, WIN .. "/vos/cancel", bx, y + 74, 66, 24,
      "Anuluj", qssButton(TOK.text, TOK.surface2))
    setLabelToolTip(cancel, "Usuń podgląd bez wysyłania")
    setLabelClickCallback(cancel, function()
      ui.cancelVosPreview()
      M.repaint()
    end)
  else
    vosCaptionPreview = nil
    formMirror[CMD_VOS_CAPTION] = nil
  end
  if vs.vosRecording or vs.vosPreparing or blocked then scheduleVosRepaint() end
end

local function paintStatus(y)
  local zone = "status"
  hideZone(zone)
  local st = ui.status and ui.status.text or ""
  -- U3 (UI-D15): pasek statusu jako smuga surface, spójna z topbarem.
  local lbl = ensureLabel(zone, WIN .. "/status/text", 4, y, winW - 8,
    STATUS_H - 2, st,
    qssLabel(TOK.textDim, TOK.surface, "font-size: 11px;"))
  if st ~= "" then setLabelToolTip(lbl, st) end
end

-- =================== Overlaye (UI-D12: warstwy w oknie panelu) ===================

local function overlayBack(zone, x0, y0, closeFn, title, backTip)
  local back = ensureLabel(zone, WIN .. "/" .. zone .. "/back", x0 + 4, y0 + 4,
    24, 24, nil, qssButton(TOK.text, TOK.bg))
  paintIcon(back, "arrow-back", "dim", 16,
    qssButton(TOK.text, TOK.bg) .. " QLabel{ font-size: 14px; }")
  setLabelToolTip(back, backTip or "Wróć")
  setLabelClickCallback(back, function() closeFn() M.repaint() end)
  ensureLabel(zone, WIN .. "/" .. zone .. "/title", x0 + 34, y0 + 4,
    winW - 60, 24, title, qssLabel(TOK.text, TOK.bg, "font-weight: bold;"))
end

-- --- Menu rozmowy (⋮) + potwierdzenia (host-side Tak/Nie) ---

-- MP-09 F4 (#10): wylacznie akcje menu rozmowy 1:1 z dg U2/UI-v3 —
-- pair/reset-notify maja drogi banera (ui.onAction wprost), ttl ikone
-- w kompozerze, bearer chip w naglowku, add stope listy (ich obsluga
-- nie przechodzi juz przez menu).
local function execMenuAction(c, action)
  local lg = logicMod()
  if action == "settings" then ui.openSettingsView()
  elseif action == "sas" then ui.openSasView(c)
  elseif action == "wipe" then
    if lg and lg.doWipeHistory then lg.doWipeHistory(c) end
  elseif action == "unpair" then ui.onAction(c, "unpair")
  elseif action == "edit" then ui.setInlineMode("edit")
  elseif action == "delete-contact" then ui.deleteActiveContact()
  elseif action == "help" then ui.openHelp()
  end
end

local function paintMenu(x0, y0, w, h)
  local zone = "menu"
  hideZone(zone)
  local c = ui.activeContact
  local y = y0 + 4
  if pendingConfirm then
    ensureLabel(zone, WIN .. "/menu/confirm", x0 + 8, y, w - 16, 22,
      ui.MENU_CONFIRM_TEXT, qssLabel(TOK.text, TOK.surface2, "font-size: 12px;"))
    local yes = ensureLabel(zone, WIN .. "/menu/yes", x0 + 8, y + 26, 70, 22,
      "Tak", qssButton(TOK.bg, TOK.danger))
    setLabelToolTip(yes, "Potwierdź akcję") -- dg 4188
    setLabelClickCallback(yes, function()
      local action = pendingConfirm
      pendingConfirm = nil
      if c then
        execMenuAction(c, action)
      end
      ui.closeMenu()
      M.repaint()
    end)
    local no = ensureLabel(zone, WIN .. "/menu/no", x0 + 84, y + 26, 70, 22,
      "Nie", qssButton(TOK.text, TOK.surface2))
    setLabelToolTip(no, "Anuluj") -- dg 4189
    setLabelClickCallback(no, function()
      pendingConfirm = nil
      M.repaint()
    end)
    return
  end
  -- Pozycje "tylko sparowane" pomijane jak w HTML (ui.menuItemVisible —
  -- norma renderMenu: obie pozycje UNPAIR tylko gdy paired || c.desync).
  -- Norma trzyma menu z overflow-y:auto; etykiety nie skroluja, wiec przy
  -- zbyt niskiej strefie pasek zageszcza sie zamiast gubic pozycje
  -- (typowe okna: pasek 30 bez zmian).
  local visible = 0
  for _, item in ipairs(ui.MENU_ITEMS) do
    if ui.menuItemVisible == nil or ui.menuItemVisible(item, c) then
      visible = visible + 1
    end
  end
  local pitch = 30
  local rowH = 26
  if visible * pitch + 8 > h then
    pitch = math.max(20, math.floor((h - 8) / math.max(visible, 1)))
    rowH = math.max(18, pitch - 2)
  end
  for _, item in ipairs(ui.MENU_ITEMS) do
    if ui.menuItemVisible == nil or ui.menuItemVisible(item, c) then
      if y + rowH + 2 > y0 + h then break end
      local name = WIN .. "/menu/" .. item.action
      local danger = item.confirm == true
      -- MP-04/5 (www renderMenu 1449-1457, W3e/W22): pozycja wylaczona
      -- (dostepnosc z modelu — ui.menuItemEnabled) = przygaszony tekst,
      -- kanoniczny komentarz blokady i BRAK callbacku (kontrolka martwa
      -- jak disabled w DOM; semantyczny gate siedzi w openSettingsView).
      local enabled = ui.menuItemEnabled == nil
        or ui.menuItemEnabled(item, c)
      local btn = ensureLabel(zone, name, x0 + 8, y, w - 16, rowH, item.label,
        qssButton(danger and TOK.danger
          or (enabled and TOK.text or TOK.textDim), TOK.surface))
      -- dg 4233-4289: tooltipy pozycji z modelu (ui.MENU_TOOLTIPS);
      -- wipe przy wylaczonym szyfrowaniu zostaje bramkowany (G1, port);
      -- pozycje spoza dg (pair/reset-notify/bearer/add) bez tooltipu
      local tip = ui.MENU_TOOLTIPS and ui.MENU_TOOLTIPS[item.action] or nil
      if item.action == "wipe" and c and c.encryptOut == false then
        tip = "Wymaga włączonego szyfrowania — włącz „Szyfruj szepty”"
      end
      if not enabled then
        tip = ui.SETTINGS_RECORDING_TEXT
          or "Ustawienia — dostępne po zakończeniu nagrywania"
      end
      if tip then setLabelToolTip(btn, tip) end
      -- Callback zawsze podpiety: wylaczona pozycja dostaje no-op (Mudlet
      -- nie ma API kasujacego callback — stary callback przezywalby
      -- repaint i kontrolka bylaby zywa mimo wylaczenia).
      if enabled then
      setLabelClickCallback(btn, function()
        if item.confirm then
          pendingConfirm = item.action
        else
          execMenuAction(c, item.action)
          ui.closeMenu()
        end
        M.repaint()
      end)
      else
      setLabelClickCallback(btn, function() end)
      end
      y = y + pitch
    end
  end
end

-- --- Menu nosnika (sesyjne, W3a) ---

local function paintBearerMenu(x0, y0, w)
  local zone = "bearer"
  hideZone(zone)
  local c = ui.activeContact
  if not c then return end
  local eff = c.bearer or "szept"
  local y = y0 + 4
  for _, opt in ipairs({ "telepatia", "szept" }) do
    local label = opt == "telepatia" and "Telepatia" or "Szept"
    local btn = ensureLabel(zone, WIN .. "/bearer/" .. opt, x0 + 8, y,
      w - 16, 26, (eff == opt and "● " or "○ ") .. label,
      qssButton(TOK.text, TOK.surface))
    setLabelToolTip(btn, "Nośnik wychodzący dla " .. c.name .. ": " .. opt)
    setLabelClickCallback(btn, function()
      ui.onBearerPick(opt)
      M.repaint()
    end)
    y = y + 30
  end
end

-- --- Podglad TTL (F9) ---

local function paintTtlView(x0, y0, w)
  local zone = "ttl"
  hideZone(zone)
  local c = ui.activeContact
  if not c then return end
  overlayBack(zone, x0, y0, function() ui.closeTtlView() end,
    "Znikające wiadomości")
  local lg = logicMod()
  local current = lg and lg.loadTtlSec and lg.loadTtlSec(c.name) or 0
  if not current then current = 0 end
  ensureLabel(zone, WIN .. "/ttl/cap", x0 + 8, y0 + 34, w - 16, 20,
    "Nowe wiadomości znikają po wybranym czasie od odczytania.",
    qssLabel(TOK.textDim, TOK.bg, "font-size: 11px;"))
  local y = y0 + 58
  for _, preset in ipairs(ui.TTL_PRESETS) do
    local lbl = ui.TTL_LABELS[preset]
    local cur = current == preset
    local btn = ensureLabel(zone, WIN .. "/ttl/" .. preset, x0 + 8, y,
      w - 16, 26, (cur and "● " or "○ ") .. lbl,
      qssButton(cur and TOK.accent or TOK.text, TOK.surface))
    setLabelToolTip(btn, preset == 0 and "Wiadomości nie znikają"
      or "Nowe wiadomości znikają po czasie: " .. string.lower(lbl))
    setLabelClickCallback(btn, function()
      ui.onTtlPresetClick(c, preset)
      M.repaint()
    end)
    y = y + 30
  end
end

-- --- Ustawienia (W3b/U2) ---

local function paintSettingsView(x0, y0, w)
  local zone = "settings"
  hideZone(zone)
  overlayBack(zone, x0, y0, function()
    ui.closeSettingsView()
  end, "Ustawienia")
  local on = ui.loadVoiceAutoplay()
  local cb = ensureLabel(zone, WIN .. "/settings/autoplay", x0 + 8, y0 + 38,
    w - 16, 24, (on and "[x] " or "[ ] ") .. "Automatyczne odtwarzanie",
    qssButton(on and TOK.accent or TOK.text, TOK.surface))
  setLabelToolTip(cb, "Automatyczne odtwarzanie przychodzących wiadomości głosowych")
  setLabelClickCallback(cb, function()
    ui.onVoiceAutoplayChange(not on)
    M.repaint()
  end)
  ensureLabel(zone, WIN .. "/settings/bindh", x0 + 8, y0 + 70, w - 16, 20,
    "Bind nagrywania", qssLabel(TOK.text, TOK.bg, "font-weight: bold;"))
  -- F4/D1-D3: etykieta stanu — capture albo "Aktualny: " + format 1:1.
  -- Etykieta capture bez "Esc anuluje": goły Escape jest zarezerwowany
  -- w Mudlecie i nie daje się bindować (R2); anuluje ponowny klik.
  local captureOn = ui.voiceBindCapture and ui.voiceBindCapture() or false
  local bindLabel = captureOn
    and "Ustawianie — naciśnij kombinację klawiszy (klik anuluje)…"
    or ("Aktualny: " .. ui.formatVoiceBind(ui.loadVoiceBind()))
  ensureLabel(zone, WIN .. "/settings/bind", x0 + 8, y0 + 92, w - 16, 20,
    bindLabel, qssLabel(TOK.text, TOK.bg))
  ensureLabel(zone, WIN .. "/settings/bindhelp", x0 + 8, y0 + 112, w - 16, 16,
    "„" .. ui.VOICE_BIND_HELP .. "”",
    qssLabel(TOK.textDim, TOK.bg, "font-size: 11px;"))
  local setBtn = ensureLabel(zone, WIN .. "/settings/bindset", x0 + 8,
    y0 + 134, 96, 24, "Ustaw bind",
    qssButton(captureOn and TOK.accent or TOK.text, TOK.surface))
  setLabelToolTip(setBtn, ui.UI_TEXTS and ui.UI_TEXTS.BIND_SET_TIP or "")
  setLabelClickCallback(setBtn, function()
    M.startVoiceBindCapture()
    M.repaint()
  end)
  if ui.loadVoiceBind() then
    local clearBtn = ensureLabel(zone, WIN .. "/settings/bindclear",
      x0 + 112, y0 + 134, 110, 24,
      (ui.UI_TEXTS and ui.UI_TEXTS.BIND_CLEAR or "Wyczyść bind"),
      qssButton(TOK.text, TOK.surface))
    setLabelClickCallback(clearBtn, function()
      ui.saveVoiceBind(nil)
      M.applyVoiceBind()
      M.repaint()
    end)
  end
  local ptt = ui.loadVoicePtt()
  local pttBtn = ensureLabel(zone, WIN .. "/settings/ptt", x0 + 8, y0 + 166,
    w - 16, 26, (ptt and "[x] " or "[ ] ") .. "Tryb bindu: "
      .. (ptt and ui.VOICE_PTT_LABEL
        or (ui.UI_TEXTS and ui.UI_TEXTS.PTT_MODE_TOGGLE or "Przełącznik")),
    qssButton(ptt and TOK.accent or TOK.text, TOK.surface))
  setLabelToolTip(pttBtn, ui.UI_TEXTS and ui.UI_TEXTS.PTT_MODE_TIP or "")
  setLabelClickCallback(pttBtn, function()
    ui.saveVoicePtt(not ptt)
    M.repaint()
  end)
  ensureLabel(zone, WIN .. "/settings/ptt-help", x0 + 8, y0 + 196, w - 16, 34,
    "Mysz zawsze działa przełącznikowo. Zwolnienie PTT i utrata fokusu"
      .. " kończą nagrywanie.",
    qssLabel(TOK.textDim, TOK.bg, "font-size: 11px;"))
end

-- --- Pomoc ---

local function paintHelpView(x0, y0, w)
  local zone = "help"
  hideZone(zone)
  overlayBack(zone, x0, y0, function() ui.closeHelp() end, "Pomoc")
  ensureLabel(zone, WIN .. "/help/text", x0 + 8, y0 + 38, w - 16, 60,
    "ArkSzept szyfruje treść od Ciebie do rozmówcy. "
      .. "Serwer gry przenosi tylko zaszyfrowaną ramkę.",
    qssLabel(TOK.text, TOK.bg, "font-size: 12px;"))
end

-- --- SAS (weryfikacja odcisku) ---

local function paintSasView(x0, y0, w)
  local zone = "sas"
  hideZone(zone)
  local c = ui.activeContact
  overlayBack(zone, x0, y0, function() ui.closeSasView() end, "Weryfikacja",
    "Wróć do rozmowy") -- dg 3224
  -- dg 3235: sasFromFp8(fp8) — fp8 to tablica bajtow (stary kod
  -- konkatenowal tablice i crashowal); pcall na wypadek braku fp8
  local sas = "........"
  local verified = false
  if c and c.machine then
    verified = c.machine.verified == true
    local okW, wire = pcall(require, "arkszept.wire")
    if okW and type(wire) == "table" and type(wire.sasFromFp8) == "function"
        and c.machine.fp8 ~= nil then
      local okS, s = pcall(wire.sasFromFp8, c.machine.fp8)
      if okS and type(s) == "string" then sas = s end
    end
  end
  ensureLabel(zone, WIN .. "/sas/fp", x0 + 8, y0 + 40, w - 16, 24, sas,
    qssLabel(TOK.text, TOK.bg, "font-family: monospace; font-size: 16px;"))
  -- caption 1:1 z dg (3240-3241)
  ensureLabel(zone, WIN .. "/sas/cap", x0 + 8, y0 + 70, w - 16, 20,
    verified and "Kod bezpieczeństwa zweryfikowany."
      or "Porównaj kod z rozmówcą poza grą — zgodność potwierdza"
        .. " poufność połączenia.",
    qssLabel(TOK.textDim, TOK.bg, "font-size: 11px;"))
  -- CTA tylko dla niezweryfikowanego (dg 3244); klik = doVerifyClick
  -- (dg 4612-4617): markVerified + status, bez kasowania desync
  if not verified then
    local btn = ensureLabel(zone, WIN .. "/sas/ok", x0 + 8, y0 + 96, 180, 26,
      ui.SAS_CONFIRM, qssButton(TOK.bg, TOK.ok))
    setLabelToolTip(btn, "Potwierdź, że kody zgadzają się u obu stron")
    setLabelClickCallback(btn, function()
      if c then ui.onAction(c, "confirm-sas") end
      ui.closeSasView()
      M.repaint()
    end)
  end
end

-- --- Formularze kontaktu (add/edit; pola przez cmdline + mirror) ---
-- Brak zdarzen klawiatury dla cmdline (UI-MUDLET §4): tekst pola trafia
-- do mirrora na Enter w tym polu; [Dodaj]/[Zapisz] czyta mirror
-- (albo getCommandLine na 4.15+). To odchylenie platformowe udokumentowane
-- w UI-MUDLET (brak sysCommandLineEvent), zachowanie zapisu 1:1.

-- F6/E1: zgłoszenie wartosci formy do ui (dirty liczy sie jednozrodlowo
-- po stronie ui, jak w normie). Mirror pusty przy edycji = pola jeszcze
-- nietknięte — zgłaszamy wartosci zapisane, zeby swieza forma nie była
-- falsely brudna (R4: mirror od ostatniego Entera w polu).
local function reportFormValues(mode)
  ui.setInlineValues(mode, {
    name = formMirror[CMD_FORM_NAME] or "",
    genitive = formMirror[CMD_FORM_GEN] or "",
    dative = formMirror[CMD_FORM_DAT] or "",
  })
end

local function paintForm(x0, y0, w, mode)
  local zone = "form"
  hideZone(zone)
  local c = ui.activeContact
  local isEdit = mode == "edit"
  -- F6/E1+R4: mirror edycji startuje od wartosci zapisanych (pola jeszcze
  -- nietknięte nie sa brudne); potem biezace wartosci trafiaja do ui.
  if isEdit then
    if formMirror[CMD_FORM_GEN] == nil then
      formMirror[CMD_FORM_GEN] = c and c.genitive or ""
    end
    if formMirror[CMD_FORM_DAT] == nil then
      formMirror[CMD_FORM_DAT] = c and c.dative or ""
    end
  end
  reportFormValues(mode)
  -- F6/E2: guard niezapisanych zmian 1:1 z norma (www showFormGuard
  -- 1462-1500) — pasek „Masz niezapisane zmiany." + Zapisz/Odrzuć/Wróć
  -- zamiast dawnego Tak/Nie „Na pewno?" (wektor regresji R1).
  if ui.guardActive() then
    overlayBack(zone, x0, y0, function()
      ui.removeInlineGuard()
      M.repaint()
    end, isEdit and "Edycja kontaktu" or "Dodaj kontakt")
    -- Kanoniczny lancuch dostepnosci normy (aria-label) zastapiony
    -- natywnie tooltipem — UI-MUDLET.md: brak ARIA na labelach. Etykieta
    -- czytana z deskryptora modelu (MP-PARITY-132); fallback kanoniczny,
    -- gdy deskryptor nie dostarcza ariaLabel (straz typu, stara atrapa).
    local guardA11y = ui.guardAccessibility and ui.guardAccessibility()
      or nil
    local guardA11yLabel = guardA11y and guardA11y.ariaLabel or nil
    local guardBar = ensureLabel(zone, WIN .. "/form/guard",
      x0 + 8, y0 + 40, w - 16, 22,
      "Masz niezapisane zmiany.",
      qssLabel(TOK.text, TOK.surface2, "font-size: 12px;"))
    setLabelToolTip(guardBar, tostring(guardA11yLabel
      or "Niezapisane zmiany"))
    local save = ensureLabel(zone, WIN .. "/form/guard-save", x0 + 8, y0 + 66,
      70, 22, "Zapisz", qssButton(TOK.bg, TOK.accent))
    setLabelToolTip(save, "Zapisz formularz i kontynuuj")
    setLabelClickCallback(save, function()
      -- norma: submit aktywnego formularza; sukces (forma sama sie
      -- zamknęła) -> akcja odlozona; porażka walidacji -> guard znika,
      -- forma z błędami zostaje.
      local a = ui.guardAction()
      local okR, err
      if isEdit then
        okR, err = ui.submitEditForm(c, readCmd(CMD_FORM_GEN),
          readCmd(CMD_FORM_DAT))
      else
        okR, err = ui.submitAddForm(readCmd(CMD_FORM_NAME),
          readCmd(CMD_FORM_GEN), readCmd(CMD_FORM_DAT))
      end
      M._formError = okR and nil or err
      if okR then
        formMirror = {}
        ui.removeInlineGuard()
        if a then a() end
      else
        ui.removeInlineGuard()
      end
      M.repaint()
    end)
    local discard = ensureLabel(zone, WIN .. "/form/guard-discard",
      x0 + 84, y0 + 66, 70, 22, "Odrzuć", qssButton(TOK.bg, TOK.danger))
    setLabelToolTip(discard, "Porzuć niezapisane zmiany i kontynuuj")
    setLabelClickCallback(discard, function()
      local a = ui.guardAction()
      ui.discardInlineChanges()
      ui.cancelInline()
      ui.removeInlineGuard()
      formMirror = {}
      M._formError = nil
      if a then a() end
      M.repaint()
    end)
    local back = ensureLabel(zone, WIN .. "/form/guard-back", x0 + 160,
      y0 + 66, 70, 22, "Wróć", qssButton(TOK.text, TOK.surface2))
    setLabelToolTip(back, "Zostań przy formularzu")
    setLabelClickCallback(back, function()
      ui.removeInlineGuard()
      M.repaint()
    end)
    return
  end
  -- F6/E3: wsteczny guzik formy przez guardDirtyForm — brudno -> guard z
  -- odlozonym zamknięciem; czysto -> zamknij od razu.
  overlayBack(zone, x0, y0, function()
    local function leaveForm()
      ui.cancelInline()
      formMirror = {}
      M._formError = nil
      M.repaint()
    end
    if not ui.guardDirtyForm(leaveForm) then
      leaveForm()
    else
      M.repaint()
    end
  end, isEdit and ("Edycja: " .. (c and c.name or "") .. " (imię bez zmian)")
    or "Dodaj kontakt")
  local y = y0 + 40
  local css = "QPlainTextEdit{ color: " .. TOK.text .. "; background-color: "
    .. TOK.surface .. "; border: 1px solid " .. TOK.border .. "; }"
  local fields
  if isEdit then
    fields = {
      { key = CMD_FORM_GEN, ph = "Dopełniacz (kogo? czego?)", val = c and c.genitive or "" },
      { key = CMD_FORM_DAT, ph = "Celownik (komu? czemu?)", val = c and c.dative or "" },
    }
  else
    fields = {
      { key = CMD_FORM_NAME, ph = "Imię", val = "" },
      { key = CMD_FORM_GEN, ph = "Dopełniacz (kogo? czego?)", val = "" },
      { key = CMD_FORM_DAT, ph = "Celownik (komu? czemu?)", val = "" },
    }
  end
  for _, f in ipairs(fields) do
    ensureLabel(zone, f.key .. "/lbl", x0 + 8, y, w - 16, 16, f.ph,
      qssLabel(TOK.textDim, TOK.bg, "font-size: 10px;"))
    ensureCmdLine(zone, f.key, x0 + 8, y + 16, w - 16, 22, css)
    if not created[f.key .. "/act"] then
      created[f.key .. "/act"] = true
      setCmdLineAction(f.key, function(text)
        formMirror[f.key] = type(text) == "string" and text or ""
        clearCmdLine(f.key)
        reportFormValues(mode)
      end)
    end
    y = y + 44
  end
  local okBtn = ensureLabel(zone, WIN .. "/form/ok", x0 + 8, y + 4, 90, 24,
    isEdit and "Zapisz" or "Dodaj", qssButton(TOK.bg, TOK.accent))
  setLabelClickCallback(okBtn, function()
    local okR, err
    if isEdit then
      okR, err = ui.submitEditForm(c, readCmd(CMD_FORM_GEN), readCmd(CMD_FORM_DAT))
    else
      okR, err = ui.submitAddForm(readCmd(CMD_FORM_NAME), readCmd(CMD_FORM_GEN),
        readCmd(CMD_FORM_DAT))
    end
    if okR then
      formMirror = {}
    end
    M._formError = okR and nil or err
    M.repaint()
  end)
  local cancel = ensureLabel(zone, WIN .. "/form/cancel", x0 + 104, y + 4, 90,
    24, "Anuluj", qssButton(TOK.text, TOK.surface2))
  setLabelClickCallback(cancel, function()
    formMirror = {}
    M._formError = nil
    ui.cancelInline()
    M.repaint()
  end)
  if M._formError then
    ensureLabel(zone, WIN .. "/form/err", x0 + 8, y + 34, w - 16, 34,
      M._formError, qssLabel(TOK.danger, TOK.bg, "font-size: 11px;"))
  end
end

-- --- Panel emoji (U7c) ---

local function paintEmojiPanel(x0, y0, w, h)
  local zone = "emoji"
  hideZone(zone)
  ensureCmdLine(zone, CMD_EMOJI_Q, x0 + 4, y0 + 4, w - 8, 20,
    "QPlainTextEdit{ color: " .. TOK.text .. "; background-color: "
    .. TOK.surface .. "; border: 1px solid " .. TOK.border .. "; }")
  if not created[CMD_EMOJI_Q .. "/act"] then
    created[CMD_EMOJI_Q .. "/act"] = true
    setCmdLineAction(CMD_EMOJI_Q, function(text)
      -- Mirror/Mudlet (autoClear) zjadaja pole po Enterze, wiec zapytanie
      -- zapisujemy w formMirror (readCmd ma pierwszenstwo) — bez tego
      -- szukanie ginęłoby pod profilem z czyszczeniem linii (1:1 z www:
      -- pole zachowuje wartosc).
      formMirror[CMD_EMOJI_Q] = type(text) == "string" and text or ""
      ui.onComposerEvent("emoji-search", { q = type(text) == "string" and text or "" })
      M.repaint()
    end)
  end
  local query = ""
  do
    local okE, emoji = pcall(require, "arkszept.emoji")
    if not okE then return end
    local q = string.lower(string.gsub(readCmd(CMD_EMOJI_Q), "^%s*(.-)%s*$", "%1"))
    query = q
    local y = y0 + 28
    local colW = 26
    local perRow = math.max(1, math.floor((w - 8) / colW))
    local function grid(items, label)
      if y + 20 > y0 + h then return end
      ensureLabel(zone, WIN .. "/emoji/h/" .. label, x0 + 4, y, w - 8, 16,
        label, qssLabel(TOK.textDim, TOK.bg, "font-size: 10px;"))
      y = y + 18
      local col = 0
      -- MP-09 F2 (#4): indeks w nazwie komorki jest liczony po pozycjach
      -- (nie kolumnach) — przy perRow mniejszym niz sekcja drugi wiersz
      -- nadpisywal komorki "/0..k" pierwszego i glyphy znikaly/zamienialy
      -- sie (ukryte przez szerokie okno testowe 450px, norma 360px = 13
      -- kolumn obnazyla kolizje).
      local idx = 0
      for _, it in ipairs(items) do
        if y + colW > y0 + h then return end
        local ch = type(it) == "table" and it.ch or it
        local tip = type(it) == "table" and it.name or it
        local cell = ensureLabel(zone,
          WIN .. "/emoji/" .. label .. "/" .. idx, x0 + 4 + col * colW, y,
          colW, colW, ch,
          "QLabel{ color: " .. TOK.text .. "; background-color: " .. TOK.bg
          .. "; border: none; font-size: 14px; }"
          .. "QLabel:hover{ background-color: " .. hoverColor() .. "; }")
        setLabelToolTip(cell, tip)
        setLabelClickCallback(cell, function()
          ui.onComposerEvent("emoji-pick", { ch = ch })
          if appendCmdLine then appendCmdLine(CMD_COMPOSER, ch) end
          M.repaint()
        end)
        idx = idx + 1
        col = col + 1
        if col >= perRow then col = 0 y = y + colW end
      end
      if col > 0 then y = y + colW end
    end
    if q == "" then
      local recent = type(loadPrefs) == "function"
        and loadPrefs("arkszept.emoji_recent") or nil
      if type(recent) == "table" and #recent > 0 then
        grid(recent, "Ostatnie")
      end
    end
    for _, sec in ipairs(emoji.EMOJI_SECTIONS) do
      local items = sec.items
      if q ~= "" then
        items = {}
        for _, it in ipairs(sec.items) do
          if string.find(string.lower(it.name), q, 1, true) then
            items[#items + 1] = it
          end
        end
      end
      if #items > 0 then grid(items, sec.name) end
    end
  end
end

-- --- Picker odbiorcow multicast (U3) ---

-- MP-09 #7: stan przewijania checklisty odbiorcow (trwaly miedzy
-- przemalowaniami otwartego pickera — jak pozycja scrolla DOM w dg;
-- kasowany przy zamknieciu pickera / przejsciu na Biezacy kontakt).
local mcScrollOffset = 0

local function paintMcPicker(x0, y0, w, h)
  local zone = "mc"
  hideZone(zone)
  local vs = ui.viewState()
  local y = y0 + 4
  local c0 = ui.activeContact
  -- dg 5026-5070: radio obok siebie, z tooltipami
  local function radio(mode, label, tip, rx, rw)
    local btn = ensureLabel(zone, WIN .. "/mc/" .. mode, rx, y, rw,
      22, (vs.mcMode == mode and "● " or "○ ") .. label,
      qssButton(TOK.text, TOK.surface))
    setLabelToolTip(btn, tip)
    setLabelClickCallback(btn, function()
      ui.onComposerEvent(mode == "current" and "mc-radio-current"
        or "mc-radio-picked")
      M.repaint()
    end)
  end
  radio("current", "Bieżący kontakt (" .. (c0 and c0.name or "—") .. ")",
    "Wysyłka tylko do rozmowy, którą widzisz", x0 + 8, w / 2 - 12)
  radio("picked", "Wybrani:", "Wysyłka do zaznaczonych sparowanych kontaktów",
    x0 + w / 2, w / 2 - 12)
  y = y + 26
  if vs.mcMode ~= "picked" then mcScrollOffset = 0 end
  if vs.mcMode == "picked" then
    -- MP-09 #7: checklista 1:1 z dg U3/www — sortowanie alfabetyczne
    -- (dg mcSortedContacts, index.ts), isPaired = stan sparowany I
    -- aktywna sesja (dg/www), przewijanie zamiast ucinania (dg
    -- scrolluje caly .arkszept-root overflow-y:auto — dolne wiersze
    -- musza byc zawsze osiagalne; natywnie: kolo myszy + strzalki),
    -- licznik "wybrano: N" (dg pick-count).
    local sorted = {}
    for _, k in ipairs(ui.contacts) do sorted[#sorted + 1] = k end
    table.sort(sorted, function(a, b)
      return tostring(a.name) < tostring(b.name)
    end)
    local function isPaired(k)
      return k.machine ~= nil and k.machine.state == "sparowany"
        and sessionActive(k.machine)
    end
    local rowH = 22
    local noteH = vs.mcAutoNote and 30 or 0
    -- stopka: CTA druzyna/lokacja (24) + licznik (18) + notka auto
    local footerH = 24 + 2 + 18 + 2 + noteH
    -- brak miejscu = lista i CTA nie renderowane (kontrakt jak przed
    -- MP-09 #7: wysoki podglad obrazu zabiera miejsce na akcje zbiorcze)
    if y0 + h - y >= footerH + rowH then
    local listH = y0 + h - y - footerH
    local maxVisible = math.max(1, math.floor(listH / rowH))
    local maxOffset = math.max(0, #sorted - maxVisible)
    -- Klamp dolny jest niepotrzebny: offset pisza wylacznie scrollBy
    -- (math.max(0, ...)) i reset do 0 — wartosc ujemna jest niemozliwa.
    -- Gorne przy malowaniu zostaje: lista moze sie skrocic miedzy
    -- przemalowaniami (klamp przy kurczeniu listy).
    if mcScrollOffset > maxOffset then mcScrollOffset = maxOffset end
    local function scrollBy(d)
      mcScrollOffset = math.max(0, math.min(mcScrollOffset + d, maxOffset))
      M.repaint()
    end
    local function wheelScroll(event)
      local delta = type(event) == "table"
        and tonumber(event.angleDeltaY) or nil
      if not delta or delta == 0 then return end
      scrollBy(delta > 0 and -1 or 1)
    end
    -- tlo listy: kolo myszy tez poza wierszami
    local listBg = ensureLabel(zone, WIN .. "/mc/listbg", x0 + 8, y,
      w - 16, listH, "", qssLabel(TOK.text, TOK.bg))
    if type(setLabelWheelCallback) == "function" then
      setLabelWheelCallback(listBg, wheelScroll)
    end
    local first = mcScrollOffset + 1
    local last = math.min(#sorted, mcScrollOffset + maxVisible)
    for i = first, last do
      local k = sorted[i]
      local paired = isPaired(k)
      local checked = paired and vs.mcPicked and vs.mcPicked[k.name] == true
      local row = ensureLabel(zone, WIN .. "/mc/pick/" .. k.name, x0 + 16,
        y + (i - first) * rowH, w - 32, 20,
        (checked and "[x] " or "[ ] ") .. k.name,
        qssButton(checked and TOK.accent or (paired and TOK.text or TOK.textDim),
          TOK.surface))
      setLabelToolTip(row, not paired and "Sparuj najpierw" or nil)
      setLabelClickCallback(row, function()
        if paired then
          ui.onComposerEvent("mc-pick", { name = k.name, checked = not checked })
          M.repaint()
        end
      end)
      if type(setLabelWheelCallback) == "function" then
        setLabelWheelCallback(row, wheelScroll)
      end
    end
    if maxOffset > 0 then
      local up = ensureLabel(zone, WIN .. "/mc/up", x0 + w - 24, y, 18, 18,
        "▲", qssButton(mcScrollOffset > 0 and TOK.text or TOK.textDim, TOK.bg))
      setLabelToolTip(up, "Przewiń listę w górę")
      if mcScrollOffset > 0 then
        setLabelClickCallback(up, function() scrollBy(-1) end)
      end
      local dn = ensureLabel(zone, WIN .. "/mc/down", x0 + w - 24,
        y + listH - 18, 18, 18, "▼",
        qssButton(mcScrollOffset < maxOffset and TOK.text or TOK.textDim, TOK.bg))
      setLabelToolTip(dn, "Przewiń listę w dół")
      if mcScrollOffset < maxOffset then
        setLabelClickCallback(dn, function() scrollBy(1) end)
      end
    end
    y = y + listH + 2
    -- CTA druzyny/lokacji zarezerwowane zawsze (dg ma je pod lista)
    local team = ensureLabel(zone, WIN .. "/mc/team", x0 + 16, y, 110, 20,
      "Cała drużyna", qssButton(TOK.text, TOK.surface2))
    setLabelToolTip(team, "Zaznacz sparowane kontakty z aktualnej drużyny")
    setLabelClickCallback(team, function()
      ui.onComposerEvent("pick-team")
      M.repaint()
    end)
    local loc = ensureLabel(zone, WIN .. "/mc/loc", x0 + 132, y, 140, 20,
      "Wszyscy na lokacji", qssButton(TOK.text, TOK.surface2))
    setLabelToolTip(loc, "Zaznacz sparowane kontakty obecne na lokacji")
    setLabelClickCallback(loc, function()
      ui.onComposerEvent("pick-location")
      M.repaint()
    end)
    y = y + 24
    local n = 0
    if vs.mcPicked then
      for _ in pairs(vs.mcPicked) do n = n + 1 end
    end
    ensureLabel(zone, WIN .. "/mc/count", x0 + 16, y + 2, w - 32, 18,
      "wybrano: " .. n .. " — sparowani",
      qssLabel(TOK.textDim, TOK.bg, "font-size: 10px;"))
    y = y + 20
    end
  end
  if vs.mcAutoNote then
    ensureLabel(zone, WIN .. "/mc/note", x0 + 16, y + 2, w - 24, 30,
      vs.mcAutoNote, qssLabel(TOK.textDim, TOK.bg, "font-size: 10px;"))
  end
end

-- --- Wiersz sciezki obrazu (IoS) ---

local function paintImgPath(x0, y0, w, vs)
  local zone = "imgp"
  hideZone(zone)
  -- MP-09 #6: przycisk Plik z natywnym pickerm (invokeFileDialog) —
  -- adaptacja pickera www/dg (input[type=file]); bez API w srodowisku
  -- przycisk jest, ale wyszarzony i bez akcji.
  local pickerOk = type(invokeFileDialog) == "function"
  local pathW = math.max(60, w - 224)
  ensureCmdLine(zone, CMD_IMGPATH, x0 + 4, y0 + 4, pathW, 20,
    "QPlainTextEdit{ color: " .. TOK.text .. "; background-color: "
    .. TOK.surface .. "; border: 1px solid " .. TOK.border .. "; }")
  if not created[CMD_IMGPATH .. "/act"] then
    created[CMD_IMGPATH .. "/act"] = true
    setCmdLineAction(CMD_IMGPATH, function(text)
      ui.onComposerEvent("img-path", { text = type(text) == "string" and text or "" })
      ui.onComposerEvent("img-send")
      M.repaint()
    end)
  end
  local pick = ensureLabel(zone, WIN .. "/imgp/file", x0 + pathW + 8, y0 + 4,
    48, 20, "Plik…", pickerOk and qssButton(TOK.text, TOK.surface2)
    or qssButton(TOK.bg, TOK.surface2))
  setLabelToolTip(pick, pickerOk
    and "Wybierz obraz z dysku oknem systemowym"
    or "Wybór pliku niedostępny w tym środowisku — wpisz ścieżkę ręcznie")
  setLabelClickCallback(pick, function()
    if type(invokeFileDialog) ~= "function" then return end
    local path = invokeFileDialog(true,
      "ArkSzept: wybierz obraz do wysłania")
    if type(path) == "string" and path ~= "" then
      ui.onComposerEvent("img-path", { text = path })
      ui.onComposerEvent("img-send")
    end
    M.repaint()
  end)
  local clip = ensureLabel(zone, WIN .. "/imgp/clip", x0 + pathW + 60, y0 + 4,
    58, 20, "Schowek", qssButton(TOK.text, TOK.surface2))
  setLabelToolTip(clip, "Przetwórz obraz ze schowka przez ten sam podgląd")
  setLabelClickCallback(clip, function()
    ui.onComposerEvent("img-clipboard"); M.repaint()
  end)
  local prepare = ensureLabel(zone, WIN .. "/imgp/send", x0 + pathW + 122, y0 + 4,
    62, 20, "Podgląd", qssButton(TOK.bg, TOK.accent))
  setLabelToolTip(prepare, "Dekoduj i skompresuj; jeszcze nic nie wysyła")
  setLabelClickCallback(prepare, function()
    ui.onComposerEvent("img-path", { text = readCmd(CMD_IMGPATH) })
    ui.onComposerEvent("img-send")
    M.repaint()
  end)
  local close = ensureLabel(zone, WIN .. "/imgp/x", x0 + pathW + 188, y0 + 4,
    24, 20, "×", qssButton(TOK.text, TOK.surface2))
  setLabelClickCallback(close, function()
    ui.onComposerEvent("img-pick"); M.repaint()
  end)

  if vs.iosPreparing then
    ensureLabel(zone, WIN .. "/ios/preparing", x0 + 4, y0 + 34, w - 8, 26,
      "Przetwarzanie obrazu… jeszcze nic nie wysłano",
      qssLabel(TOK.textDim, TOK.bg, "font-size: 11px;"))
  end
  local preview = vs.iosPreview
  if not preview then
    iosCaptionPreview = nil
    formMirror[CMD_IOS_CAPTION] = nil
    return
  end

  local thumb = ensureLabel(zone, WIN .. "/ios/thumb", x0 + 4, y0 + 34,
    112, 84, "", qssLabel(TOK.text, TOK.surface, "border: 1px solid " .. TOK.border .. ";"))
  local previewPath = preview.previewPath or preview.decodedPath
  setBackgroundImage(thumb, previewPath)
  setLabelToolTip(thumb, "PNG z wysyłanego AVIF/WebP; kliknij, aby powiększyć")
  setLabelClickCallback(thumb, function()
    M.previewImage({ image = { path = previewPath,
      width = preview.width, height = preview.height } })
  end)
  local format = preview.format == 3 and "AVIF" or "WebP"
  local info = string.format("%s · %d×%d · max %d · q%d\n%d B · %d linii · ETA %d s · %s",
    format, preview.width or 0, preview.height or 0, preview.maxDim or 0,
    preview.quality or 0, #(preview.bytes or {}), preview.lines or 0,
    preview.etaSeconds or 1, preview.gray and "szarość" or "kolor")
  ensureLabel(zone, WIN .. "/ios/info", x0 + 124, y0 + 34, w - 128, 42,
    info, qssLabel(TOK.text, TOK.bg, "font-size: 11px;"))
  local recipient = preview.contact and preview.contact.name or "—"
  local note = "Odbiorca: " .. recipient .. " · " .. (preview.multicastNote or "")
  -- Fala 3 (kontrakt ios_state.js): notka przetwarzania POD podglądem —
  -- prowizorka czeka na final, re-enkod szarości zostawia stary final.
  if vs.iosGrayRecalc then
    note = IOS_TEXTS.GRAY_RECALC or note
  elseif preview.provisional then
    note = IOS_TEXTS.FAST_PREVIEW or note
  end
  ensureLabel(zone, WIN .. "/ios/note", x0 + 124, y0 + 80, w - 128, 38,
    note, qssLabel(TOK.textDim, TOK.bg, "font-size: 10px;"))

  ensureCmdLine(zone, CMD_IOS_CAPTION, x0 + 4, y0 + 122, w - 8, 22,
    "QPlainTextEdit{ color: " .. TOK.text .. "; background-color: "
    .. TOK.surface .. "; border: 1px solid " .. TOK.border .. "; }")
  if iosCaptionPreview ~= preview then
    iosCaptionPreview = preview
    formMirror[CMD_IOS_CAPTION] = preview.caption or ""
    clearCmdLine(CMD_IOS_CAPTION)
    if appendCmdLine and preview.caption and preview.caption ~= "" then
      appendCmdLine(CMD_IOS_CAPTION, preview.caption)
    end
  end
  if not created[CMD_IOS_CAPTION .. "/act"] then
    created[CMD_IOS_CAPTION .. "/act"] = true
    setCmdLineAction(CMD_IOS_CAPTION, function(text)
      formMirror[CMD_IOS_CAPTION] = type(text) == "string" and text or ""
      local ok, err = ui.iosSetCaption(formMirror[CMD_IOS_CAPTION])
      if not ok and err then ui.setStatus(err.message or tostring(err)) end
      M.repaint()
    end)
  end
  local gray = ensureLabel(zone, WIN .. "/ios/gray", x0 + 4, y0 + 152, 88, 24,
    (preview.gray and "[x] " or "[ ] ") .. "Szarość",
    qssButton(TOK.text, TOK.surface2))
  setLabelToolTip(gray, "Pełny re-encode z oryginalnego decode; ustawienie jest zapisywane")
  setLabelClickCallback(gray, function()
    ui.onComposerEvent("img-gray"); M.repaint()
  end)
  local captionInfo = ensureLabel(zone, WIN .. "/ios/capbytes", x0 + 98, y0 + 152,
    64, 24, tostring(preview.captionBytes or 0) .. "/100 B",
    qssLabel(TOK.textDim, TOK.bg, "font-size: 10px;"))
  setLabelToolTip(captionInfo, "Bajty UTF-8 podpisu; limit jest blokowany przed wysyłką")
  -- Fala 3: wysyłka możliwa tylko ze spokojnego GOTOWY — poza nim przycisk
  -- wyszarzony z kontraktową notką (twardy guard i tak siedzi w send()).
  local sendReady = vs.iosStatus == "ready" and not vs.iosEncoding
  local send = ensureLabel(zone, WIN .. "/ios/send", x0 + w - 170, y0 + 152,
    96, 24, "Wyślij obraz",
    sendReady and qssButton(TOK.bg, TOK.accent) or qssButton(TOK.bg, TOK.surface2))
  setLabelToolTip(send, sendReady and "Wyślij dokładnie bajty pokazane w tym podglądzie"
    or (IOS_TEXTS.FULL_PENDING or "Poczekaj na obraz pełnej jakości"))
  setLabelClickCallback(send, function()
    ui.onComposerEvent("img-send-preview"); M.repaint()
  end)
  local cancel = ensureLabel(zone, WIN .. "/ios/cancel", x0 + w - 68, y0 + 152,
    64, 24, "Anuluj", qssButton(TOK.text, TOK.surface2))
  setLabelClickCallback(cancel, function()
    ui.onComposerEvent("img-cancel"); M.repaint()
  end)
end

-- =================== Orchestrator ===================

function M.repaint()
  if not winCreated or not M.isOpen() then return end
  captureHistoryScroll()
  local vs = ui.viewState()
  paintTopbar()
  local banH = paintBanner()
  local contentY = TOP_H + banH
  local contentBottom = winH - STATUS_H
  local c = ui.activeContact
  local mode = layoutMode()
  if mode == "two" then
    local listW = math.floor(winW * 0.38)
    paintList(contentY, contentBottom, 0, listW)
    if c then
      paintConv(listW + 4, contentY, winW - listW - 4,
        contentBottom - contentY, vs)
    else
      hideZone("hist"); hideZone("comp"); hideZone("vos")
      hideConvOverlays()
      paintOverlay(listW + 4, contentY, winW - listW - 4,
        contentBottom - contentY, vs)
    end
  else
    if c then
      hideZone("list")
      paintConv(0, contentY, winW, contentBottom - contentY, vs)
    else
      hideConvOverlays()
      if paintOverlay(0, contentY, winW, contentBottom - contentY, vs) then
        hideZone("list")
      else
        paintList(contentY, contentBottom, 0, winW)
      end
      hideZone("hist"); hideZone("comp"); hideZone("vos")
    end
  end
  paintStatus(winH - STATUS_H)
end

function hideConvOverlays()
  for _, z in ipairs({ "menu", "bearer", "ttl", "settings", "help", "sas",
    "form", "emoji", "mc", "imgp" }) do
    hideZone(z)
  end
end

-- Wybor i malowanie overlayu (wspoldzielone przez strefe rozmowy i sciezke
-- bez aktywnego kontaktu — menu/formularz Dodaj dzialaja tez przy pustej
-- liscie, jak w dg). Zwraca nazwe overlayu lub nil.
function paintOverlay(x0, y0, w, h, vs)
  local overlay = nil
  if vs.inlineMode then overlay = "form"
  elseif vs.helpOpen then overlay = "help"
  elseif vs.sasViewOpen then overlay = "sas"
  elseif vs.settingsOpen then overlay = "settings"
  elseif vs.ttlMenuOpen then overlay = "ttl"
  elseif vs.menuOpen then overlay = "menu"
  elseif vs.bearerMenuOpen then overlay = "bearer"
  elseif vs.emojiOpen then overlay = "emoji"
  elseif vs.pickerOpen then overlay = "mc" end
  if overlay == "form" then paintForm(x0, y0, w, vs.inlineMode)
  elseif overlay == "help" then paintHelpView(x0, y0, w)
  elseif overlay == "sas" then paintSasView(x0, y0, w)
  elseif overlay == "settings" then paintSettingsView(x0, y0, w)
  elseif overlay == "ttl" then paintTtlView(x0, y0, w)
  elseif overlay == "menu" then paintMenu(x0, y0, w, h)
  elseif overlay == "bearer" then paintBearerMenu(x0, y0, w)
  elseif overlay == "emoji" then paintEmojiPanel(x0, y0, w, h)
  elseif overlay == "mc" then paintMcPicker(x0, y0, w, h) end
  return overlay
end

function paintConv(x0, y0, w, h, vs)
  local c = ui.activeContact
  if not c then return end
  hideConvOverlays()
  -- Overlay zachowuje cala dawna wysokosc nad kompozerem. Wiersz VoS nie
  -- moze obcinac ostatnich pozycji menu ani formularzy.
  local iosH = vs.imgPathOpen
    and (28 + ((vs.iosPreview or vs.iosPreparing) and IOS_PREVIEW_H or 0)) or 0
  local overlay = paintOverlay(x0, y0, w, h - COMPOSER_H - iosH, vs)
  local vosH = overlay == nil
    and (VOS_BAR_H + (vs.vosPreview and VOS_PREVIEW_H or 0)) or 0
  local compH = COMPOSER_H + vosH + iosH
  if overlay == nil then
    paintHistory(c, x0 + 4, y0 + 2, w - 8, h - compH - 4)
    -- B2 + 1c (rp renderNewBelowFn L3310-3317): chip "v nowe ponizej
    -- [N]" dla aktywnej rozmowy; widoczny przy nieprzeczytanych albo po
    -- zwyklym odsunieciu od dolu (wtedy sama strzalka bez licznika);
    -- modal zastepujacy historie oraz podglad glosowki/obrazu
    -- (rp historyModalOpenFn L3300-3305) chowaja chip.
    local newBelowMetrics = nativeHistoryMetrics()
    local newBelowAtBottom = (not newBelowMetrics) or newBelowMetrics.atBottom
    local newBelowPreview = vs.vosPreview or vs.iosPreview
    if not newBelowPreview
        and ((c.unseenCount or 0) > 0 or not newBelowAtBottom) then
      local newBelowText = "v nowe poniżej"
      if (c.unseenCount or 0) > 0 then
        newBelowText = newBelowText .. " " .. tostring(c.unseenCount)
      end
      local chip = ensureLabel("hist", WIN .. "/hist/newbelow",
        x0 + w - 150, y0 + h - compH - 30, 140, 22,
        newBelowText,
        qssButton(TOK.bg, TOK.accent))
      setLabelToolTip(chip, "Przewiń na dół i oznacz jako przeczytane")
      setLabelClickCallback(chip, function()
        ui.markRead(c)
        M.repaint()
      end)
    else
      -- Raz namalowany chip musi zniknac, gdy warunek przestaje grac
      -- (zejscie na dol, zerowanie licznika, podglad) — 1c.
      hideWindow(WIN .. "/hist/newbelow")
    end
  else
    hideZone("hist")
  end
  if vs.imgPathOpen then
    paintImgPath(x0, y0 + h - compH, w, vs)
  else
    hideZone("imgp")
  end
  paintComposer(x0, y0 + h - compH + iosH, w)
  if vosH > 0 then paintVos(x0, y0 + h - vosH, w, vs)
  else hideZone("vos") end
end

-- =================== MP-04/3: natywny Escape (MP-HOST-003) ===================
-- Jedno gardło stosu w modelu (ui.onRootKeydown); host jest cienkim
-- adapterem tempKey(27) (VK Escape — konwencja stubu i Mudleta). Bind
-- rejestrowany leniwie przy pierwszym otwarciu panelu: przed pierwszym
-- otwarciem warstwy nie istnieją, więc brak bindu jest równoważny
-- przepuszczeniu klawisza do gry. Po obsłużeniu klawisz konsumowany
-- (return true — MP-PARITY-118), panel przemalowany.

local escapeKeyId = nil

local function onEscapeKey()
  if not M.isOpen() then return false end
  -- MP-06/3 G-C (rp www W2c strażnik stosu podczas capture): gdy capture
  -- bindu jest aktywny, Escape należy do wachlarza capture (voiceCaptureKey
  -- anuluje). Natywnie ten sam klawisz ma dwa handlery (tempKey Escape z
  -- MP-04/3 + slot wachlarza), więc bramka tu zapobiega podwójnemu
  -- obsłużeniu — stos warstw zostaje nietknięty, konsumuje fan.
  if ui.voiceBindCapture and ui.voiceBindCapture() then return true end
  -- ui zawsze tabela po udanym loadzie (gate require wyżej), więc test
  -- dotyczy wyłącznie obecności interfejsu (izolowane mocki ui w testach).
  if type(ui.onRootKeydown) ~= "function" then return false end
  local handled = ui.onRootKeydown({ key = "Escape" })
  if handled then M.repaint() end
  return handled == true
end

local function ensureEscapeKey()
  if escapeKeyId ~= nil then return true end
  -- pcall łączy brak środowiska (tempKey/mudlet) i odmowę rejestracji
  -- w jedną gałąź: każdy składnik łańcucha or jest osiągalny z testu.
  local ok, id = pcall(function()
    return tempKey(0, mudlet.key.Escape, onEscapeKey)
  end)
  if not ok or id == nil or id == false then return false end
  escapeKeyId = id
  return true
end

-- =================== Cykl zycia ===================

local openState = false

function M.isOpen() return openState end

-- M10c: wiring rozpoznaje podpiety host (preferencja przy odbiorze obrazu)
function M.isAttached() return attached end

function M.open()
  if not attached then return end
  ensureWindow()
  openState = true
  showWindow(WIN)
  ensureEscapeKey()
  M.repaint()
  -- MP-06/5: obserwator scrolla dziala tylko przy otwartym panelu.
  armScrollWatch()
end

function M.close()
  -- MP-04/3: zamknięcie przechodzi przez model (windowCloseOrder) —
  -- brudna forma blokuje zamknięcie guardem, nagrywanie domyka się
  -- do podglądu, dekodowanie pliku jest przerywane, podglądy zostają.
  if type(ui.windowCloseOrder) == "function"
      and not ui.windowCloseOrder(function() M.close() end) then
    return
  end
  captureHistoryScroll()
  M.closeImagePreview()
  saveWinGeom()
  openState = false
  -- MP-06/5: zatrzymanie obserwatora scrolla (wzorzec pttWatchId).
  if scrollWatchId ~= nil and type(killTimer) == "function" then
    pcall(killTimer, scrollWatchId)
  end
  scrollWatchId = nil
  if winCreated then hideWindow(WIN) end
end

local function hasWidgetApi()
  return type(openUserWindow) == "function"
    and type(moveWindow) == "function"
    and type(resizeWindow) == "function"
    and type(createLabel) == "function"
    and type(createMiniConsole) == "function"
    and type(createCommandLine) == "function"
end
M._hasWidgetApi = hasWidgetApi

-- --- F4: natywny bind glosowy (D1-D5, plan docs/PLAN-FALE.md) ---

local function keyModifierBits()
  if type(mudlet) == "table" and type(mudlet.keymodifier) == "table" then
    return mudlet.keymodifier
  end
  return { Control = 67108864, Alt = 134217728, Shift = 33554432 }
end

local function hasBit(mask, bit)
  return math.floor(mask / bit) % 2 == 1
end

-- Suma modyfikatorow bindu (kontrakt tempKey/permKey: suma
-- mudlet.keymodifier; dg zapisuje boole, Mudlet dostaje bitmase).
local function voiceBindModifierSum(b)
  local km = keyModifierBits()
  local sum = 0
  if b.ctrl then sum = sum + (km.Control or 67108864) end
  if b.alt then sum = sum + (km.Alt or 134217728) end
  if b.shift then sum = sum + (km.Shift or 33554432) end
  return sum
end

-- Czy wszystkie wymagane modyfikatory bindu sa wciaz trzymane (B5c:
-- puszczenie DOWOLNEGO skladnika kombinacji konczy PTT). Bez
-- holdingModifiers (Mudlet <4.18) nie do sprawdzenia — zwraca true.
local function voiceBindModifiersHeld(b)
  if not (b and (b.ctrl or b.alt or b.shift)) then return true end
  if type(holdingModifiers) ~= "function" then return true end
  local ok, mask = pcall(holdingModifiers)
  if not ok or type(mask) ~= "number" then return true end
  local km = keyModifierBits()
  if b.ctrl and not hasBit(mask, km.Control or 67108864) then return false end
  if b.alt and not hasBit(mask, km.Alt or 134217728) then return false end
  if b.shift and not hasBit(mask, km.Shift or 33554432) then return false end
  return true
end

local function voiceBindNow()
  if type(getEpoch) == "function" then
    local ok, v = pcall(getEpoch)
    if ok and type(v) == "number" then return v end
  end
  return os.clock()
end

-- Watchdog PTT (D5): Mudlet nie dostarcza keyup, wiec puszczenie klawisza
-- wykrywamy po (a) ciszy auto-powtorzen >0,5 s albo (b) puszczonym
-- wymaganym modyfikatorze. Tick co 0,1 s, przesuwany sam przez siebie.
local function pttWatchTick()
  pttWatchId = nil
  local vs = ui.viewState()
  if not vs.vosPttActive then
    pttWatchCode = nil
    return
  end
  local released = not voiceBindModifiersHeld(ui.loadVoiceBind())
  if not released and pttLastPress ~= nil
      and (voiceBindNow() - pttLastPress) > 0.5 then
    released = true
  end
  if released then
    if pttWatchCode ~= nil then ui.vosPttUp(pttWatchCode) end
    pttWatchCode = nil
    M.repaint()
    return
  end
  if type(tempTimer) == "function" then
    pttWatchId = tempTimer(0.1, pttWatchTick)
  end
end

local function pttWatchStart(code)
  pttWatchCode = code
  pttLastPress = voiceBindNow()
  if pttWatchId == nil and type(tempTimer) == "function" then
    pttWatchId = tempTimer(0.1, pttWatchTick)
  end
end

-- Dispatch bindu (D4): bramka otwarcia (rp www panel.js:4452 — bind nie
-- dziala przy zamknietym panelu), debounce auto-powtorzen (MP-06/3 G-B,
-- rp W3e/G2 ev.repeat), guard modalny (host pendingConfirm + ui.modalBlock
-- — warstwy przejmujace klawiature; menu/emoji niemodalne zostaja), potem
-- tryb PTT -> vosPttDown + watchdog, przełącznik -> vosToggleRecording.
-- Bramka wejscia (cooldown/kontakt/helper) pilnuje startVosRecording.
local VOICE_BIND_REPEAT_WINDOW = 0.6 -- >= progu ciszy watchdoga (0.5 s, D5)

local function onVoiceBindKey(code)
  if not M.isOpen() then return end
  local now = voiceBindNow()
  -- pttLastPress odswiezamy PRZED debounce: zjedzone powtorzenie nadal
  -- zywi watchdog PTT (D5) — bez tego trzymanie klawisza ucinaloby
  -- nagrywanie po 0,5 s ciszy miedzy powtorzeniami systemowymi.
  pttLastPress = now
  -- G-B: przesuwne okno 0,6 s od OSTATNIEGO zdarzenia. Strumien
  -- auto-powtorzen (odstepy ~0,02-0,05 s po opoznieniu startowym ~0,4 s)
  -- jest polykany w calosci, wiec trzymanie klawisza nie przełącza
  -- nagrywania wielokrotnie. Swieze wcisniecie po >0,6 s dziala zawsze.
  if voiceBindLastEvent ~= nil
      and now - voiceBindLastEvent < VOICE_BIND_REPEAT_WINDOW then
    voiceBindLastEvent = now
    return
  end
  voiceBindLastEvent = now
  if pendingConfirm ~= nil then return end
  if ui.voiceBindCapture and ui.voiceBindCapture() then return end
  if ui.modalBlock and ui.modalBlock() then return end
  if ui.loadVoicePtt() then
    local started = ui.vosPttDown(code)
    if started then pttWatchStart(code) end
  else
    ui.vosToggleRecording()
  end
  M.repaint()
end

-- Zastosowanie zapisane bindu: killKey poprzednika, tempKey z sumy
-- modyfikatorow. Brak bindu (D2) = brak hotkeyu, jak w normie.
function M.applyVoiceBind()
  if voiceBindKeyId ~= nil and type(killKey) == "function" then
    pcall(killKey, voiceBindKeyId)
  end
  voiceBindKeyId = nil
  local b = ui.loadVoiceBind and ui.loadVoiceBind() or nil
  if not b then return false end
  -- MP-06/3 G-D (rp www panel.js:4293-4303 voiceBindPolicyError): bindy
  -- zastrzezone dla interfejsu odrzucane tez przy zastosowaniu — chroni
  -- to przed starymi bindami z prefs zapisanymi przed polityka (dispatch
  -- zastrzeżonych slotów jest po tej bramce strukturalnie nieosiągalny).
  if VOICE_CAPTURE_RESERVED[b.code] then return false end
  if type(tempKey) ~= "function" or type(mudlet) ~= "table"
      or type(mudlet.key) ~= "table" then
    return false
  end
  local keycode = mudlet.key[b.code]
  if type(keycode) ~= "number" then return false end
  local code = b.code
  local ok, id = pcall(tempKey, voiceBindModifierSum(b), keycode,
    function() onVoiceBindKey(code) end)
  if ok and id ~= nil and id ~= false then
    voiceBindKeyId = id
    return true
  end
  return false
end

-- Capture bindu (D3): wachlarz tempKey po wszystkich wpisach mudlet.key x
-- 8 sum modyfikatorow (samodyfikatory pomijane jako klucz glowne). Suma
-- odpalonego slotu = dokladna kombinacja — z niej pochodza ctrl/alt/shift.
local VOICE_CAPTURE_SKIP = { Control = true, Alt = true, Shift = true }

local function voiceCaptureEnd()
  if voiceBindCaptureIds ~= nil then
    if type(killKey) == "function" then
      for _, id in ipairs(voiceBindCaptureIds) do pcall(killKey, id) end
    end
    voiceBindCaptureIds = nil
  end
  ui.setVoiceBindCapture(false)
end

local function voiceCaptureKey(code, sum)
  -- Norma 2262-2276 / www 4015-4034: Escape anuluje capture (bez zapisu).
  if code == "Escape" then
    voiceCaptureEnd()
    M.repaint()
    return
  end
  -- MP-06/3 G-D (rp www panel.js:4293-4297 voiceBindPolicyError, galaz
  -- capture): zastrzezony klawisz odrzucany ze statusem, capture TRWA
  -- dalej — jak w normie (koniec capture dopiero przy akceptacji/Esc).
  if VOICE_CAPTURE_RESERVED[code] then
    -- Bez fallbacku literalnym: UI_TEXTS to jedno zrodlo w pakiecie
    -- (lekcja MP-06/2 — gałąź defensywna, której nie da się ćwiczyć).
    ui.setStatus(ui.UI_TEXTS.BIND_POLICY_INTERFACE)
    M.repaint()
    return
  end
  local km = keyModifierBits()
  local ctrl = hasBit(sum, km.Control or 67108864)
  local alt = hasBit(sum, km.Alt or 134217728)
  local shift = hasBit(sum, km.Shift or 33554432)
  voiceCaptureEnd()
  ui.saveVoiceBind({ code = code, ctrl = ctrl, alt = alt, shift = shift })
  M.applyVoiceBind()
  M.repaint()
end

-- Start capture; ponowne wywolanie anuluje (D3/R2: goły Escape jest
-- zarezerwowany w Mudlecie, wiec anulowanie idzie kliknięciem).
function M.startVoiceBindCapture()
  if type(tempKey) ~= "function" or type(mudlet) ~= "table"
      or type(mudlet.key) ~= "table" then
    return false
  end
  if voiceBindCaptureIds ~= nil then
    voiceCaptureEnd()
    M.repaint()
    return false
  end
  local km = keyModifierBits()
  local sums = {}
  for _, ctrl in ipairs({ false, true }) do
    for _, alt in ipairs({ false, true }) do
      for _, shift in ipairs({ false, true }) do
        local s = 0
        if ctrl then s = s + (km.Control or 67108864) end
        if alt then s = s + (km.Alt or 134217728) end
        if shift then s = s + (km.Shift or 33554432) end
        sums[#sums + 1] = s
      end
    end
  end
  voiceBindCaptureIds = {}
  for name, keycode in pairs(mudlet.key) do
    if not VOICE_CAPTURE_SKIP[name] and type(keycode) == "number" then
      for _, s in ipairs(sums) do
        local captured = name
        local ok, id = pcall(tempKey, s, keycode,
          function() voiceCaptureKey(captured, s) end)
        if ok and id ~= nil and id ~= false then
          voiceBindCaptureIds[#voiceBindCaptureIds + 1] = id
        end
      end
    end
  end
  ui.setVoiceBindCapture(true)
  M.repaint()
  return true
end

function M.attach()
  if attached then return true end
  if not hasWidgetApi() then return false end
  installPrefs()
  ui.setPanelAdapter({
    open = function() M.open() end,
    close = function() M.close() end,
    isOpen = function() return M.isOpen() end,
  })
  ui.setHistoryAdapter({
    isAtBottom = function(c)
      if c ~= historyContact then return false end
      local metrics = nativeHistoryMetrics()
      return metrics == nil or metrics.atBottom
    end,
    scrollToBottom = function(c)
      if c == ui.activeContact and created[HISTORY_CONSOLE]
          and type(scrollTo) == "function" then
        scrollTo(HISTORY_CONSOLE)
      end
      c.scrollTop = -1
    end,
  })
  ui.onRepaint = function() M.repaint() end
  ui.onImageSendStatus = function() M.repaint() end
  -- MP-08/2: odliczanie IoS startuje w logice, takze poza sciezka UI
  -- (np. wysylka programowa), wiec samo malowanie kompozytora nie
  -- wystarczy — bez repaintu po starcie cooldownu wskaznik m:ss nigdy
  -- nie zostalby namalowany. Hook z logiki uzbraja ticker 0,25 s.
  local lgCd = logicMod()
  if lgCd then
    lgCd.onIosCooldownChanged = function()
      if openState then M.repaint() end
    end
  end
  -- MP-04/4: zoom obrazu jako warstwa modelu — host renderuje natywny
  -- overlay (klik zamyka zoom w modelu).
  ui.setZoomAdapter({ open = zoomOverlayOpen, close = zoomOverlayClose })
  local okT, transport = pcall(require, "arkszept.transport")
  if okT and transport and transport.handlers then
    transport.handlers.panel = function() ui.togglePopup() end
  end
  if registerAnonymousEventHandler then
    -- UI-D4: przelaczenie layoutu na zdarzeniu resize okna glownego.
    -- MP-06/4 G-J2: clamp geometrii do viewportu jak norma rp
    -- (clampWindowToViewport na resize); ruch API tylko przy zmianie,
    -- repaint tylko przy otwartym panelu.
    registerAnonymousEventHandler("sysWindowResizeEvent", function()
      if not winCreated then return end
      local vw, vh = viewportSize()
      local nw, nh, nx, ny = clampWinGeom(winW, winH, winX, winY)
      if nw ~= winW or nh ~= winH or nx ~= winX or ny ~= winY then
        winW, winH, winX, winY = nw, nh, nx, ny
        resizeWindow(WIN, winW, winH)
        moveWindow(WIN, winX, winY)
      end
      if openState then M.repaint() end
    end)
    -- MP-06/4 G-J4: resize okna userowego (Mudlet 5.0+) aktualizuje
    -- wymiary stanu i persistuje; brak zdarzenia dla dragu systemowego
    -- — prawdziwe x/y domyka saveWinGeom przy zamknieciu panelu.
    registerAnonymousEventHandler("sysUserWindowResizeEvent", function(_, w, h, name)
      if name ~= WIN or not winCreated then return end
      if type(w) == "number" and w > 0 then winW = w end
      if type(h) == "number" and h > 0 then winH = h end
      if type(savePrefs) == "function" then
        savePrefs(WIN_GEOM_KEY, { w = winW, h = winH, x = winX, y = winY })
      end
      if openState then M.repaint() end
    end)
    local function onFocusChange(_, focused)
      if focused == false then
        -- MP-06/4 G-H1: blur konczy nagrywanie tylko przy otwartym
        -- panelu (rp onWinBlur L4700: if (!isOpen) return)
        if not M.isOpen() then return end
        ui.onWindowBlur()
        M.repaint()
      end
    end
    registerAnonymousEventHandler("sysProfileFocusChangeEvent", onFocusChange)
    -- Mudlet 5.1 rozroznia fokus calej aplikacji od fokusu profilu.
    -- Rejestracja nazwy zdarzenia jest bezpieczna takze w Mudlet 5.0.1.
    registerAnonymousEventHandler("sysApplicationFocusChangeEvent", onFocusChange)
    registerAnonymousEventHandler("sysDropEvent", function(_, path)
      if type(path) == "string" and path ~= "" then
        ui.vosProcessFile(path)
        M.repaint()
      end
    end)
  end
  -- F4/D2: bind z prefow (brak = brak hotkeyu, jak w normie) — zamiast
  -- dawnego sztywnego F5.
  M.applyVoiceBind()
  attached = true
  return true
end

-- A5: teardown przy uninstall paczki (wiring: sysUninstallPackage).
function M.teardown()
  M.closeImagePreview()
  if escapeKeyId ~= nil and type(killKey) == "function" then
    pcall(killKey, escapeKeyId)
  end
  escapeKeyId = nil
  if voiceBindKeyId ~= nil and type(killKey) == "function" then
    pcall(killKey, voiceBindKeyId)
  end
  voiceBindKeyId = nil
  voiceCaptureEnd()
  if pttWatchId ~= nil and type(killTimer) == "function" then
    pcall(killTimer, pttWatchId)
  end
  pttWatchId = nil
  pttWatchCode = nil
  if winCreated then
    pcall(closeUserWindow, WIN)
  end
  openState = false
  winCreated = false
  created = {}
  zoneNames = {}
  vosRecordingSince = nil
  vosCaptionPreview = nil
  iosCaptionPreview = nil
  formMirror[CMD_VOS_CAPTION] = nil
  formMirror[CMD_IOS_CAPTION] = nil
  M._composerActionSet = nil
  attached = false
end

-- Filtr listy (UI-D2): ustawiany aliasem /arkszept szukaj (M12); host
-- dostarcza punkt wejscia i przycisk [x] w panelu.
function M.setFilter(text)
  filterText = tostring(text or "")
  if openState then M.repaint() end
end
function M.getFilter() return filterText end

-- Preset szerokosci (UI-D4): "waska" | "szeroka" | "auto" (alias w M10c).
function M.setWidthMode(mode)
  if type(savePrefs) == "function" then
    savePrefs("arkszept.width_mode", mode ~= "auto" and mode or nil)
  end
  if openState then M.repaint() end
end

M._WIN = WIN

return M
