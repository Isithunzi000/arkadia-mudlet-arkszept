-- U1 flat-row: standard wizualny historii w porcie (UI-D8).
-- Zachowania: tlo konsoli z tokenu bg, stala czcionka historii,
-- pelnoszerokosciowe wiersze wpisow (padding do szerokosci konsoli,
-- klamp bez zawijania dla wpisow dluzszych niz szerokosc), zapis
-- decyzji UI-D8 w docs/UI-MUDLET.md.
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
local logic = loaded.logic
local wiring = loaded.wiring

local CONS = "arkszeptPanel/hist/console"
local HIST_FONT = "DejaVu Sans Mono"
local HIST_FONT_SIZE = 12
local HIST_CHAR_W = HIST_FONT_SIZE * 0.625

local function W() return stub.state().widgets end

-- Jeden kontakt na plik: lista sortuje aktywnoscia, wiec powtarzane
-- addContact dublami psulyby numeracje wierszy miedzy testami.
local contactReady = false
local function openWithContact()
  if not contactReady then
    -- Determinizm w suite (jeden proces, prefs z innych suitow):
    -- wymuszamy waski tryb layoutu przed otwarciem panelu.
    savePrefs("arkszept.width_mode", "waska")
    stub.feedAlias("/arkszept")
    wiring.addContact("Kazik", "kazika", "kazikowi")
    host.repaint()
    assert(stub.click("arkszeptPanel/list/1/name"), "klik wiersza kontaktu")
    host.repaint()
    contactReady = true
  end
end

local function consoleWidth()
  local rec = W().byName[CONS]
  assert(rec and type(rec.w) == "number", "szerokosc konsoli ze stubu")
  return rec.w
end

-- Dlugosc w znakach UTF-8 (jak charsLen w rendererze): bajty
-- kontynuacji 0x80-0xBF nie licza sie jako znaki.
local function charsOf(str)
  local n = 0
  for i = 1, string.len(str) do
    local b = string.byte(str, i)
    if b < 128 or b > 191 then n = n + 1 end
  end
  return n
end

-- Stub decho trzyma naglowek "<fg:bg>" w tresci wpisu; widoczna
-- tresc = bez naglowka. Suma widocznych znakow CAŁEJ linii zawierajacej
-- `needle` (miedzy wpisami "\n", wylacznie). Padding wchodzi w sklad
-- sumy — rowna sie szerokosci konsoli w znakach.
local function lineVisibleSum(needle)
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
  local sum = 0
  for i = startLn, #echoes do
    local e = echoes[i]
    if e == "\n" then return sum end
    sum = sum + charsOf(string.gsub(e, "^<[%d,:]+>", ""))
  end
  return sum
end

