-- MP-08/2: klik w tlo (outsideClick) — domkniecie warstw tranzytnych
-- bez wywolywania akcji; guard zachowuje szkic; potwierdzenie usuniecia
-- kontaktu zachowuje kontakt.
-- Norma (docs/PARITY-v1.json#/layers/outsideClick):
--   action — close-transient-layers-without-invoking-action;
--   dirtyGuard — close-and-preserve-draft (guard zamkniety, forma
--     nietknieta, odlozona akcja nie wykonana);
--   contactDeleteConfirmation — close-and-preserve-contact;
--   preventDefault/stopPropagation false (MP-PARITY-119/120, wer §169) —
--   natywnie brak DOM, model nie konsumuje zdarzenia; onOutsideClick
--   zwraca tylko wskazowke przemalowania (true = cos zamknal).
-- Wymagania: MP-PARITY-121, MP-PARITY-122, MP-PARITY-123.
-- Runner: tests/lua/run.lua.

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

local CONTACT = { name = "Esk", genitive = "esk", dative = "eskowi",
  bearer = "szept", encryptOut = true, history = {},
  machine = { state = "sparowany", peerCaps = 1,
    session = { active = true } } }

local PKG_LOGIC = "arkszept.logic"
local function useContact()
  ui.activeContact = CONTACT
  ui.contacts = { CONTACT }
end

local function closeAll()
  ui.cancelInline()
  ui.removeInlineGuard()
  if ui.viewState().emojiOpen then ui.onComposerEvent("emoji-toggle") end
  if ui.viewState().menuOpen then ui.toggleMenu() end
  if ui.viewState().bearerMenuOpen then ui.toggleBearerMenu() end
  if ui.viewState().pickerOpen then ui.onComposerEvent("do-toggle") end
  ui.closeTtlView()
  ui.closeSettingsView()
  ui.closeHelp()
  ui.closeSasView()
  if ui.zoomOpen() then ui.closeZoom() end
end

-- Szpieg na destrukcyjnych akcjach logiki: klik w tlo nie moze ich
-- wywolac (norma: bez wywolywania akcji).
local function spyLogic()
  local calls = {}
  local base = _G.arkszept.logic
  local proxy = setmetatable({}, { __index = base })
  for _, fn in ipairs({ "doDeleteRemote", "removeEntry", "sendReaction",
      "mcDeleteAll", "submitContactForm" }) do
    if type(base[fn]) == "function" then
      proxy[fn] = function(...)
        calls[#calls + 1] = fn
        return base[fn](...)
      end
    end
  end
  _G.arkszept.logic = proxy
  package.loaded[PKG_LOGIC] = proxy
  return calls
end

local function restoreLogic()
  package.loaded[PKG_LOGIC] = nil
  local m = require(PKG_LOGIC)
  _G.arkszept.logic = m
end

-- ============ 121: domkniecie tranzytow bez wywolywania akcji ==========
-- Wspolistnienie: emoji + menu + warstwy wiadomosci (picker reakcji,
-- potwierdzenie kasowania wpisu) moga stac otwarte naraz; picker Do:
-- i menu nosnika sa wzajemnie rozlaczne z innymi warstwami, wiec
-- kazde testujemy osobno. Zoom domyka caly zbior przy OTWIERANIU —
-- testowany osobno.
local function t_close_transient_no_action()
  useContact()
  CONTACT.history = { { dir = "out", text = "probe", ts = 1 } }
  local calls = spyLogic()

  ui.onComposerEvent("emoji-toggle")
  ui.toggleMenu()
  ui.onHistoryEvent(CONTACT, "react-toggle", 1)
  ui.onHistoryEvent(CONTACT, "msg-del", 1)
  local st = ui.viewState()
  yes(st.emojiOpen, "emoji otwarte przed kliknieciem")
  yes(st.menuOpen, "menu otwarte przed kliknieciem")
  yes(st.reactPickerFor, "picker reakcji otwarty przed kliknieciem")
  yes(st.delConfirmEntry, "potwierdzenie kasowania otwarte przed kliknieciem")

  local closed = ui.onOutsideClick()
  eq(closed, true, "klik cos zamknal — wskazowka przemalowania")
  st = ui.viewState()
  no(st.emojiOpen, "emoji zamkniete")
  no(st.menuOpen, "menu zamkniete")
  no(st.reactPickerFor, "picker reakcji zamkniety")
  no(st.delConfirmEntry, "potwierdzenie kasowania wpisu zamkniete")
  eq(#CONTACT.history, 1, "wpis historii nietkniety")
  eq(#calls, 0, "zadna destrukcyjna akcja nie wywolana: "
    .. (#calls > 0 and calls[1] or "-"))
  restoreLogic()
  closeAll()
  ui.activeContact = nil
end

-- Picker Do: jako osobna tranzytowa warstwa:
local function t_close_picker()
  useContact()
  ui.onComposerEvent("do-toggle")
  yes(ui.viewState().pickerOpen, "picker Do: otwarty przed kliknieciem")
  eq(ui.onOutsideClick(), true, "picker zamkniety kliknieciem")
  no(ui.viewState().pickerOpen, "picker Do: zamkniety")
  closeAll()
  ui.activeContact = nil
end

-- Menu nosnika jako osobna tranzytowa warstwa:
local function t_close_bearer_menu()
  useContact()
  ui.toggleBearerMenu()
  yes(ui.viewState().bearerMenuOpen, "menu nosnika otwarte przed kliknieciem")
  eq(ui.onOutsideClick(), true, "menu nosnika zamkniete kliknieciem")
  no(ui.viewState().bearerMenuOpen, "menu nosnika zamkniete")
  closeAll()
  ui.activeContact = nil
end

-- Zoom wierzcholek stosu: klik w tlo domyka go i wywoluje adapter.close
-- (sprzatanie kanonicznej kopii pliku — bez tego pozostaje smiec).
local function t_close_zoom()
  useContact()
  local closedCalls = 0
  ui.setZoomAdapter({
    open = function() return true end,
    close = function() closedCalls = closedCalls + 1 end,
  })
  CONTACT.history = { { dir = "out", text = "probe", ts = 1,
    imgPath = "/tmp/x.png" } }
  yes(ui.openZoom(CONTACT.history[1]), "zoom otwarty przez adapter")
  yes(ui.zoomOpen(), "zoom otwarty przed kliknieciem")
  eq(ui.onOutsideClick(), true, "zoom zamkniety kliknieciem")
  no(ui.zoomOpen(), "zoom zamkniety")
  eq(closedCalls, 1, "adapter.close wywolany dokladnie raz")
  ui.setZoomAdapter(nil)
  closeAll()
  ui.activeContact = nil
end

-- Galaz renderHistory bez aktywnego kontaktu (warunkowy c w onOutsideClick)
local function t_nil_contact_branch()
  useContact()
  CONTACT.history = { { dir = "out", text = "probe", ts = 1 } }
  ui.onHistoryEvent(CONTACT, "msg-del", 1)
  yes(ui.viewState().delConfirmEntry, "potwierdzenie kasowania otwarte")
  ui.activeContact = nil
  local closed = ui.onOutsideClick()
  eq(closed, true, "zamkniecie warstw bez kontaktu")
  ui.activeContact = CONTACT
  no(ui.viewState().delConfirmEntry, "potwierdzenie skasowane")
  closeAll()
  ui.activeContact = nil
end

-- ============ 122: guard zamkniety, szkic zachowany ====================
local function t_dirty_guard_preserve_draft()
  useContact()
  local calls = spyLogic()
  ui.setInlineMode("edit")
  ui.setInlineValues("edit", { name = "Esk", genitive = "eska",
    dative = "eskowi" })
  yes(ui.inlineDirty(), "forma brudna (zmieniony dopełniacz)")
  -- proba otwarcia ustawien nad brudna forma = guard z odlozona akcja:
  ui.openSettingsView()
  yes(ui.guardActive(), "guard otwarty")
  eq(ui.viewState().settingsOpen, false, "ustawienia nie otwarte nad guardem")
  yes(ui.guardAction() ~= nil, "akcja odlozona na guardzie")

  local closed = ui.onOutsideClick()
  eq(closed, true, "guard zaliczony jako zamknieta warstwa")
  no(ui.guardActive(), "guard zamkniety")
  eq(ui.viewState().inlineMode, "edit", "forma edit nietknieta")
  yes(ui.inlineDirty(), "szkic zachowany (forma dalej brudna)")
  eq(ui.guardAction(), nil, "odlozona akcja anulowana z guardem")
  eq(#calls, 0, "odlozona akcja nie wykonana")

  -- sprzatanie: odrzuc zmiany i zamknij forme czysto
  ui.discardInlineChanges()
  ui.cancelInline()
  restoreLogic()
  closeAll()
  ui.activeContact = nil
end

-- ============ 123: potwierdzenie usuniecia kontaktu — kontakt zostaje ==
local function t_contact_delete_preserve_contact()
  useContact()
  local calls = spyLogic()
  ui.setInlineMode("confirmDelete")
  eq(ui.viewState().inlineMode, "confirmDelete",
    "tryb potwierdzenia usuniecia kontaktu aktywny")

  local closed = ui.onOutsideClick()
  eq(closed, true, "potwierdzenie zamkniete")
  eq(ui.viewState().inlineMode, nil, "tryb confirmDelete zdjety")
  eq(#ui.contacts, 1, "kontakt zachowany")
  eq(ui.contacts[1].machine.state, "sparowany",
    "maszyna kontaktu nietknieta")
  eq(#calls, 0, "usuniecie nie wywolane")
  restoreLogic()
  closeAll()
  ui.activeContact = nil
end

-- Widoki pelne i czysta forma inline NIE sa tranzytowe — tlo ich nie
-- domyka (norma: warstwy tranzytne; widoki pelne maja wlasne zamkniecia)
local function t_full_views_not_transient()
  useContact()
  local views = {
    { "ttl", function() ui.openTtlView() end,
      function() ui.closeTtlView() end, "ttlMenuOpen" },
    { "settings", function() ui.openSettingsView() end,
      function() ui.closeSettingsView() end, "settingsOpen" },
    { "help", function() ui.openHelp() end,
      function() ui.closeHelp() end, "helpOpen" },
    { "sas", function() ui.openSasView() end,
      function() ui.closeSasView() end, "sasViewOpen" },
  }
  for _, v in ipairs(views) do
    v[2]()
    yes(ui.viewState()[v[4]], v[1] .. " otwarte przed kliknieciem")
    local closed = ui.onOutsideClick()
    eq(closed, false, "klik w tlo nic nie zamknal nad widokiem " .. v[1])
    yes(ui.viewState()[v[4]], v[1] .. " nietkniety przez tlo")
    v[3]()
    no(ui.viewState()[v[4]], v[1] .. " zamkniety po sprzataniu")
  end
  -- czysta forma inline nie jest tranzytowa:
  ui.setInlineMode("add")
  ui.setInlineValues("add", {})
  eq(ui.viewState().inlineMode, "add", "czysta forma add otwarta")
  eq(ui.onOutsideClick(), false, "czysta forma nietknieta przez tlo")
  eq(ui.viewState().inlineMode, "add", "forma add dalej otwarta")
  ui.cancelInline()
  closeAll()
  ui.activeContact = nil
end

-- Nic otwarte: no-op z falszywa wskazowka przemalowania
local function t_noop()
  useContact()
  eq(ui.onOutsideClick(), false, "pusty stan: brak przemalowania")
  closeAll()
  ui.activeContact = nil
end

local function run()
  t_close_transient_no_action()
  t_close_picker()
  t_close_bearer_menu()
  t_close_zoom()
  t_nil_contact_branch()
  t_dirty_guard_preserve_draft()
  t_contact_delete_preserve_contact()
  t_full_views_not_transient()
  t_noop()
  _G.lfs = ORIG_LFS
end

return run
