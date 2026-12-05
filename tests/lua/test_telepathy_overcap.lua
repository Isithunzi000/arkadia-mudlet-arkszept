-- MP-04/2: natywny licznik telepatii, blokada ponad dwiema liniami
-- i brak wyslania niezgodnego tekstu; identyczna regula w modelu
-- i hoscie (jedno miejsce blokady w logice, wiec model ui.lua i natywny
-- kompozer hosta przechodza te same bramki). Norma: MP-PARITY-054
-- (maxLines = 2), MP-PARITY-055 (sendDisabled), MP-PARITY-056
-- (counterState = error), MP-PARITY-057/139 (kanoniczny tooltip),
-- MP-PARITY-058 (protocolValidationRetained — walidacja zostaje w
-- sciezce protokolu, nie tylko w UI), MP-HOST-002 (natywny licznik
-- i blokada dzialaja przed wysylka, nie tylko w modelu ui.lua),
-- docs/PLAN-FALE.md MP-04 pkt 2, ustalenie audytowe nr 10.
-- Runner: tests/lua/run.lua.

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
local host = loaded.host

-- Granice estymaty wire.estimateMsgLines (CHUNK_SIZE = 3736):
-- bez TTL 4644 bajty = 2 linie, 4645 = 3 linie; z TTL (+4 bajty
-- ramki) 4640 = 2 linie, 4641/4642 = 3 linie.
local CANON = "Za długie na telepatię — skróć albo przełącz nośnik na szept"
local L2_PLAIN = string.rep("a", 4644)  -- dokladnie 2 linie bez TTL
local L3_PLAIN = string.rep("a", 4645)  -- 3 linie bez TTL
local L2_TTL = string.rep("a", 4640)    -- 2 linie z TTL
local L3_TTL = string.rep("a", 4642)    -- 2 linie bez TTL, 3 z TTL

