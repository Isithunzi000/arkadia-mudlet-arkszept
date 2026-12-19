-- U3 chrome: wspolny standard otoczenia (UI-D15) — topbar jako
-- pelnoszerokosciowa belka surface (tlo tworzone przed elementami,
-- wiec pod nimi), elementy topbara na surface, wiersze listy kontaktow
-- jako pelnoszerokosciowa smuga surface (etykieta imienia szeroka na
-- wiersz), podglad wpisu na surface, pasek statusu na surface.
-- Overlaye/modale zostaja w konwencji UI-D12 (swiadomy zakres).
-- Runner: tests/lua/run.lua.

local stub = assert(loadfile("tests/lua/mudlet_stub.lua"))()
stub.install()
_G.arkszept = { crypto = {} }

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

os.execute('rm -rf "' .. stub.state().config.home .. '"')

local MODULES = { "version", "base32", "utf8", "caps", "emoji",
  "gmcp_objects", "ios", "storage", "timers", "wire", "vos", "webm",
  "transport", "wav", "vos_io", "vos_controller", "vos_receiver", "logic", "ui",
  "host", "updater", "wiring" }
for _, name in ipairs(MODULES) do
  package.loaded["arkszept." .. name] = nil
end
for _, name in ipairs(MODULES) do
  package.preload["arkszept." .. name] = function()
    return assert(loadfile("src/arkszept/" .. name .. ".lua"))()
  end
end
local loaded = {}
for _, name in ipairs(MODULES) do
  local m = require("arkszept." .. name)
  assert(m ~= nil, "modul " .. name .. " zwrocil nil")
  loaded[name] = m
  _G.arkszept[name] = m
end

local ui = loaded.ui
local host = loaded.host
local wiring = loaded.wiring

local SURFACE = "#1d2026"
local TOP_BG = "arkszeptPanel/top/bg"
local TOP_TITLE = "arkszeptPanel/top/title"

local contactReady = false
local function openWithContact()
  if not contactReady then
    savePrefs("arkszept.width_mode", "waska")
    stub.feedAlias("/arkszept")
    wiring.addContact("Miroslaw", "miroslawa", "miroslawowi")
    host.repaint()
    assert(stub.click("arkszeptPanel/list/1/name"), "klik wiersza kontaktu")
    host.repaint()
    contactReady = true
  end
end

local function W() return stub.state().widgets end

local function styleOf(name)
  local s = W().styles[name]
  assert(s, "style labelu " .. name)
  return s
end

local function creationIndex(name)
  for i, rec in ipairs(W().created) do
    if rec.name == name then return i end
  end
  return nil
end

-- --- C1: topbar = pelnoszerokosciowa belka surface ---
local function t_topbar_surface_strip()
  openWithContact()
  local rec = W().byName[TOP_BG]
  assert(rec, "label tla topbara istnieje")
  assert(rec.w >= 300 and rec.h == 30,
    "belka topbara pelna szerokosc i wysokosc 30, jest: "
      .. tostring(rec.w) .. "x" .. tostring(rec.h))
  assert(string.find(styleOf(TOP_BG), "background%-color: " .. SURFACE)
      ~= nil, "belka topbara na surface: " .. styleOf(TOP_BG))
end

-- --- C2: tlo topbara leży POD elementami (kolejnosc tworzenia) ---
local function t_topbar_zorder()
  openWithContact()
  local bgIdx = creationIndex(TOP_BG)
  local titleIdx = creationIndex(TOP_TITLE)
  assert(bgIdx and titleIdx and bgIdx < titleIdx,
    "tlo topbara utworzone przed tytulem: bg=" .. tostring(bgIdx)
      .. " title=" .. tostring(titleIdx))
end

-- --- C3: elementy topbara na surface ---
local function t_topbar_elements_surface()
  openWithContact()
  for _, name in ipairs({ TOP_TITLE, "arkszeptPanel/top/gear",
      "arkszeptPanel/top/menu", "arkszeptPanel/top/bearer",
      "arkszeptPanel/top/back" }) do
    assert(string.find(styleOf(name),
        "background%-color: " .. SURFACE) ~= nil,
      "element topbara na surface: " .. name .. ": " .. styleOf(name))
  end
end

-- --- C4: wiersz listy = pelnoszerokosciowa smuga surface ---
local function t_list_row_surface_strip()
  openWithContact()
  local nameRec = W().byName["arkszeptPanel/list/1/name"]
  assert(nameRec, "etykieta imienia w wierszu listy")
  -- Prawa krawedz wiersza: etykieta "sparuj" (kontakt niesparowany)
  -- siedzi na końcu wiersza.
  local sp = W().byName["arkszeptPanel/list/1/sparuj"]
  assert(sp, "etykieta sparuj w wierszu")
  local rowRight = sp.x + sp.w
  assert(nameRec.x + nameRec.w >= rowRight - 4,
    "etykieta imienia szeroka na wiersz (koniec " .. tostring(nameRec.x
      + nameRec.w) .. " >= " .. tostring(rowRight - 4) .. ")")
  assert(string.find(styleOf("arkszeptPanel/list/1/name"),
      "background%-color: " .. SURFACE) ~= nil,
    "etykieta imienia na surface")
  assert(string.find(styleOf("arkszeptPanel/list/1/prev"),
      "background%-color: " .. SURFACE) ~= nil,
    "podglad wpisu na surface")
end

-- --- C5: pasek statusu na surface ---
local function t_status_surface()
  openWithContact()
  assert(string.find(styleOf("arkszeptPanel/status/text"),
      "background%-color: " .. SURFACE) ~= nil,
    "pasek statusu na surface: "
      .. styleOf("arkszeptPanel/status/text"))
end

-- --- C6: decyzja UI-D15 udokumentowana ---
local function t_doc_u3d15()
  local f = assert(io.open("docs/UI-MUDLET.md", "rb"))
  local body = f:read("*a")
  f:close()
  assert(string.find(body, "UI%-D15", 1) ~= nil,
    "sekcja UI-D15 w docs/UI-MUDLET.md")
  assert(string.find(body, "Chrome", 1) ~= nil,
    "opis zakresu chrome w docs/UI-MUDLET.md")
end

local tests = {
  { name = "topbar jako belka surface", fn = t_topbar_surface_strip },
  { name = "tlo topbara pod elementami", fn = t_topbar_zorder },
  { name = "elementy topbara na surface", fn = t_topbar_elements_surface },
  { name = "wiersz listy jako smuga surface", fn = t_list_row_surface_strip },
  { name = "pasek statusu na surface", fn = t_status_surface },
  { name = "decyzja UI-D15 udokumentowana", fn = t_doc_u3d15 },
}

local failed = 0
for _, tc in ipairs(tests) do
  local ok, err = pcall(tc.fn)
  if ok then
    print("PASS ui-chrome/" .. tc.name)
  else
    failed = failed + 1
    print("FAIL ui-chrome/" .. tc.name .. ": " .. tostring(err))
  end
end
if failed > 0 then
  print("ui-chrome: " .. failed .. " niezdane")
  os.exit(1)
end
print("ui-chrome: " .. #tests .. " passed")
