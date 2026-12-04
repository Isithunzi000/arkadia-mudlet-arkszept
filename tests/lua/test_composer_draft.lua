-- MP-04/1: kompozytor zachowuje szkic, dopoki wysylka nie zostanie
-- zaakceptowana. Norma: docs/UI-MUDLET.md#native-composer (MP-HOST-001)
-- oraz docs/ZASADY-TRANSPORTU.md §7 (tekst szkicu zostaje dostepny do
-- recznego ponowienia; starsza operacja nie wyczysci nowszego szkicu).
-- odmowa (ok=false), wyjatek, wynik czesciowy i pozna odpowiedz
-- zachowuja wlasny tekst i kontakt; czyszczenie nastepuje dopiero po
-- ok=true. Model (ui.sendText) i natywny host (submitComposer) maja
-- identyczna regule. Runner: tests/lua/run.lua.

local stub = assert(loadfile("tests/lua/mudlet_stub.lua"))()
stub.install()
_G.arkszept = { crypto = {} }
os.execute('rm -rf "' .. stub.state().config.home .. '"')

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
  "ui", "host", "updater", "wiring" }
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
local wire = loaded.wire
local wiring = loaded.wiring
local logic = loaded.logic

local CMD_COMPOSER = "arkszeptPanel/composer/input"

local function textarea()
  for index = 1, 100 do
    local name, v = debug.getupvalue(ui.onComposerInput, index)
    if not name then break end
    if name == "textarea" then return v end
  end
  error("brak upvalue textarea")
end

local function setComposer(text)
  _G.composerText = text
  ui.onComposerInput()
end

local function withSendText(replacement, action)
  local original = logic.sendText
  logic.sendText = replacement
  local ok, err = pcall(action)
  logic.sendText = original
  assert(ok, err)
end

local function openPanelWithContact()
  local host = loaded.host
  if not host.isOpen() then host.open() end
  local c = { name = "Draft", genitive = "draft", dative = "draft",
    bearer = "szept", history = {}, encryptOut = false }
  ui.activeContact = c
  ui.contacts = { c }
  host.repaint()
  return c
end

-- --- Model: odmowa wysylki zachowuje szkic i zglasza brak akceptacji ---
local function t_model_refusal_keeps_draft()
  openPanelWithContact()
  setComposer("szkic odmowy")
  local accepted
  withSendText(function() return { ok = false, reason = "synthetic" } end,
    function() accepted = select(2, ui.sendText()) end)
  assert(textarea().text == "szkic odmowy",
    "ok=false: pole kompozera zachowuje szkic")
  assert(accepted == false, "ok=false: drugi zwrot to accepted=false")
end

-- --- Model: zaakceptowana wysylka czysci szkic ---
local function t_model_success_clears_draft()
  openPanelWithContact()
  setComposer("szkic sukcesu")
  local accepted
  withSendText(function() return { ok = true } end,
    function() accepted = select(2, ui.sendText()) end)
  assert(textarea().text == "", "ok=true: pole kompozera wyczyszczone")
  assert(accepted == true, "ok=true: drugi zwrot to accepted=true")
end

-- --- Model: wyjatek logiki zachowuje szkic ---
local function t_model_exception_keeps_draft()
  openPanelWithContact()
  setComposer("szkic wyjatku")
  withSendText(function() error("synthetic-boom") end, function()
    local ok, err = pcall(ui.sendText)
    assert(not ok and string.find(tostring(err), "synthetic-boom", 1, true),
      "wyjatek logiki propaguje do wywolujacego")
  end)
  assert(textarea().text == "szkic wyjatku",
    "wyjatek: pole kompozera zachowuje szkic")
end

-- --- Model: brak werdyktu (nil) zachowuje szkic ---
local function t_model_nil_verdict_keeps_draft()
  openPanelWithContact()
  setComposer("szkic bez werdyktu")
  local accepted
  withSendText(function() end,
    function() accepted = select(2, ui.sendText()) end)
  assert(textarea().text == "szkic bez werdyktu",
    "nil: pole kompozera zachowuje szkic")
  assert(accepted == false, "nil: drugi zwrot to accepted=false")
end

-- --- Model: wynik czesciowy zachowuje szkic ---
local function t_model_partial_keeps_draft()
  openPanelWithContact()
  setComposer("szkic czesciowy")
  withSendText(function()
    return { ok = false, entry = { status = "wyslano-czesciowo" },
      reason = "synthetic-partial" }
  end, function() ui.sendText() end)
  assert(textarea().text == "szkic czesciowy",
    "wyslano-czesciowo: pole kompozera zachowuje szkic")
end