-- --- czesc A: blokada w logice (mock transportu jak w testach granic) ---
local function logicFixture(configure)
  local f = { calls = {} }
  f.transport = {}
  function f.transport.sendFrameLines(...)
    f.calls[#f.calls + 1] = { kind = "frame", args = { ... } }
    return f.sendResult or
      { ok = true, status = "wyslano", sentLines = 1, totalLines = 1 }
  end
  function f.transport.sendConscious(...)
    f.calls[#f.calls + 1] = { kind = "conscious", args = { ... } }
    if f.consciousResult ~= nil then return f.consciousResult end
    return true
  end
  function f.transport.send(...)
    f.calls[#f.calls + 1] = { kind = "send", args = { ... } }
    return true
  end
  package.loaded["arkszept.transport"] = f.transport
  package.loaded["arkszept.logic"] = nil
  local logic = require("arkszept.logic")
  assert(type(logic.sendText) == "function", "fixture: pelny modul logiki")
  f.logic = logic
  logic.contacts = {}
  logic.setStatus = function() end
  logic.onContactsPersist = function() end
  logic.printGame = function() end
  if configure then configure(f) end
  return f
end

local function logicContact(overrides)
  local c = {
    name = "Alfa", genitive = "alfa", dative = "alfie",
    history = {}, unseenCount = 0, encryptOut = true, bearer = "telepatia",
    machine = {
      state = "sparowany", peerCaps = 31, fp8 = { 0, 15, 255 },
      session = {
        active = function() return true end,
        seal = function() return { ok = true, frame = { 0x05 } } end,
      },
    },
  }
  if overrides then
    for k, v in pairs(overrides) do c[k] = v end
  end
  return c
end

local function countCalls(f, kind)
  local n = 0
  for _, call in ipairs(f.calls) do
    if call.kind == kind then n = n + 1 end
  end
  return n
end

local function t_block_plain_overcap()
  local f = logicFixture()
  local res = f.logic.sendText(logicContact({ encryptOut = false }), L3_PLAIN)
  assert(res and res.ok == false, "jawna telepatia 3-linowa: odmowa")
  assert(res.reason == CANON, "jawna: kanoniczny powod, jest: "
    .. tostring(res.reason))
  assert(countCalls(f, "conscious") == 0,
    "jawna: nic nie wychodzi do transportu przy odmowie")
end

local function t_block_encrypted_overcap()
  local f = logicFixture()
  local res = f.logic.sendText(logicContact(), L3_PLAIN)
  assert(res and res.ok == false, "szyfrowana telepatia 3-linowa: odmowa")
  assert(res.reason == CANON, "szyfrowana: kanoniczny powod, jest: "
    .. tostring(res.reason))
  assert(countCalls(f, "frame") == 0 and countCalls(f, "send") == 0,
    "szyfrowana: zadna ramka nie jest wysylana przy odmowie")
end

local function t_boundary_plain_two_lines_accepted()
  local f = logicFixture()
  local res = f.logic.sendText(logicContact({ encryptOut = false }), L2_PLAIN)
  assert(res and res.ok == true, "jawna dokladnie 2-linowa: wysylka OK")
  assert(countCalls(f, "conscious") == 1, "jawna: jedna komenda do gry")
end

local function t_boundary_encrypted_two_lines_accepted()
  local f = logicFixture()
  local res = f.logic.sendText(logicContact(), L2_PLAIN)
  assert(res and res.ok == true, "szyfrowana dokladnie 2-linowa: wysylka OK")
  assert(countCalls(f, "frame") == 1, "szyfrowana: jedna ramka")
end

local function t_ttl_tips_encrypted_boundary()
  local f = logicFixture(function(fx)
    fx.logic.loadTtlSec = function() return 60 end
  end)
  local res = f.logic.sendText(logicContact(), L3_TTL)
  assert(res and res.ok == false, "TTL: 2 linie bezramkowo / 3 z ramka: odmowa")
  assert(res.reason == CANON, "TTL: kanoniczny powod, jest: "
    .. tostring(res.reason))
  assert(countCalls(f, "frame") == 0, "TTL: ramka nie wychodzi")
  local res2 = f.logic.sendText(logicContact(), L2_TTL)
  assert(res2 and res2.ok == true, "TTL: dokladnie 2 linie z ramka: wysylka OK")
end

local function t_plain_path_ignores_ttl()
  -- Jawna sciezka idzie surowa komenda do gry (bez ramki TTL), wiec
  -- estymata liczy bezramkowo — 1:1 z licznikiem modelu.
  local f = logicFixture(function(fx)
    fx.logic.loadTtlSec = function() return 60 end
  end)
  local res = f.logic.sendText(logicContact({ encryptOut = false }), L2_PLAIN)
  assert(res and res.ok == true,
    "jawna: preset TTL nie przechyla granicy (brak ramki w transporcie)")
end

local function t_long_whisper_unaffected()
  local f = logicFixture()
  local res = f.logic.sendText(
    logicContact({ bearer = "szept", encryptOut = false }),
    string.rep("a", 9000))
  assert(res and res.ok == true, "szept: limit telepatii nie dotyczy")
end

local function t_short_telepathy_accepted()
  local f = logicFixture()
  local res = f.logic.sendText(logicContact({ encryptOut = false }), "krótka")
  assert(res and res.ok == true, "krotka telepatia: wysylka OK")
end

local function t_telepathy_no_encrypt_flag()
  local f = logicFixture()
  -- kontakt bez zapisanej flagi szyfrowania (encryptOut = nil): estymata
  -- liczy bezramkowo (jak jawna) i krotka wiadomosc przechodzi — pokrywa
  -- tez skrot lewej strony warunku timed0 w blokadzie dlugosci.
  -- Uwaga: w konstruktorze tabeli wpis encryptOut = nil zniknalby
  -- (brak klucza), wiec zerujemy pole jawnie po zbudowaniu kontaktu.
  local c = logicContact()
  c.encryptOut = nil
  local res = f.logic.sendText(c, "krótka")
  assert(res and res.ok == true,
    "telepatia bez flagi szyfrowania: krotka wysylka OK")
  assert(countCalls(f, "conscious") == 1,
    "telepatia bez flagi szyfrowania: idzie sciezka jawna do transportu")
end

local function t_invalid_utf8_telepathy()
  local f = logicFixture()
  -- uwaga: Lua 5.1 nie zna escape \x — bajty osadzamy dziesietnie
  local res = f.logic.sendText(logicContact({ encryptOut = false }),
    "złe bajty \255\254")
  assert(res and res.ok == false, "niepoprawny UTF-8: odmowa")
  assert(res.reason == "Błąd kodowania UTF-8",
    "niepoprawny UTF-8: powod kodowania, jest: " .. tostring(res.reason))
end

local function t_gate_forms_before_overcap()
  local f = logicFixture()
  local res = f.logic.sendText(
    logicContact({ genitive = "", encryptOut = false }), L3_PLAIN)
  assert(res and res.ok == false, "brak formy + overcap: odmowa")
  assert(string.find(res.reason, "Brakuje form", 1, true),
    "brak formy ma pierwszenstwo przed blokada dlugosci, jest: "
    .. tostring(res.reason))
  assert(countCalls(f, "conscious") == 0, "brak formy: nic nie wychodzi")
end


-- --- czesc B: natywny licznik w pasku stanu (MP-HOST-002) ---
-- Licznik jako chip paska górnego obok nośnika/TTL: model trzyma go
-- w wierszu meta kompozera (ui.renderComposerMeta zawsze zawiera licznik)
-- i w porcie meta jest inline, wiec wiersz kompozera nie pomiescilby
-- licznika przy waskich panelach — natywne E2E wymaga klikalnego
-- kompozera na calej szerokosci. Estymata bezramkowa z bajtow szkicu,
-- stan bledu i tooltip dopiero powyzej dwoch linii. Blokada przed
-- wysylka wynika z logiki (czesc A) — host przez nia przechodzi jak
-- model, wiec regula jest identyczna w obu powierzchniach z konstrukcji.
local CMD_COMPOSER = "arkszeptPanel/composer/input"
local LINES_LABEL = "arkszeptPanel/top/lines"
local TOKENS = ui.ARKSZEPT_TOKENS

local function openPanel(bearer)
  if not host.isOpen() then host.open() end
  local c = { name = "Licznik", genitive = "licznika", dative = "licznikowi",
    bearer = bearer, history = {}, encryptOut = false }
  ui.activeContact = c
  ui.contacts = { c }
  host.repaint()
  return c
end

local function setDraft(text)
  stub.state().widgets.cmdtext[CMD_COMPOSER] = text
end

local function labelEcho(name)
  local list = stub.state().widgets.echoes[name]
  if not list then return nil end
  return list[#list]
end

local function lastStyle(name)
  return stub.state().widgets.styles[name]
end

local function tooltip(name)
  return stub.state().widgets.tooltips[name]
end

local function t_host_counter_telepathy_within_limit()
  openPanel("telepatia")
  setDraft("abc")
  host.repaint()
  local st = stub.state().widgets
  assert(st.byName[LINES_LABEL] ~= nil,
    "licznik malowany przy nośniku telepatia")
  local echo = labelEcho(LINES_LABEL)
  assert(echo and string.find(echo, "linie: 1/2", 1, true),
    "licznik pokazuje estymate 1/2, jest: " .. tostring(echo))
  local style = lastStyle(LINES_LABEL) or ""
  assert(string.find(style, TOKENS.accent, 1, true),
    "within-limit: styl accent")
  assert(not string.find(style, TOKENS.danger, 1, true),
    "within-limit: bez stanu bledu")
  assert(tooltip(LINES_LABEL) == "",
    "within-limit: tooltip pusty, jest: " .. tostring(tooltip(LINES_LABEL)))
end

local function t_host_counter_overcap_state()
  openPanel("telepatia")
  setDraft(L3_PLAIN)
  host.repaint()
  local echo = labelEcho(LINES_LABEL)
  assert(echo and string.find(echo, "linie: 3/2", 1, true),
    "overcap: licznik pokazuje 3/2, jest: " .. tostring(echo))
  local style = lastStyle(LINES_LABEL) or ""
  assert(string.find(style, TOKENS.danger, 1, true),
    "overcap: stan bledu (danger) 1:1 z counterState=error")
  assert(tooltip(LINES_LABEL) == CANON,
    "overcap: kanoniczny tooltip, jest: " .. tostring(tooltip(LINES_LABEL)))
end

local function t_host_counter_painted_for_whisper_too()
  -- 1:1 z modelem: meta-wiersz kompozera zawiera licznik niezaleznie
  -- od nosnika (ui.renderComposerMeta).
  openPanel("szept")
  setDraft("abc")
  host.repaint()
  local st = stub.state().widgets
  assert(st.byName[LINES_LABEL] ~= nil,
    "licznik malowany takze dla szeptu (1:1 z meta-wierszem modelu)")
  local echo = labelEcho(LINES_LABEL)
  assert(echo and string.find(echo, "linie: 1/2", 1, true),
    "szept: estymata 1/2, jest: " .. tostring(echo))
end

local function t_host_counter_hidden_without_contact()
  openPanel("telepatia")
  setDraft("abc")
  host.repaint()
  assert(stub.state().widgets.byName[LINES_LABEL] ~= nil,
    "licznik widoczny przy kontakcie")
  ui.activeContact = nil
  host.repaint()
  assert(stub.state().widgets.byName[LINES_LABEL].visible == false,
    "bez kontaktu: licznik ukryty razem ze strefa paska stanu")
end

local function t_native_overcap_blocked_end_to_end()
  -- Cala sciezka natywna: Enter w linii kompozera z tekstem 3-linowym
  -- przy nośniku telepatia. Blokada (logika) + szkic zostaje (MP-04/1)
  -- + licznik w stanie bledu po przemalowaniu + nic nie odchodzi do gry.
  openPanel("telepatia")
  local sendsBefore = #stub.state().sends
  assert(stub.pressCmdLine(CMD_COMPOSER, L3_PLAIN),
    "akcja cmdline zarejestrowana")
  assert(stub.cmdText(CMD_COMPOSER) == L3_PLAIN,
    "blokada: natywna linia komend zachowuje szkic")
  assert(#stub.state().sends == sendsBefore,
    "blokada: zadna komenda nie odchodzi do gry")
  local echo = labelEcho(LINES_LABEL)
  assert(echo and string.find(echo, "linie: 3/2", 1, true),
    "blokada: licznik w stanie bledu po przemalowaniu, jest: "
    .. tostring(echo))
  assert(tooltip(LINES_LABEL) == CANON,
    "blokada: kanoniczny tooltip po przemalowaniu")
end

return function()
  local logicTests = {
    t_block_plain_overcap,
    t_block_encrypted_overcap,
    t_boundary_plain_two_lines_accepted,
    t_boundary_encrypted_two_lines_accepted,
    t_ttl_tips_encrypted_boundary,
    t_plain_path_ignores_ttl,
    t_long_whisper_unaffected,
    t_short_telepathy_accepted,
    t_telepathy_no_encrypt_flag,
    t_invalid_utf8_telepathy,
    t_gate_forms_before_overcap,
  }
  local origLogicLoaded = package.loaded["arkszept.logic"]
  local origLogicPreload = package.preload["arkszept.logic"]
  local origTransportLoaded = package.loaded["arkszept.transport"]
  local origTransportPreload = package.preload["arkszept.transport"]
  local okA, errA = pcall(function()
    for _, t in ipairs(logicTests) do t() end
  end)
  package.loaded["arkszept.logic"] = origLogicLoaded
  package.preload["arkszept.logic"] = origLogicPreload
  package.loaded["arkszept.transport"] = origTransportLoaded
  package.preload["arkszept.transport"] = origTransportPreload
  assert(okA, errA)
  t_host_counter_telepathy_within_limit()
  t_host_counter_overcap_state()
  t_host_counter_painted_for_whisper_too()
  t_host_counter_hidden_without_contact()
  t_native_overcap_blocked_end_to_end()
end
