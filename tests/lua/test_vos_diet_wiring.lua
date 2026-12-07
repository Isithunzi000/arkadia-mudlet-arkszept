-- FALA 2 (F2.2 RED): okablowanie diety VoS — plan diety z ui.lua przez
-- kontroler do io: twardy cap nagrywania (maxMs), cęgi preview do capMs,
-- enkod kandyta Opus niezależnie od długości, z bitrateBps tieru.
-- Semantyka 1:1 z index.ts: vosDietPlan (6366), startVosRecording
-- (stop-timer na capMs), finishVosRecording (cap preview do capMs),
-- vosProcessAudioFile (enkod ZAWSZE gdy jest plan, bitrate z tieru).
package.path = "./src/?.lua;./src/?/init.lua;" .. package.path
local okModule, controllerModule = pcall(require, "arkszept.vos_controller")
assert(okModule, "brak produkcyjnego kontrolera src/arkszept/vos_controller.lua")
local okIo, vosIo = pcall(require, "arkszept.vos_io")
assert(okIo, "brak produkcyjnego adaptera src/arkszept/vos_io.lua")
local okWav, wav = pcall(require, "arkszept.wav")
assert(okWav, "brak modulu src/arkszept/wav.lua")

local tests = {}
local function test(name, fn) tests[#tests + 1] = { name = name, fn = fn } end
local function eq(a, b, msg)
  assert(a == b, (msg or "rownosc") .. ": " .. tostring(a) .. " ~= " .. tostring(b))
end
local function joined(a) return table.concat(a, "|") end
local function speech(ms, silence)
  local p = {}
  for i = 1, (silence or 200) * 8 do p[#p + 1] = 0 end
  for i = 1, ms * 8 do p[#p + 1] = i % 2 == 0 and 6000 or -6000 end
  for i = 1, (silence or 200) * 8 do p[#p + 1] = 0 end
  return p
end

local function fixture()
  local f = { files = {}, calls = {} }
  f.io = { state = "idle" }
  function f.io:startRecording(options, callback)
    self.state = "recording"; self.recordingOptions = options
    -- MP-05/1: adapter zawsze potwierdza start callbackiem (1:1 runtime)
    if callback then callback({ data = { session = "rec-1" } }, nil) end
    return "rec-1"
  end
  function f.io:stopRecording(reason, callback)
    self.state = "idle"
    callback({ output = "/profil/vos/record.wav", sampleRate = 8000 }, nil)
    return true
  end
  function f.io:decodeFile(path, callback)
    callback({ output = "/profil/vos/decoded.wav", sampleRate = 8000 }, nil)
    return true
  end
  function f.io:encode(options, callback)
    f.calls[#f.calls + 1] = options
    callback({ output = options.codecId == 6 and "/profil/vos/candidate.diet"
      or "/profil/vos/codec.bit" }, nil)
    return true
  end
  local n = 0
  f.controller = controllerModule.new({
    io = f.io, directory = "/profil/vos",
    nextPath = function() n = n + 1; return "/profil/vos/processed-" .. n .. ".wav" end,
    wavOptions = {
      readFile = function(path) return f.files[path] end,
      writeFile = function(path, data) f.files[path] = data end,
    },
  })
  return f
end

local SOLO_DIET = { bitrateBps = 12000, capMs = 8720 }

test("startRecording z dietPlan przekazuje maxMs do io", function()
  local f = fixture()
  eq(f.controller:startRecording({ mode = "solo", dietPlan = SOLO_DIET }), "rec-1")
  eq(f.io.recordingOptions.maxMs, 8720)
end)

test("finishRecording z dietPlan ciega preview do capMs", function()
  local f = fixture(); f.files["/profil/vos/record.wav"] = wav.encode(speech(12000), 8000)
  f.controller:startRecording({ mode = "solo", dietPlan = SOLO_DIET })
  local got = {}
  eq(f.controller:finishRecording("stop", function(preview, err) got.preview, got.err = preview, err end), true)
  eq(got.err, nil); assert(got.preview)
  eq(got.preview.cut, true)
  eq(got.preview.cutToMs, 8720)
  eq(got.preview.durationMs, 8720)
  eq(#got.preview.pcm, 8720 * 8)
end)

test("dieta enkoduje Opus niezaleznie od dlugosci z bitrateBps", function()
  local f = fixture(); f.files["/profil/vos/record.wav"] = wav.encode(speech(3000), 8000)
  f.controller:startRecording({ mode = "solo", dietPlan = SOLO_DIET })
  local got = {}
  f.controller:finishRecording("stop", function(preview, err) got.preview, got.err = preview, err end)
  eq(got.err, nil)
  eq(#f.calls, 1)
  eq(f.calls[1].codecId, 6)
  eq(f.calls[1].bitrateBps, 12000)
  eq(got.preview.dietPath, "/profil/vos/candidate.diet")
end)

test("bez dietPlan zachowanie spoza diety nietknięte", function()
  local f = fixture(); f.files["/profil/vos/record.wav"] = wav.encode(speech(3000), 8000)
  f.controller:startRecording({ mode = "solo" })
  eq(f.io.recordingOptions.maxMs, nil)
  local got = {}
  f.controller:finishRecording("stop", function(preview, err) got.preview, got.err = preview, err end)
  eq(#f.calls, 0, "ponad 2600 ms bez planu: brak enkodu")
  eq(got.preview.cut, false)
  local g = fixture(); g.files["/profil/vos/record.wav"] = wav.encode(speech(12000), 8000)
  g.controller:startRecording({ mode = "solo" })
  local got2 = {}
  g.controller:finishRecording("stop", function(preview, err) got2.preview, got2.err = preview, err end)
  eq(got2.preview.cut, false)
  eq(got2.preview.durationMs <= 30000, true)
end)

test("vos_io: maxMs z optionow jedzie do runnera", function()
  local function ioWith(captured)
    local runtime = {}
    function runtime:supports(name) return name == "captureApi" end
    function runtime:run(args, options, callback)
      captured[#captured + 1] = args
      if args[2] == "start" then callback({ ok = true, data = { session = args[4] } }, nil) end
      return { resultPath = "/tmp/x.json" }
    end
    return vosIo.new({
      runtime = runtime, directory = "/profil/arkszept/vos",
      nextSession = (function() local n = 0; return function() n = n + 1; return "vos-" .. n end end)(),
    })
  end
  local cap1 = {}
  ioWith(cap1):startRecording({ mode = "solo", maxMs = 8720 })
  eq(joined(cap1[1]), "record|start|--session|vos-1|--dir|/profil/arkszept/vos|--max-ms|8720|--bind|F5")
  local cap2 = {}
  ioWith(cap2):startRecording({ mode = "multi" })
  eq(joined(cap2[1]), "record|start|--session|vos-1|--dir|/profil/arkszept/vos|--max-ms|10000|--bind|F5")
end)

return function()
  for _, t in ipairs(tests) do t.fn(); print("PASS vos-diet-wiring/" .. t.name) end
  print("VOS DIET WIRING OK: " .. #tests .. " grup")
end