-- --- Model: starsza odmowa nie zastepuje nowszego szkicu ---
local function t_model_older_failure_keeps_newer_draft()
  openPanelWithContact()
  setComposer("szkic pierwszy")
  withSendText(function() return { ok = false, reason = "synthetic" } end,
    function() ui.sendText() end)
  assert(textarea().text == "szkic pierwszy", "pierwsza odmowa zachowuje")
  setComposer("szkic poprawiony")
  withSendText(function() return { ok = false, reason = "synthetic" } end,
    function() ui.sendText() end)
  assert(textarea().text == "szkic poprawiony",
    "starsza operacja nie zastepuje nowszego szkicu (ZASADY §7 pkt 4)")
end

-- --- Host: odmowa wysylki zachowuje tekst linii komend ---
local function t_host_refusal_keeps_cmdline()
  openPanelWithContact()
  withSendText(function() return { ok = false, reason = "synthetic" } end,
    function()
      assert(stub.pressCmdLine(CMD_COMPOSER, "natywny szkic"),
        "akcja cmdline zarejestrowana")
    end)
  assert(stub.cmdText(CMD_COMPOSER) == "natywny szkic",
    "ok=false: natywna linia komend zachowuje szkic")
end

-- --- Host: zaakceptowana wysylka czysci linie komend ---
local function t_host_success_clears_cmdline()
  openPanelWithContact()
  withSendText(function() return { ok = true } end, function()
    assert(stub.pressCmdLine(CMD_COMPOSER, "natywny sukces"),
      "akcja cmdline zarejestrowana")
  end)
  assert(stub.cmdText(CMD_COMPOSER) == "",
    "ok=true: natywna linia komend wyczyszczona")
end

-- --- Host: pusta linia po Enterze (Mirror zjada tekst) dostaje szkic ---
local function t_host_empty_line_restores_draft()
  openPanelWithContact()
  withSendText(function() return { ok = false, reason = "synthetic" } end,
    function()
      _G.clearCmdLine(CMD_COMPOSER)
      local action = stub.state().widgets.cmdactions[CMD_COMPOSER]
      assert(type(action) == "function", "fixture: akcja kompozera istnieje")
      action("draft z palca")
    end)
  assert(stub.cmdText(CMD_COMPOSER) == "draft z palca",
    "pusta linia po Enterze: szkic wraca do pola przez appendCmdLine")
end

-- --- Host: pusty szkic nie jest doklejany z powrotem ---
local function t_host_empty_draft_no_restore()
  openPanelWithContact()
  withSendText(function() return { ok = false, reason = "pusta" } end,
    function()
      _G.clearCmdLine(CMD_COMPOSER)
      local action = stub.state().widgets.cmdactions[CMD_COMPOSER]
      action("")
    end)
  assert(stub.cmdText(CMD_COMPOSER) == "",
    "pusty szkic: brak bezsensownego doklejenia")
end

-- --- Host: wyjatek logiki zachowuje linie komend ---
local function t_host_exception_keeps_cmdline()
  openPanelWithContact()
  withSendText(function() error("synthetic-host-boom") end, function()
    assert(stub.pressCmdLine(CMD_COMPOSER, "szkic awarii"),
      "akcja cmdline zarejestrowana")
  end)
  assert(stub.cmdText(CMD_COMPOSER) == "szkic awarii",
    "wyjatek: natywna linia komend zachowuje szkic")
end

-- --- Pozna odpowiedz: blad gry po sukcesie nie rusza nowszego szkicu ---
local function t_late_game_error_preserves_newer_draft()
  local c = openPanelWithContact()
  -- jawna wysylka (bez szyfrowania): natychmiastowy sukces czysci szkic
  logic.sendErrors.clear()
  setComposer("pierwotna wiadomosc")
  ui.sendText()
  assert(textarea().text == "", "fixture: sukces czysci pole")
  -- gracz pisze nowy szkic; pozny blad gry z poprzedniej operacji
  -- nie wolno go zastapic ani wyczyscic (ZASADY §7 pkt 3-4)
  setComposer("nowszy szkic")
  logic.handleSendError("offline", "szept")
  assert(textarea().text == "nowszy szkic",
    "pozny blad gry nie zastepuje nowszego szkicu")
  assert(ui.activeContact == c, "kontakt pozostaje wlasciwy")
end

return function()
  t_model_refusal_keeps_draft()
  t_model_success_clears_draft()
  t_model_exception_keeps_draft()
  t_model_nil_verdict_keeps_draft()
  t_model_partial_keeps_draft()
  t_model_older_failure_keeps_newer_draft()
  t_host_refusal_keeps_cmdline()
  t_host_success_clears_cmdline()
  t_host_empty_line_restores_draft()
  t_host_empty_draft_no_restore()
  t_host_exception_keeps_cmdline()
  t_late_game_error_preserves_newer_draft()
end
