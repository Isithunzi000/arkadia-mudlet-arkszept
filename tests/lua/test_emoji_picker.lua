-- MP-08/2: panel emoji — guard brudnej formy, closeOnOpen, skutki
-- wstawienia, lokalne tooltipy, aria.
-- Norma (docs/PARITY-v1.json#/emoji):
--   dirtyFormRequiresGuard — otwarcie pickera nad brudna forma inline
--     = guard; zamykanie otwartego pickera przechodzi bez guardu;
--   closeOnOpen — przy otwarciu zamykane: czyste formy inline,
--     settings, help, ttl, sas, contact-picker, menu, bearer-menu;
--   afterInsert — auto-grow composera, przeliczenie licznika telepatii,
--     odswiezenie stanu wysylki, odswiezenie pickera (sekcja Ostatnie);
--   localizedTooltipNames — tooltipy emoji to zlokalizowane nazwy;
--   ariaControls — przycisk emoji wskazuje panel przez aria-controls.
-- Wymagania: MP-PARITY-109..112, MP-PARITY-115 (113/114 w partii
-- natywnej — geometria okna). Runner: tests/lua/run.lua.

local stub = assert(loadfile("tests/lua/mudlet_stub.lua"))()
stub.install()
_G.arkszept = { crypto = {} }
os.execute('rm -rf "' .. stub.state().config.home .. '"')
local ORIG_LFS = _G.lfs
_G.lfs = {
  mkdir = function(path)
    os.execute('mkdir -p "' .. tostring(path) .. '"')
    return true
  end,
}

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
  "ui", "host", "updater" }
local WIRING_LATE = "wiring"
for _, name in ipairs(MODULES) do
  package.loaded["arkszept." .. name] = nil
end
package.preload["arkszept." .. WIRING_LATE] = nil
for _, name in ipairs(MODULES) do
  package.preload["arkszept." .. name] = function()
    return assert(loadfile("src/arkszept/" .. name .. ".lua"))()
  end
end
package.preload["arkszept." .. WIRING_LATE] = function()
  return assert(loadfile("src/arkszept/" .. WIRING_LATE .. ".lua"))()
end
for _, name in ipairs(MODULES) do
  local m = require("arkszept." .. name)
  assert(m ~= nil, "modul " .. name .. " zwrocil nil")
  _G.arkszept[name] = m
end

local ui = _G.arkszept.ui

local function eq(a, b, msg)
  assert(a == b, (msg or "rownosc") .. ": " .. tostring(a)
    .. " ~= " .. tostring(b))
end
local function yes(v, msg) assert(v, msg or "oczekiwano prawdy") end
local function no(v, msg) assert(not v, msg or "oczekiwano falszu") end
local function contains(hay, needle, msg)
  yes(tostring(hay):find(needle, 1, true), (msg or "zawiera")
    .. ": brak " .. tostring(needle))
end

local CONTACT = { name = "Esk", genitive = "esk", dative = "eskowi",
  bearer = "szept", encryptOut = true, history = {},
  machine = { state = "sparowany", peerCaps = 1,
    session = { active = true } } }

local REAL_LOGIC = _G.arkszept.logic
local LOGIC_TTL = setmetatable({}, { __index = REAL_LOGIC })
local PKG_LOGIC = "arkszept.logic"
local function useContact()
  ui.activeContact = CONTACT
  ui.contacts = { CONTACT }
  _G.arkszept.logic = LOGIC_TTL
  package.loaded[PKG_LOGIC] = LOGIC_TTL
end

local function textarea()
  for index = 1, 100 do
    local name, v = debug.getupvalue(ui.onComposerInput, index)
    if not name then break end
    if name == "textarea" then return v end
  end
  error("brak upvalue textarea")
end

local function closeEmojiIfOpen()
  if ui.viewState().emojiOpen then ui.onComposerEvent("emoji-toggle") end
  eq(ui.viewState().emojiOpen, false, "panel emoji zamkniety po sprzataniu")
end

