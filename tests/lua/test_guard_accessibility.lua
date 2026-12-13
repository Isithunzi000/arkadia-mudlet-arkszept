-- MP-08/2: dostepnosc guarda niezapisanych zmian — deskryptor modelu 1:1
-- z norma i natywny rownowaznik (tooltip zamiast aria-label na labelach,
-- UI-MUDLET.md, wyjatek zarejestrowany MP-04/4).
-- Norma (docs/PARITY-v1.json#/layers/dirtyGuardAccessibility):
--   role alertdialog, ariaLabel "Niezapisane zmiany".
-- Wymagania: MP-PARITY-131..132. Runner: tests/lua/run.lua.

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
-- produkcyjne malowanie guarda (host.paintForm) wymaga attach i
-- otwartego okna — wzorzec test_zoom_accessibility / test_host:
assert(_G.arkszept.host.attach(), "attach w stubie")
_G.arkszept.host.open()

local ui = _G.arkszept.ui
local host = _G.arkszept.host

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

local GUARD_LABEL = "arkszeptPanel/form/guard"

local function tooltip()
  return stub.state().widgets.tooltips[GUARD_LABEL]
end

-- brudna forma edit (zmieniony dopełniacz) + guard z odlozona akcja
local function makeDirtyGuard()
  ui.activeContact = CONTACT
  ui.contacts = { CONTACT }
  ui.setInlineMode("edit")
  ui.setInlineValues("edit", { name = "Esk", genitive = "eska",
    dative = "eskowi" })
  yes(ui.inlineDirty(), "forma brudna przed otwarciem guarda")
  ui.openSettingsView()
  yes(ui.guardActive(), "guard otwarty nad brudna forma")
end

local function cleanupGuard()
  ui.discardInlineChanges()
  ui.cancelInline()
  ui.removeInlineGuard()
  ui.activeContact = nil
  ui.contacts = {}
end

-- ============ 131..132: deskryptor 1:1 z norma ========================
local function t_descriptor_norm()
  local a = ui.guardAccessibility()
  eq(type(a), "table", "deskryptor to tabela")
  eq(a.role, "alertdialog", "131: role alertdialog")
  eq(a.ariaLabel, "Niezapisane zmiany", "132: ariaLabel kanoniczna")
end

-- zwrocona tabela jest kopia — mutacja nie zatruwa zrodla prawdy
local function t_descriptor_fresh_copy()
  local a = ui.guardAccessibility()
  a.role = "zatruwanie"
  a.ariaLabel = "zatruwanie"
  local b = ui.guardAccessibility()
  eq(b.role, "alertdialog", "role nietknieta przez mutacje kopii")
  eq(b.ariaLabel, "Niezapisane zmiany",
    "ariaLabel nietknieta przez mutacje kopii")
end

-- 132: galaz fallbacku — deskryptor czyta przez M.UI_TEXTS (straz typu);
-- rejestr niedostepny -> kanoniczne brzmienie z twardej kopii
local function t_fallback_without_registry()
  local orig = ui.UI_TEXTS
  ui.UI_TEXTS = nil
  local a = ui.guardAccessibility()
  eq(a.ariaLabel, "Niezapisane zmiany",
    "132: fallback kanoniczny przy braku rejestru UI_TEXTS")
  eq(a.role, "alertdialog", "132: role bez rejestru")
  ui.UI_TEXTS = orig
  eq(ui.guardAccessibility().ariaLabel, orig.GUARD_ARIA,
    "132: rejestr przywrocony po sprzataniu")
end

-- ============ 132 natywny rownowaznik: tooltip z deskryptora ==========
local function t_host_tooltip_from_descriptor()
  makeDirtyGuard()
  host.repaint()
  local tt = tooltip()
  yes(tt, "tooltip paska guarda ustawiony")
  eq(tt, "Niezapisane zmiany", "tooltip z ariaLabel deskryptora")

  -- host czyta etykiete dynamicznie z modelu (wiazanie, nie kopia):
  local orig = ui.guardAccessibility
  ui.guardAccessibility = function()
    return { role = "alertdialog", ariaLabel = "Etykieta testowa" }
  end
  host.repaint()
  eq(tooltip(), "Etykieta testowa", "tooltip sledzi deskryptor modelu")

  -- galaz fallbacku: deskryptor bez ariaLabel -> kanoniczna etykieta
  ui.guardAccessibility = function()
    return { role = "alertdialog" }
  end
  host.repaint()
  eq(tooltip(), "Niezapisane zmiany",
    "fallback do kanonicznej etykiety przy braku ariaLabel")
  ui.guardAccessibility = orig

  -- guard zamkniety przez Wróć (removeInlineGuard) -> tooltip nietkniety
  -- przez zamkniecie; forma brudna zachowana
  cleanupGuard()
  no(ui.guardActive(), "guard zamkniety po sprzataniu")
end

-- guard jako alertdialog: modalnosc strukturalna — modalBlock w czasie
-- guarda (blokuje nawigacje), po zamknieciu guarda z powrotem false
local function t_alertdialog_modal_analog()
  no(ui.modalBlock(), "brak blokady modalnej na pustym stanie")
  makeDirtyGuard()
  yes(ui.modalBlock(), "guard widoczny = blokada modalna (alertdialog)")
  ui.removeInlineGuard()
  no(ui.modalBlock(), "blokada modalna zdjeta po zamknieciu guarda")
  cleanupGuard()
end

local function run()
  t_descriptor_norm()
  t_descriptor_fresh_copy()
  t_fallback_without_registry()
  t_host_tooltip_from_descriptor()
  t_alertdialog_modal_analog()
  _G.lfs = ORIG_LFS
end

return run
