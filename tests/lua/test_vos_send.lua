-- FALA 5: wysylka zaakceptowanego podgladu VoS przez wspolne nogi multicastu.
package.path = "./src/?.lua;./src/?/init.lua;" .. package.path
local logic = require("arkszept.logic")
local wire = require("arkszept.wire")
local vos = require("arkszept.vos")

local tests = {}
local function test(name, fn) tests[#tests + 1] = { name = name, fn = fn } end
local function eq(a, b, msg)
  assert(a == b, (msg or "rownosc") .. ": " .. tostring(a) .. " ~= " .. tostring(b))
end

local nextCounter = 10000

local function contact(name, counter)
  return {
    name = name, dative = name:lower(), genitive = name:lower(), bearer = "szept",
    encryptOut = true, history = {}, unseenCount = 0,
    machine = {
      state = "sparowany", peerCaps = 0x01, fp8 = { 1, 2 },
      session = {
        active = true,
        seal = function(inner) return { ok = true, frame = wire.buildMsgFrame(counter, { 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1 }) } end,
      },
    },
  }
end

local function fixture(names)
  nextCounter = nextCounter + 1
  local f = { frames = {}, prefs = {}, timers = {}, statuses = {}, paths = {} }
  local contacts = {}
  for _, name in ipairs(names or { "A", "B" }) do contacts[#contacts + 1] = contact(name, nextCounter) end
  f.contacts = contacts; f.host = contacts[1]
  logic.contacts = contacts
  -- Wspoldzielony runner Lua utrzymuje pendingSends miedzy plikami.
  -- Czyscimy wylacznie stan RAM fixture, bez testowego API w produkcji.
  for i = 1, 255 do
    local name, value = debug.getupvalue(logic.handleEcho, i)
    if not name then break end
    if name == "pendingSends" then
      for key in pairs(value) do value[key] = nil end
      break
    end
  end
  logic.nowMs = function() return 1000000 end
  logic.setStatus = function(text, kind) f.statuses[#f.statuses + 1] = { text = text, kind = kind } end
  logic.onContactsPersist = function() f.persisted = (f.persisted or 0) + 1 end
  logic.onPendingTimeout = function() end
  logic.readFileBytes = function(path) return f.paths[path] end
  _G.loadPrefs = function(key) return f.prefs[key] end
  _G.savePrefs = function(key, value) f.prefs[key] = value; return true end
  _G.tempTimer = function(_, fn) f.timers[#f.timers + 1] = fn; return #f.timers end
  _G.killTimer = function() end
  local transport = require("arkszept.transport")
  transport.sendFrameLines = function(rc, frame, msgId, forceBearer)
    f.frames[#f.frames + 1] = { rc = rc, frame = frame, msgId = msgId, forceBearer = forceBearer }
    if f.failFirst and #f.frames == 1 then
      return { ok = false, status = "nie-wyslano", sentLines = 0, totalLines = 1, reason = "offline" }
    end
    return { ok = true, status = "wyslano", sentLines = 1, totalLines = 1 }
  end
  f.controller = {
    preview = { durationMs = 2000, caption = "test", sourceName = nil },
    encodeCalls = 0,
  }
  function f.controller:plan(recipients, bearer, skipped)
    local lines = #recipients == 0 and 1 or vos.voiceTierLines(#recipients)
    if #recipients == 1 and bearer == "telepatia" then lines = math.min(lines, 2) end
    local result = vos.planMulticastVariants({
      durationMs = self.preview.durationMs, captionLen = #self.preview.caption,
      recipients = recipients, budgetBytes = wire.voiceBudgetBytes(lines),
    })
    result.targets, result.lines = recipients, lines
    for _, item in ipairs(skipped or {}) do result.skipped[#result.skipped + 1] = item end
    return result
  end
  function f.controller:encodeVariants(variants, done)
    self.encodeCalls = self.encodeCalls + 1
    if self.encodeFails then done(nil, { code = "ENCODE", message = "blad" }); return true end
    local bits = {}
    for _, variant in ipairs(variants) do
      local path = "/vos/codec-" .. variant.codecId .. ".bit"
      f.paths[path] = { 1, 2, 3 }
      bits[variant.codecId] = { output = path }
    end
    done(bits, nil)
    return true
  end
  function f.controller:cancel() self.preview = nil; return true end
  function f:echo(index)
    local frame = self.frames[index]
    return logic.handleEcho(frame.rc.name, wire.MARKER2 .. frame.msgId .. "x", "szept")
  end
  return f
end

test("multicast domyka nogi po transporcie a echo pozostaje neutralne", function()
  local f = fixture(); local got = {}
  local result = logic.sendVosPreview(f.host, f.controller, { "A", "B" }, function(r) got = r end)
  eq(result.ok, true); eq(#f.frames, 2); eq(#f.host.history, 1)
  local entry = f.host.history[1]
  eq(entry.status, "wyslano"); eq(#entry.recipients, 2); eq(entry.voice.durationMs, 2000)
  eq(f.controller.preview, nil); eq(f.prefs[logic.VOS_COOLDOWN_LS_KEY], "1000000")
  eq(f.prefs[logic.VOS_COOLDOWN_SRC_LS_KEY], "mic")
  eq(got.ok, true); eq(got.entry, entry)
  f:echo(1); f:echo(2)
  eq(entry.status, "wyslano"); eq(#f.frames, 2)
end)

test("czesciowy multicast startuje cooldown po wyslanej nodze", function()
  local f = fixture(); f.failFirst = true; local got = {}
  local result = logic.sendVosPreview(f.host, f.controller, { "A", "B" }, function(r) got = r end)
  eq(result.ok, true); eq(#f.frames, 2)
  eq(f.host.history[1].recipients[1].status, "nie-wyslano")
  eq(f.host.history[1].recipients[2].status, "wyslano")
  eq(f.host.history[1].status, "wyslano-czesciowo")
  eq(f.prefs[logic.VOS_COOLDOWN_LS_KEY], "1000000")
  eq(got.ok, false)
  f:echo(2)
  eq(f.host.history[1].recipients[2].status, "wyslano")
end)

test("multi ponad 10 s odmawia przed kodowaniem historia i cooldownem", function()
  local f = fixture(); f.controller.preview.durationMs = 10001
  local result = logic.sendVosPreview(f.host, f.controller, { "A", "B" })
  eq(result.ok, false); eq(f.controller.encodeCalls, 0); eq(#f.frames, 0)
  eq(#f.host.history, 0); eq(f.prefs[logic.VOS_COOLDOWN_LS_KEY], nil)
  assert(result.reason:find("10 s", 1, true))
end)

test("encryptOut false pomija odbiorce a wszystkie pominięte blokuja wysylke", function()
  local f = fixture(); f.contacts[2].encryptOut = false
  local result = logic.sendVosPreview(f.host, f.controller, { "B" })
  eq(result.ok, false); eq(f.controller.encodeCalls, 0); eq(#f.frames, 0)
  eq(#f.host.history, 0); assert(result.reason:find("szyfrowanie", 1, true))
end)

test("blad kodowania nie tworzy historii nie kasuje preview i nie startuje cooldownu", function()
  local f = fixture(); f.controller.encodeFails = true
  local result = logic.sendVosPreview(f.host, f.controller, { "A" })
  eq(result.ok, false); eq(#f.host.history, 0); eq(#f.frames, 0)
  assert(f.controller.preview); eq(f.prefs[logic.VOS_COOLDOWN_LS_KEY], nil)
end)

test("aktywny cooldown blokuje mic i file przed kodowaniem", function()
  local f = fixture(); f.prefs[logic.VOS_COOLDOWN_LS_KEY] = "990000"
  local result = logic.sendVosPreview(f.host, f.controller, { "A" })
  eq(result.ok, false); eq(f.controller.encodeCalls, 0); eq(#f.frames, 0)
  assert(result.reason:find("120 s", 1, true) or result.reason:find("Cooldown", 1, true)
    or result.reason:find("odczekaj", 1, true))
end)

test("nieudany zapis cooldownu dolacza kanoniczny komunikat normy do statusu", function()
  local f = fixture({ "A" })
  _G.savePrefs = function(key, value)
    if key == logic.VOS_COOLDOWN_SRC_LS_KEY then return false end
    f.prefs[key] = value; return true
  end
  local result = logic.sendVosPreview(f.host, f.controller, { "A" })
  eq(result.ok, true)
  eq(f.statuses[#f.statuses].kind, "error")
  assert(f.statuses[#f.statuses].text:find(
    "Nie zapisano blokady czasowej wiadomości głosowej — przed kolejną wysyłką odczekaj 120 sekund",
    1, true), "brak kanonicznego komunikatu o niezapisanej blokadzie")
  eq(f.prefs[logic.VOS_COOLDOWN_LS_KEY], nil, "awaria SRC nie zapisuje TS")
end)

test("solo telepatia uzywa dwoch linii i zrodla file w cooldownie", function()
  local f = fixture({ "A" }); f.host.bearer = "telepatia"
  f.controller.preview.sourceName = "z pliku: a.wav"
  logic.sendVosPreview(f.host, f.controller, { "A" })
  eq(#f.frames, 1); eq(f.frames[1].forceBearer, nil)
  eq(f.host.history[1].bearer, "telepatia")
  f:echo(1)
  eq(f.prefs[logic.VOS_COOLDOWN_SRC_LS_KEY], "file")
end)

test("TTL nigdy nie usuwa wpisu glosowego ani bitstreamu", function()
  local f = fixture({ "A" })
  local voice = { codecId = 0, bitstream = { 1, 2, 3 } }
  f.host.history = {
    { dir = "in", expiresAt = 1, voice = voice },
    { dir = "in", expiresAt = 1, payload = "zwykly" },
  }
  eq(logic.sweepExpired(1000000), 1)
  eq(#f.host.history, 1); eq(f.host.history[1].voice, voice)
  eq(voice.bitstream[2], 2)
end)

-- drabinka 1.2.0: odmowa za krotkiego/niekompletnego nagrania przechodzi
-- z lancucha enkodera jednoznacznym komunikatem (nie ogolnym bledem).
test("odmowa SHORT_OR_INCOMPLETE przekazuje komunikat z lancucha", function()
  local f = fixture()
  function f.controller:encodeVariants(variants, done)
    done(nil, { code = "SHORT_OR_INCOMPLETE",
      message = "Nagranie jest za krotkie lub niekompletne — sprobuj ponownie" })
    return true
  end
  local got = {}
  local result = logic.sendVosPreview(f.host, f.controller, { "A" },
    function(r) got = r end)
  eq(result.ok, false)
  eq(result.reason, "Nagranie jest za krotkie lub niekompletne — sprobuj ponownie")
  eq(#f.frames, 0); eq(#f.host.history, 0)
  eq(got.ok, false)
end)

-- Kodek faktycznie zakodowany przez lancuch (variantCodecs) decyduje o
-- codecId w historii — grupa Opus mogla spasc na Codec2.
test("kodek faktycznie zakodowany z lancucha decyduje o codecId nog", function()
  local f = fixture()
  function f.controller:encodeVariants(variants, done)
    local bits = {}
    for _, variant in ipairs(variants) do
      local path = "/vos/actual-0.bit"
      f.paths[path] = { 9, 9 }
      bits[0] = { output = path }
    end
    done(bits, nil, { [1] = 0 })
    return true
  end
  local result = logic.sendVosPreview(f.host, f.controller, { "A" })
  eq(result.ok, true)
  eq(result.entry.voice.codecId, 0, "noga z faktycznego kodeku, nie z planu")
  eq(result.entry.voice.bitstream[1], 9)
end)

return function()
  for _, t in ipairs(tests) do t.fn(); print("PASS vos-send/" .. t.name) end
  print("VOS SEND OK: " .. #tests .. " grup")
end