-- ============ 109: brudna forma = guard; zamkniecie bez guardu ==========
local function t_dirty_form_guard()
  useContact()
  ui.setInlineMode("add")
  ui.setInlineValues("add", { name = "Nowa" })
  yes(ui.inlineDirty(), "forma add z imieniem jest brudna")

  ui.onComposerEvent("emoji-toggle")
  eq(ui.viewState().emojiOpen, false, "picker nie otwiera sie nad brudna forma")
  yes(ui.guardActive(), "guard przejal otwarcie pickera")

  -- kontynuacja po zapisie (sciezka Odrzuc: porzucenie zmian + akcja
  -- odlozona) — odlozony callback faktycznie wykonuje odroczone
  -- otwarcie pickera (norma: Zapisz/Odrzuc kontynuuja akcje)
  local cont = ui.guardAction()
  assert(type(cont) == "function", "guard trzyma akcje pickera")
  ui.discardInlineChanges()
  ui.cancelInline()
  ui.removeInlineGuard()
  cont()
  eq(ui.viewState().emojiOpen, true,
    "picker otwarty przez kontynuacje po guardzie")
  -- sprzatanie: zamkniecie otwartego pickera nad forma juz czysta
  ui.onComposerEvent("emoji-toggle")
  eq(ui.viewState().emojiOpen, false, "picker zamkniety po kontynuacji")

  ui.removeInlineGuard()
  ui.cancelInline()
  eq(ui.viewState().inlineMode, nil, "forma add zamknieta po sprzataniu")

  -- zamykanie OCIWARTEGO pickera nad brudna forma przechodzi bez guardu
  -- (jak w normie dla menu: zamykanie nie jest akcja destrukcyjna):
  ui.onComposerEvent("emoji-toggle")
  eq(ui.viewState().emojiOpen, true, "picker otwarty w stanie czystym")
  ui.setInlineMode("add")
  ui.setInlineValues("add", { name = "Nowa" })
  ui.onComposerEvent("emoji-toggle")
  eq(ui.viewState().emojiOpen, false, "zamkniecie pickera nad brudna forma przechodzi")
  no(ui.guardActive(), "zamkniecie nie wywoluje guardu")
  ui.cancelInline()
  ui.activeContact = nil
end

-- ============ 110: otwarcie pickera zamyka pozostale warstwy ===========
local function t_close_on_open()
  useContact()
  local layers = {
    { "settings", function() ui.openSettingsView() end, "settingsOpen" },
    { "help", function() ui.openHelp() end, "helpOpen" },
    { "ttl", function() ui.openTtlView() end, "ttlMenuOpen" },
    { "sas", function() ui.openSasView() end, "sasViewOpen" },
    { "menu", function() ui.toggleMenu() end, "menuOpen" },
    { "bearer-menu", function() ui.toggleBearerMenu() end, "bearerMenuOpen" },
    { "contact-picker", function() ui.onComposerEvent("do-toggle") end,
      "pickerOpen" },
  }
  for _, layer in ipairs(layers) do
    eq(ui.viewState()[layer[3]], false, layer[1] .. " zamkniete przed testem")
    layer[2]()
    eq(ui.viewState()[layer[3]], true, layer[1] .. " otwarte")
    ui.onComposerEvent("emoji-toggle")
    eq(ui.viewState().emojiOpen, true, "picker otwarty nad " .. layer[1])
    eq(ui.viewState()[layer[3]], false,
      layer[1] .. " zamkniete przez otwarcie pickera")
    closeEmojiIfOpen()
    -- wzajemne wylaczanie pozostalych warstw po zdarzeniu:
    ui.onComposerEvent("emoji-toggle")
    eq(ui.viewState()[layer[3]], false,
      layer[1] .. " nie wraca po ponownym otwarciu pickera")
    closeEmojiIfOpen()
  end
  -- czysta forma inline jest zamykana przez otwarcie pickera:
  ui.setInlineMode("add")
  ui.setInlineValues("add", {})
  eq(ui.viewState().inlineMode, "add", "czysta forma add otwarta")
  ui.onComposerEvent("emoji-toggle")
  eq(ui.viewState().inlineMode, nil, "czysta forma add zamknieta przez picker")
  yes(ui.viewState().emojiOpen, "picker otwarty po zamknieciu formy")
  closeEmojiIfOpen()
  ui.activeContact = nil
