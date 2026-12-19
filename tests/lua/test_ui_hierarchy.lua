-- U2 hierarchia wpisu: znacznik kierunku (▸ out / ◂ in / • info),
-- kolumna czasu (HH:MM z h.ts), meta zagregowana w rzędzie pomocniczym
-- na tle bg (nie na dirBg), empty state jako pelnoszerokosciowa karta
-- na surface. Zachowania interakcyjne (delConfirm, timedHidden) bez
-- zmian. Runner: tests/lua/run.lua.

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
local logic = loaded.logic
local wiring = loaded.wiring

local CONS = "arkszeptPanel/hist/console"
local HIST_CHAR_W = 12 * 0.625

-- Tokeny (jak w host.lua): bg #14161a, surface #1d2026.
local BG_RGB = "20,22,26"
local SURFACE_RGB = "29,32,38"

local contactReady = false
local function openWithContact()
  if not contactReady then
    savePrefs("arkszept.width_mode", "waska")
    stub.feedAlias("/arkszept")
    wiring.addContact("Hieronim", "hieronia", "hieronimowi")
    host.repaint()
    assert(stub.click("arkszeptPanel/list/1/name"), "klik wiersza kontaktu")
    host.repaint()
    contactReady = true
  end
end

local function consoleWidth()
  local rec = stub.state().widgets.byName[CONS]
  assert(rec and type(rec.w) == "number", "szerokosc konsoli ze stubu")
  return rec.w
end

local function availChars()
  return math.floor(consoleWidth() / HIST_CHAR_W)
end

local function charsOf(str)
  local n = 0
  for i = 1, string.len(str) do
    local b = string.byte(str, i)
    if b < 128 or b > 191 then n = n + 1 end
  end
  return n
end

-- Zakres linii zawierajacej needle: (indexy echoes) od poprzedniego
-- "\n" (wyl.) do konczacego "\n" (wyl.). Stub trzyma naglowek
-- "<fg:bg>" w tresci wpisu — widoczna tresc = bez naglowka.
local function lineRange(needle)
  local echoes = stub.echoesOf(CONS)
  local hit = nil
  for i, e in ipairs(echoes) do
    if string.find(e, needle, 1, true) then hit = i break end
  end
  assert(hit, "wpis z '" .. needle .. "' w konsoli")
  local startLn = hit
  while startLn > 1 and echoes[startLn - 1] ~= "\n" do
    startLn = startLn - 1
  end
  local last = #echoes
  for i = hit, #echoes do
    if echoes[i] == "\n" then last = i - 1 break end
  end
  return echoes, startLn, last
end

local function stripped(e)
  return string.gsub(e, "^<[%d,:]+>", "")
end

-- --- H1: empty state = pelnoszerokosciowe wiersze na surface ---
local function t_empty_state_surface_card()
  openWithContact()
  local echoes = stub.echoesOf(CONS)
  local hit = nil
  for i, e in ipairs(echoes) do
    if string.find(e, "szyfrowane szepty", 1, true) then hit = i break end
  end
  assert(hit, "tytul empty state w konsoli")
  local head = string.match(echoes[hit], "^<[%d,]+:([%d,]+)>")
  assert(head == SURFACE_RGB,
    "tlo wiersza empty state = surface " .. SURFACE_RGB .. ", jest: "
      .. tostring(head))
  local _, s, l = lineRange("szyfrowane szepty")
  local sum = 0
  for i = s, l do sum = sum + charsOf(stripped(echoes[i])) end
  assert(sum == availChars(),
    "wiersz empty state dopelniony do " .. availChars() .. ", jest: "
      .. sum)
end

-- --- H2: znaczniki kierunku na rzedzie wiadomosci ---
local function t_direction_markers()
  openWithContact()
  logic.appendHistory(ui.activeContact, { ts = 1, dir = "in",
    kind = "msg", text = "wpisIn" })
  logic.appendHistory(ui.activeContact, { ts = 1, dir = "out",
    kind = "msg", text = "wpisOut" })
  logic.appendHistory(ui.activeContact, { ts = 1, dir = "info",
    kind = "info", text = "wpisInfo" })
  host.repaint()
  local _, s, l = lineRange("wpisIn")
  local row = ""
  for i = s, l do row = row .. stripped(stub.echoesOf(CONS)[i]) end
  assert(string.find(row, "◂ ", 1, true) ~= nil,
    "znacznik ◂ przy wpisie przychodzacym, wiersz: " .. row)
  assert(string.find(row, "%[szept%]") == nil,
    "etykieta kanalu znika z rzedu wiadomosci, wiersz: " .. row)
  _, s, l = lineRange("wpisOut")
  row = ""
  for i = s, l do row = row .. stripped(stub.echoesOf(CONS)[i]) end
  assert(string.find(row, "▸ ", 1, true) ~= nil,
    "znacznik ▸ przy wpisie wychodzacym, wiersz: " .. row)
  _, s, l = lineRange("wpisInfo")
  row = ""
  for i = s, l do row = row .. stripped(stub.echoesOf(CONS)[i]) end
  assert(string.find(row, "• ", 1, true) ~= nil,
    "znacznik • przy wpisie info, wiersz: " .. row)
