-- MP-08/2: kontrakt wizualny — awatary i hover listy kontaktow 1:1
-- z norma (docs/PARITY-v1.json#/visualContract):
--   avatarColors [#d99a4e, #6fbf73, #9aa0ab, #e6e8ec] (cel: letter),
--   contactHoverToken surface-2.
-- Wymagania: MP-PARITY-133..135. Runner: tests/lua/run.lua.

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
local function no(v, msg) assert(not v, msg or "oczekiwano falszu") end
local function contains(hay, needle, msg)
  yes(tostring(hay):find(needle, 1, true), (msg or "zawiera")
    .. ": brak " .. tostring(needle) .. " w " .. tostring(hay))
end

local NORM_COLORS = { "#d99a4e", "#6fbf73", "#9aa0ab", "#e6e8ec" }

local CONTACT = { name = "Esk", genitive = "esk", dative = "eskowi",
  bearer = "szept", encryptOut = true, history = {},
  machine = { state = "sparowany", peerCaps = 1,
    session = { active = true } } }

local AVATAR_LABEL = "arkszeptPanel/list/1/av"
local NAME_LABEL = "arkszeptPanel/list/1/name"

local function style(name)
  return stub.state().widgets.styles[name]
end

local function labelText(name)
  local list = stub.state().widgets.echoes[name]
  return list and list[#list] or nil
end

local function paintList()
  ui.activeContact = nil
  ui.contacts = { CONTACT }
  host.repaint()
end

-- ============ 133..135: deskryptor 1:1 z norma ========================
local function t_descriptor_norm()
  local vc = ui.visualContract()
  eq(type(vc), "table", "deskryptor to tabela")
  eq(type(vc.avatarColors), "table", "133: avatarColors to tabela")
  eq(#vc.avatarColors, 4, "133: cztery kanoniczne barwy")
  for i, want in ipairs(NORM_COLORS) do
    eq(vc.avatarColors[i], want, "133: barwa " .. i)
  end
  eq(vc.avatarColorTarget, "letter", "134: cel barwy = litera")
  eq(vc.contactHoverToken, "surface-2", "135: token hoveru")
end

-- zwrocone tabele sa kopiami — mutacja nie zatruwa zrodla prawdy
local function t_descriptor_fresh_copy()
  local vc = ui.visualContract()
  vc.avatarColors[1] = "zatruwanie"
  vc.avatarColorTarget = "zatruwanie"
  vc.contactHoverToken = "zatruwanie"
  local b = ui.visualContract()
  eq(b.avatarColors[1], NORM_COLORS[1],
    "133: barwa nietknieta przez mutacje kopii")
  eq(b.avatarColorTarget, "letter", "134: cel nietkniety przez mutacje")
  eq(b.contactHoverToken, "surface-2", "135: token nietkniety przez mutacje")
end

-- ============ 133/134 natywnie: barwa awatara z deskryptora ===========
local function t_host_avatar_from_descriptor()
  paintList()
  local css = style(AVATAR_LABEL)
  yes(css, "awatar namalowany")
  contains(css, NORM_COLORS[1], "barwa awatara z deskryptora (pierwszy kontakt)")
  eq(labelText(AVATAR_LABEL), "E",
    "134: litera nazwiska jako awatar")
  contains(style(NAME_LABEL), "QLabel:hover", "135: klauzula hover na wierszu")

  -- host czyta palete dynamicznie z modelu (wiazanie, nie kopia):
  local orig = ui.visualContract
  ui.visualContract = function()
    return { avatarColors = { "#123456" }, avatarColorTarget = "letter",
      contactHoverToken = "surface-2" }
  end
  host.repaint()
  contains(style(AVATAR_LABEL), "#123456",
    "barwa awatara sledzi deskryptor modelu")
  ui.visualContract = orig

  -- galaz fallbacku: deskryptor bez avatarColors -> lokalna paleta
  ui.visualContract = function()
    return { avatarColorTarget = "letter", contactHoverToken = "surface-2" }
  end
  host.repaint()
  contains(style(AVATAR_LABEL), NORM_COLORS[1],
    "fallback do lokalnej palety przy braku avatarColors")
  ui.visualContract = orig
end

-- ============ 135 natywnie: hover rozwija token z deskryptora =========
local function t_host_hover_from_descriptor()
  local hoverOf = function()
    local css = tostring(style(NAME_LABEL))
    local clause = css:match("QLabel:hover%{[^}]+%}")
    yes(clause, "klauzula hover obecna")
    return clause
  end
  paintList()
  local tok = ui.ARKSZEPT_TOKENS
  contains(hoverOf(), tok.surface2,
    "hover z kanonicznego tokenu surface-2")
  -- wzorzec do porownan: klauzula hover przy normatywnym deskryptorze
  local normClause = hoverOf()

  -- wiazanie: podmiana tokenu hoveru w deskryptorze zmienia QSS
  local orig = ui.visualContract
  ui.visualContract = function()
    return { avatarColorTarget = "letter",
      contactHoverToken = "text" }
  end
  host.repaint()
  contains(hoverOf(), tok.text, "hover sledzi token z deskryptora")
  -- galaz fallbacku: token spoza slownika -> kanoniczny surface-2
  -- (hoverColor: TOK[klucz] lub TOK.surface2, straz typu); rendering
  -- identyczny z normatywnym tokenem surface-2
  ui.visualContract = function()
    return { avatarColorTarget = "letter",
      contactHoverToken = "nieznany-token" }
  end
  host.repaint()
  eq(hoverOf(), normClause,
    "hover: nieznany token -> rendering jak kanoniczny surface-2")
  ui.visualContract = orig
  host.repaint()
  contains(hoverOf(), tok.surface2,
    "hover wraca do kanonicznego tokenu po sprzataniu")
end

local function run()
  t_descriptor_norm()
  t_descriptor_fresh_copy()
  t_host_avatar_from_descriptor()
  t_host_hover_from_descriptor()
  _G.lfs = ORIG_LFS
end

return run