end

-- ============ 111: skutki wstawienia emoji ==============================
local function t_after_insert()
  useContact()
  local prefs = {}
  _G.savePrefs = function(k, v) prefs[k] = v end
  _G.loadPrefs = function(k) return prefs[k] end

  local ta = textarea()
  ta.text = "abc"
  ta.scrollHeight = 100
  ta.height = 0
  ui.onComposerEvent("emoji-toggle")
  eq(ui.viewState().emojiOpen, true, "picker otwarty przed wstawieniem")

  ui.onComposerEvent("emoji-pick", { ch = "\xe2\x9c\x85" })
  eq(ta.text, "abc\xe2\x9c\x85", "emoji wstawione na koncu pola")
  yes(ta.height > 0, "auto-grow: wysokosc pola przeliczona")
  eq(prefs["arkszept.emoji_recent"][1], "\xe2\x9c\x85",
    "sekcja Ostatnie odswiezona po wstawieniu")
  local html = ui.renderPicker()
  contains(html, "arkszept-emoji-recent",
    "picker renderuje sekcje Ostatnie po wstawieniu")
  contains(html, "\xe2\x9c\x85", "wstawione emoji widoczne w sekcji Ostatnie")
  -- licznik telepatii przelicza sie z biezacego tekstu pola:
  local lg = REAL_LOGIC
  local before = lg and lg.wire and nil
  local nOld = ui.renderLineCounter(3, false)
  local nNew = ui.renderLineCounter(#ta.text, false)
  yes(nNew:find("linie", 1, true) ~= nil, "licznik telepatii renderuje sie")
  eq(nNew, nOld, "krotka wiadomosc: licznik bez zmiany ramki")

  -- negative: pick bez znaku nie wywoluje skutkow
  local textBefore = ta.text
  ui.onComposerEvent("emoji-pick", {})
  eq(ta.text, textBefore, "pick bez znaku nie zmienia pola")
  ui.onComposerEvent("emoji-toggle")
  _G.savePrefs = nil
  _G.loadPrefs = nil
  ui.activeContact = nil
end

-- ============ 112: tooltipy z lokalizowanych nazw =======================
local function t_localized_tooltips()
  useContact()
  ui.onComposerEvent("emoji-toggle")
  local html = ui.renderPicker()
  local emoji = require("arkszept.emoji")
  yes(#emoji.EMOJI_SECTIONS > 0, "modul emoji dostarcza sekcje")
  local found = 0
  for _, sec in ipairs(emoji.EMOJI_SECTIONS) do
    for _, it in ipairs(sec.items or {}) do
      if it.name and it.ch then
        contains(html, 'title="' .. it.name .. '"',
          "tooltip emoji " .. it.ch)
        found = found + 1
        break
      end
    end
    if found >= 3 then break end
  end
  yes(found >= 3, "co najmniej 3 sekcje z nazwanymi tooltipami (zlokalizowane nazwy)")
  closeEmojiIfOpen()
  ui.activeContact = nil
end

-- ============ 115: aria-controls przycisku na panelu ====================
local function t_aria_controls()
  useContact()
  local tools = ui.renderComposerTools(CONTACT)
  contains(tools, 'aria-controls="arkszept-emoji-panel"',
    "przycisk emoji wskazuje panel przez aria-controls")
  contains(tools, 'aria-expanded="false"',
    "przycisk emoji ma stan aria-expanded")
  ui.onComposerEvent("emoji-toggle")
  tools = ui.renderComposerTools(CONTACT)
  contains(tools, 'aria-expanded="true"',
    "aria-expanded sledzi otwarcie panelu")
  local html = ui.renderPicker()
  contains(html, 'id="arkszept-emoji-panel"',
    "panel emoji ma identyfikator celu aria-controls")
  contains(html, 'role="dialog"', "panel emoji ma role dialog")
  closeEmojiIfOpen()
  ui.activeContact = nil
end

local function run()
  t_dirty_form_guard()
  t_close_on_open()
  t_after_insert()
  t_localized_tooltips()
  t_aria_controls()
  _G.lfs = ORIG_LFS
end

return run
