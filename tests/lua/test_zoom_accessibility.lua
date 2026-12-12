-- MP-08/2: dostepnosc zoomu obrazu — deskryptor modelu 1:1 z norma i
-- natywne rownowazniki (tooltip zamiast aria-label, modalBlock jako
-- ariaModal, linia komend nietknieta jako brak fokusu do przeniesienia).
-- Norma (docs/PARITY-v1.json#/layers/imageZoomAccessibility):
--   role dialog, ariaModal true, ariaLabel "Podglad obrazu",
--   initialFocus true, focusTrap true, restoreFocus true.
-- Natywnie brak ARIA i API fokusu na labelach (UI-MUDLET.md, wyjatek
-- zarejestrowany w MP-04/4): deskryptor to zrodlo prawdy modelu;
-- host.lua realizuje etykiete tooltipem labeli. Wymagania:
--   MP-PARITY-125..130. Runner: tests/lua/run.lua.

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
-- natywny adapter zoomu rejestruje host.attach (wzorcem
-- test_zoom_layer.lua); stub dostarcza API widgetow, wiec attach
-- przechodzi — tooltip labeli zoomu idzie przez produkcyjny
-- zoomOverlayOpen:
assert(_G.arkszept.host.attach(), "attach w stubie")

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

local function useContact()
  ui.activeContact = CONTACT
  ui.contacts = { CONTACT }
end

local ZOOM_LABEL = "arkszeptPanel/imgprev/preview"

local function tooltip()
  return stub.state().widgets.tooltips[ZOOM_LABEL]
end

local function writeProbe()
  local home = stub.state().config.home
  os.execute('mkdir -p "' .. home .. '"')
  local path = home .. "/a11y-probe.png"
  local f = assert(io.open(path, "wb"))
  f:write("a11y-probe")
  f:close()
  return path
end

-- ============ 125..130: deskryptor 1:1 z norma ========================
local function t_descriptor_norm()
  local a = ui.zoomAccessibility()
  eq(type(a), "table", "deskryptor to tabela")
  eq(a.role, "dialog", "125: role dialog")
  eq(a.ariaModal, true, "126: ariaModal true")
  eq(a.ariaLabel, "Podgląd obrazu", "127: ariaLabel kanoniczna")
  eq(a.initialFocus, true, "128: initialFocus true")
  eq(a.focusTrap, true, "129: focusTrap true")
  eq(a.restoreFocus, true, "130: restoreFocus true")
end

-- zwrocona tabela jest kopia — mutacja nie zatruwa zrodla prawdy
local function t_descriptor_fresh_copy()
  local a = ui.zoomAccessibility()
  a.role = "zatruwanie"
  a.ariaLabel = "zatruwanie"
  local b = ui.zoomAccessibility()
  eq(b.role, "dialog", "role nietknieta przez mutacje kopii")
  eq(b.ariaLabel, "Podgląd obrazu", "ariaLabel nietknieta przez mutacje")
end

-- ============ 127 natywny rownowaznik: tooltip z deskryptora ==========
local function t_host_tooltip_from_descriptor()
  useContact()
  local probe = writeProbe()
  local entry = { dir = "in", text = "obraz", ts = 1,
    image = { path = probe } }
  yes(ui.openZoom(entry), "zoom otwarty przez natywny adapter hosta")
  local tt = tooltip()
  yes(tt, "tooltip labeli zoomu ustawiony")
  eq(tt, "Podgląd obrazu — kliknij, aby zamknąć",
    "tooltip zlozony z ariaLabel deskryptora")
  ui.closeZoom()

  -- host czyta etykiete dynamicznie z modelu (wiazanie, nie kopia):
  local orig = ui.zoomAccessibility
  ui.zoomAccessibility = function()
    return { role = "dialog", ariaModal = true,
      ariaLabel = "Etykieta testowa", initialFocus = true,
      focusTrap = true, restoreFocus = true }
  end
  yes(ui.openZoom(entry), "zoom otwarty z podmienionym deskryptorem")
  eq(tooltip(), "Etykieta testowa — kliknij, aby zamknąć",
    "tooltip sledzi deskryptor modelu")
  ui.closeZoom()
  -- galaz fallbacku: deskryptor bez ariaLabel -> kanoniczna etykieta
  ui.zoomAccessibility = function()
    return { role = "dialog", ariaModal = true }
  end
  yes(ui.openZoom(entry), "zoom otwarty z deskryptorem bez etykiety")
  eq(tooltip(), "Podgląd obrazu — kliknij, aby zamknąć",
    "fallback do kanonicznej etykiety przy braku ariaLabel")
  ui.closeZoom()
  ui.zoomAccessibility = orig
  no(ui.zoomOpen(), "zoom zamkniety po sprzataniu")
  ui.activeContact = nil
end

-- ============ 126 natywny rownowaznik: modalBlock =====================
local function t_modal_analog()
  useContact()
  local probe = writeProbe()
  local entry = { dir = "in", text = "obraz", ts = 1,
    image = { path = probe } }
  no(ui.modalBlock(), "brak blokady modalnej na pustym stanie")
  yes(ui.openZoom(entry), "zoom otwarty")
  yes(ui.modalBlock(), "zoom otwarty = blokada modalna (ariaModal)")
  yes(ui.closeZoom(), "zoom zamkniety")
  no(ui.modalBlock(), "blokada modalna zdjeta po zamknieciu")
  ui.activeContact = nil
end

local function run()
  t_descriptor_norm()
  t_descriptor_fresh_copy()
  t_host_tooltip_from_descriptor()
  t_modal_analog()
  _G.lfs = ORIG_LFS
end

return run