-- --- T1: tlo konsoli historii = token bg (#14161a -> 20,22,26) ---
local function t_console_bg()
  openWithContact()
  logic.appendHistory(ui.activeContact, { ts = 1, dir = "in", kind = "msg",
    text = "probe" })
  host.repaint()
  local bgc = W().bgc[CONS]
  assert(bgc and bgc[1] == 20 and bgc[2] == 22 and bgc[3] == 26,
    "tlo konsoli = token bg 20,22,26, jest: "
      .. tostring(bgc and table.concat(bgc, ",")))
end

-- --- T2: stala czcionka i rozmiar historii ---
local function t_console_font()
  openWithContact()
  logic.appendHistory(ui.activeContact, { ts = 1, dir = "in", kind = "msg",
    text = "probe" })
  host.repaint()
  assert(W().fonts[CONS] == HIST_FONT,
    "rodzina czcionki " .. HIST_FONT .. ", jest: "
      .. tostring(W().fonts[CONS]))
  assert(W().fontsizes[CONS] == HIST_FONT_SIZE,
    "rozmiar czcionki " .. tostring(HIST_FONT_SIZE) .. ", jest: "
      .. tostring(W().fontsizes[CONS]))
end

-- --- T3: wiersz wpisu jest pelnoszerokosciowy (padding do szerokosci) ---
local function t_row_full_width()
  openWithContact()
  logic.appendHistory(ui.activeContact, { ts = 1, dir = "in", kind = "msg",
    text = "abc" })
  host.repaint()
  assert(host._layoutMode() == "single",
    "layout single po wymuszeniu waskiego trybu")
  local availChars = math.floor(consoleWidth() / HIST_CHAR_W)
  local sum = lineVisibleSum("abc")
  assert(sum == availChars,
    "widoczna dlugosc wiersza = " .. availChars .. " (padding do pelnej "
      .. "szerokosci), jest: " .. sum)
end

-- --- T3b: padding liczony w znakach, nie bajtach (UTF-8) ---
local function t_row_multibyte_chars()
  openWithContact()
  assert(host._layoutMode() == "single", "layout single w tescie UTF-8")
  logic.appendHistory(ui.activeContact, { ts = 1, dir = "in", kind = "msg",
    text = "ąb" })
  logic.appendHistory(ui.activeContact, { ts = 1, dir = "in", kind = "msg",
    text = "widmo", expiresAt = 3600000 })
  host.repaint()
  local availChars = math.floor(consoleWidth() / HIST_CHAR_W)
  local sum = lineVisibleSum("ąb")
  assert(sum == availChars,
    "wiersz z UTF-8 dopelniony do " .. availChars .. " znakow, jest: "
      .. sum)
  -- U2: meta (TTL) zaglebiona w rzad pomocniczy na tle bg — bez
  -- dopelniania; tylko rzad wiadomosci jest pelnoszerokosciowy.
  local echoes = stub.echoesOf(CONS)
  local metaLn = nil
  for i, e in ipairs(echoes) do
    if string.find(e, "zniknie za", 1, true) then metaLn = i break end
  end
  assert(metaLn, "meta TTL w konsoli")
  assert(string.match(echoes[metaLn], "^<[%d,]+:(20,22,26)>"),
    "rzad pomocniczy meta na tle bg 20,22,26: " .. echoes[metaLn])
  local metaVisible = charsOf(string.gsub(echoes[metaLn],
    "^<[%d,:]+>", ""))
  assert(metaVisible < availChars,
    "meta bez paddingu (" .. metaVisible .. " < " .. availChars .. ")")
end

-- --- T3c: pusty wpis — zero-iteracyjna petla licznika znakow ---
local function t_row_empty_text()
  openWithContact()
  logic.appendHistory(ui.activeContact, { ts = 1, dir = "in", kind = "msg",
    text = "" })
  host.repaint()
  local availChars = math.floor(consoleWidth() / HIST_CHAR_W)
  local echoes = stub.echoesOf(CONS)
  -- U2: glowica rzedu = znacznik kierunku, nie etykieta kanalu.
  local headLen = charsOf("  ◂ ")
  local found = false
  for _, e in ipairs(echoes) do
    if string.gsub(e, "^<[%d,:]+>", "") == string.rep(" ", availChars - headLen)
        then found = true break end
  end
  assert(found, "pusty wpis ma pelnoszerokosciowy padding "
    .. tostring(availChars - headLen) .. " spacji")
end

-- --- T4: wpis dluzszy niz szerokosc nie generuje ujemnego paddingu ---
local function t_row_long_no_wrap_break()
  openWithContact()
  local long = string.rep("x", 400)
  logic.appendHistory(ui.activeContact, { ts = 1, dir = "in", kind = "msg",
    text = long })
  host.repaint()
  local echoes = stub.echoesOf(CONS)
  local found = false
  for _, e in ipairs(echoes) do
    if string.find(e, long, 1, true) then found = true break end
  end
  assert(found, "dlugi wpis nadal malowany w calosci")
  -- klamp: bez paddingu dla przepelnionego wiersza (brak wpisu
  -- samych spacji po tresci)
  for _, e in ipairs(echoes) do
    if string.match(e, "^ +$") then
      assert(string.len(e) <= math.floor(consoleWidth() / HIST_CHAR_W),
        "padding nie dluzszy niz szerokosc konsoli")
    end
  end
end

-- --- T5: decyzja UI-D8 zapisana w specyfikacji ---
local function t_doc_u1d8()
  local f = assert(io.open("docs/UI-MUDLET.md", "rb"))
  local body = f:read("*a")
  f:close()
  assert(string.find(body, "UI%-D13", 1) ~= nil,
    "sekcja UI-D13 w docs/UI-MUDLET.md")
  assert(string.find(body, "flat%-row", 1) ~= nil,
    "nazwa standardu flat-row w docs/UI-MUDLET.md")
end

local tests = {
  { name = "tlo konsoli historii z tokena bg", fn = t_console_bg },
  { name = "stala czcionka historii", fn = t_console_font },
  { name = "wiersz pelnoszerokosciowy", fn = t_row_full_width },
  { name = "padding w znakach UTF-8", fn = t_row_multibyte_chars },
  { name = "pusty wpis bez wyjatku", fn = t_row_empty_text },
  { name = "wpis dlugi bez zawijania paddingu", fn = t_row_long_no_wrap_break },
  { name = "decyzja UI-D13 udokumentowana", fn = t_doc_u1d8 },
}

local failed = 0
for _, tc in ipairs(tests) do
  local ok, err = pcall(tc.fn)
  if ok then
    print("PASS ui-flat-row/" .. tc.name)
  else
    failed = failed + 1
    print("FAIL ui-flat-row/" .. tc.name .. ": " .. tostring(err))
  end
end
if failed > 0 then
  print("ui-flat-row: " .. failed .. " niezdane")
  os.exit(1)
end
print("ui-flat-row: " .. #tests .. " passed")
