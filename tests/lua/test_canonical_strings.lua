-- MP-08/2: stringi kanoniczne i typografia emoji — rejestr 1:1 z norma
-- (docs/PARITY-v1.json#/visualContract): canonicalStrings
-- (settingsUnavailableDuringRecording, telepathyOvercapTooltip,
-- imageZoomAriaLabel, dirtyGuardAriaLabel) jako jedyne zrodlo prawdy
-- etykiet zoomu/guarda/tooltipu overcapu; emojiAppearance
-- "match-dargoth-size-layout-and-typography".
-- Wymagania: MP-PARITY-140..142. Runner: tests/lua/run.lua.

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
assert(_G.arkszept.host.attach(), "attach w stubie")
_G.arkszept.host.open()

local ui = _G.arkszept.ui
local host = _G.arkszept.host

local function eq(a, b, msg)
  assert(a == b, (msg or "rownosc") .. ": " .. tostring(a)
    .. " ~= " .. tostring(b))
end
local function yes(v, msg) assert(v, msg or "oczekiwano prawdy") end

local CONTACT = { name = "Esk", genitive = "esk", dative = "eskowi",
  bearer = "szept", encryptOut = true, history = {},
  machine = { state = "sparowany", peerCaps = 1,
    session = { active = true } } }

local LINES_CHIP = "arkszeptPanel/top/lines"

local function tooltip(name)
  return stub.state().widgets.tooltips[name]
end

-- ============ 140..141: rejestr stringow kanonicznych ================
local function t_canonical_norm()
  local cs = ui.canonicalStrings()
  eq(type(cs), "table", "rejestr to tabela")
  eq(cs.imageZoomAriaLabel, "Podgląd obrazu", "140: etykieta zoomu")
  eq(cs.dirtyGuardAriaLabel, "Niezapisane zmiany", "141: etykieta guarda")
  eq(cs.settingsUnavailableDuringRecording,
    "Dostępne po zakończeniu nagrywania",
    "stringi: ustawienia niedostepne w nagrywaniu")
  eq(cs.telepathyOvercapTooltip,
    "Za długie na telepatię — skróć albo przełącz nośnik na szept",
    "stringi: tooltip overcapu telepatii")
end

-- zwrocona tabela jest kopia — mutacja nie zatruwa zrodla prawdy
local function t_canonical_fresh_copy()
  local cs = ui.canonicalStrings()
  cs.imageZoomAriaLabel = "zatruwanie"
  cs.dirtyGuardAriaLabel = "zatruwanie"
  local b = ui.canonicalStrings()
  eq(b.imageZoomAriaLabel, "Podgląd obrazu",
    "140: etykieta zoomu nietknieta przez mutacje")
  eq(b.dirtyGuardAriaLabel, "Niezapisane zmiany",
    "141: etykieta guarda nietknieta przez mutacje")
end

-- 140/141: deskryptory dostepnosci czytaja etykiety z tego samego
-- zrodla co rejestr kanoniczny (jedno zrodlo prawdy, nie dwie kopie)
local function t_descriptors_share_source()
  local cs = ui.canonicalStrings()
  eq(ui.zoomAccessibility().ariaLabel, cs.imageZoomAriaLabel,
    "140: zoom czyta etykiete ze zrodla kanonicznego")
  eq(ui.guardAccessibility().ariaLabel, cs.dirtyGuardAriaLabel,
    "141: guard czyta etykiete ze zrodla kanonicznego")
end

-- ============ 142: typografia/uklad emoji =============================
local function t_emoji_appearance()
  local vc = ui.visualContract()
  eq(vc.emojiAppearance, "match-dargoth-size-layout-and-typography",
    "142: token wygladu emoji 1:1 z norma")
end

-- ============ stringi kanoniczne natywnie: tooltip overcapu ===========
local function t_host_overcap_tooltip()
  ui.activeContact = CONTACT
  ui.contacts = { CONTACT }
  -- szkic ponad cap ramki telepatii -> licznik linii z tooltipem:
  appendCmdLine("arkszeptPanel/composer/input", string.rep("a", 5000))
  host.repaint()
  eq(tooltip(LINES_CHIP), ui.canonicalStrings().telepathyOvercapTooltip,
    "tooltip overcapu ze zrodla kanonicznego")

  -- wiazanie: podmiana rejestru zmienia tooltip (czytane dynamicznie)
  local orig = ui.canonicalStrings
  ui.canonicalStrings = function()
    return { telepathyOvercapTooltip = "Etykieta testowa" }
  end
  host.repaint()
  eq(tooltip(LINES_CHIP), "Etykieta testowa",
    "tooltip overcapu sledzi rejestr kanoniczny")
  -- galaz fallbacku: rejestr bez klucza -> kanoniczne brzmienie
  ui.canonicalStrings = function() return {} end
  host.repaint()
  eq(tooltip(LINES_CHIP),
    "Za długie na telepatię — skróć albo przełącz nośnik na szept",
    "fallback do kanonicznego brzmienia przy braku klucza")
  -- galaz fallbacku: rejestr niedostepny (nil) -> kanoniczne brzmienie
  ui.canonicalStrings = nil
  host.repaint()
  eq(tooltip(LINES_CHIP),
    "Za długie na telepatię — skróć albo przełącz nośnik na szept",
    "fallback przy braku rejestru (canonicalStrings = nil)")
  ui.canonicalStrings = orig
  ui.activeContact = nil
  ui.contacts = {}
end

local function run()
  t_canonical_norm()
  t_canonical_fresh_copy()
  t_descriptors_share_source()
  t_emoji_appearance()
  t_host_overcap_tooltip()
  _G.lfs = ORIG_LFS
end

return run