end

-- --- H3: kolumna czasu w rzedzie pomocniczym ---
local function t_timestamp_column()
  openWithContact()
  logic.appendHistory(ui.activeContact, { ts = 1, dir = "in",
    kind = "msg", text = "wpisZegar" })
  logic.appendHistory(ui.activeContact, { dir = "in", kind = "msg",
    text = "wpisBezCzasu" })
  host.repaint()
  local expected = os.date("%H:%M", 1)
  local echoes, s, l = lineRange("wpisZegar")
  -- Rzad pomocniczy = poprzednia niepusta linia przed rzedem wiadomosci.
  local helperLn = s - 2
  while helperLn > 1 and echoes[helperLn] == "\n" do
    helperLn = helperLn - 1
  end
  local helper = stripped(echoes[helperLn])
  assert(string.match(helper, "^ +%d%d:%d%d · %[szept%]$")
      and string.find(helper, expected, 1, true) ~= nil,
    "rzad pomocniczy z kolumna czasu 'HH:MM · [szept]', jest: "
      .. helper)
  echoes = stub.echoesOf(CONS)
  local hit = nil
  for i, e in ipairs(echoes) do
    if string.find(e, "wpisBezCzasu", 1, true) then hit = i break end
  end
  assert(hit, "wpis bez ts w konsoli")
  local hs = hit
  while hs > 1 and echoes[hs - 1] ~= "\n" do hs = hs - 1 end
  local helper2 = stripped(echoes[hs - 2])
  assert(string.match(helper2, "^ +%[szept%]$"),
    "wpis bez ts: rzad pomocniczy bez czasu, jest: " .. helper2)
end

-- --- H4: meta zagregowana w rzedzie pomocniczym na tle bg ---
local function t_meta_helper_row()
  openWithContact()
  logic.appendHistory(ui.activeContact, { ts = 1, dir = "in",
    kind = "msg", text = "wpisMeta", bearer = "telepatia",
    expiresAt = 3600000 })
  host.repaint()
  local echoes, s, l = lineRange("zniknie za")
  assert(s == l, "meta (telepatia + TTL) w jednym rzedzie, nie dwa")
  local bg = string.match(echoes[s], "^<[%d,]+:([%d,]+)>")
  assert(bg == BG_RGB,
    "rzad pomocniczy na tle bg " .. BG_RGB .. ", jest: " .. tostring(bg))
  local line = stripped(echoes[s])
  assert(string.find(line, "≋ telepatia", 1, true) ~= nil
      and string.find(line, " · ", 1, true) ~= nil,
    "czesci meta polaczone ' · ', linia: " .. line)
  -- Rzad pomocniczy nie jest dopelniany: jedno echo = brak wywolania
  -- padRow (padding byłby osobnym echem w tej samej linii).
  assert(charsOf(line) == charsOf(stripped(echoes[s])),
    "rzad pomocniczy bez dopelnienia, linia: " .. line)
  -- Rzad wiadomosci zostaje na surface (pelnoszerokosciowy).
  local _, ms, ml = lineRange("wpisMeta")
  local msgBg = string.match(echoes[ms], "^<[%d,]+:([%d,]+)>")
  assert(msgBg == SURFACE_RGB,
    "rzad wiadomosci na surface " .. SURFACE_RGB .. ", jest: "
      .. tostring(msgBg))
end

-- --- H5: decyzja UI-D14 udokumentowana ---
local function t_doc_u2d14()
  local f = assert(io.open("docs/UI-MUDLET.md", "rb"))
  local body = f:read("*a")
  f:close()
  assert(string.find(body, "UI%-D14", 1) ~= nil,
    "sekcja UI-D14 w docs/UI-MUDLET.md")
  assert(string.find(body, "Hierarchia wpisu", 1) ~= nil,
    "opis hierarchii wpisu w docs/UI-MUDLET.md")
end

local tests = {
  { name = "empty state jako karta surface", fn = t_empty_state_surface_card },
  { name = "znaczniki kierunku", fn = t_direction_markers },
  { name = "kolumna czasu", fn = t_timestamp_column },
  { name = "meta w rzedzie pomocniczym", fn = t_meta_helper_row },
  { name = "decyzja UI-D14 udokumentowana", fn = t_doc_u2d14 },
}

local failed = 0
for _, tc in ipairs(tests) do
  local ok, err = pcall(tc.fn)
  if ok then
    print("PASS ui-hierarchy/" .. tc.name)
  else
    failed = failed + 1
    print("FAIL ui-hierarchy/" .. tc.name .. ": " .. tostring(err))
  end
end
if failed > 0 then
  print("ui-hierarchy: " .. failed .. " niezdane")
  os.exit(1)
end
print("ui-hierarchy: " .. #tests .. " passed")
