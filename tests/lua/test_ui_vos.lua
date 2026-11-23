-- FALA 5: produkcyjne akcje VoS w modelu UI (bez atrapy HTML).
package.path = "./src/?.lua;./src/?/init.lua;" .. package.path
arkszept = {}
local previousLogic = arkszept.logic
local ui = require("arkszept.ui")

local tests = {}
local function test(name, fn) tests[#tests + 1] = { name = name, fn = fn } end
local function eq(a, b, msg)
  assert(a == b, (msg or "rownosc") .. ": " .. tostring(a) .. " ~= " .. tostring(b))
end

local function fixture()
  local f = { starts = {}, finishes = {}, files = {}, plays = {}, sent = {} }
  local c = { name = "A", dative = "a", bearer = "szept", encryptOut = true,
    machine = { state = "sparowany", peerCaps = 1, session = { active = true } }, history = {} }
  ui.activeContact = c; ui.contacts = { c }
  f.controller = { recording = false, preparing = false, preview = nil }
  function f.controller:startRecording(options)
    self.recording = true; f.starts[#f.starts + 1] = options; return "rec-1"
  end
  function f.controller:finishRecording(reason, done)
    self.recording = false; f.finishes[#f.finishes + 1] = reason
    self.preview = { durationMs = 1000, caption = "", pcmPath = "/x.wav" }
    done(self.preview, nil); return true
  end
  function f.controller:processFile(path, mode, done, dietPlan)
    f.files[#f.files + 1] = { path = path, mode = mode, dietPlan = dietPlan }
    self.preview = { durationMs = 1000, caption = "", sourceName = "z pliku: a.wav" }
    done(self.preview, nil); return true
  end
  function f.controller:setCaption(value) self.preview.caption = value; return true end
  function f.controller:playVariant(codec, done) f.plays[#f.plays + 1] = codec; return true end
  function f.controller:cancel() self.preview = nil; return true end
  ui.setVosController(f.controller)
  arkszept = arkszept or {}
  arkszept.logic = {
    sessionActive = function(active) return type(active) == "function" and active() or active == true end,
    vosCooldownLeft = function() return f.cooldown or 0 end,
    sendVosPreview = function(host, controller, names)
      f.sent[#f.sent + 1] = { host = host, controller = controller, names = names }
      controller:cancel(); return { ok = true }
    end,
  }
  return f
end

test("mikrofon jest przelacznikiem i konczy sie podgladem bez wysylki", function()
  local f = fixture()
  eq(ui.vosToggleRecording(), true); eq(#f.starts, 1); eq(f.starts[1].mode, "solo")
  eq(ui.viewState().vosRecording, true); eq(#f.sent, 0)
  eq(ui.vosToggleRecording(), true); eq(f.finishes[1], "stop")
  eq(ui.viewState().vosPreview.durationMs, 1000); eq(#f.sent, 0)
end)

test("PTT ignoruje powtorki a blur zatrzymuje aktywna sesje", function()
  local f = fixture()
  eq(ui.vosPttDown("F5", false), true); eq(#f.starts, 1); eq(f.starts[1].ptt, true)
  eq(ui.vosPttDown("F5", true), false); eq(#f.starts, 1)
  ui.onWindowBlur(); eq(f.finishes[1], "blur"); eq(ui.viewState().vosRecording, false)
  eq(ui.vosPttUp("F5"), false, "blur jest idempotentny wobec keyup")
end)

test("blad startu mikrofonu zdejmuje PTT i wraca do UI", function()
  local f = fixture()
  local calls = {}
  local runtime = {}
  function runtime:supports(name) return name == "captureApi" end
  function runtime:run(args, options, callback)
    calls[#calls + 1] = { args = args, options = options, callback = callback }
    return { resultPath = "/tmp/record-start.json" }
  end
  local adapter = require("arkszept.vos_io").new({
    runtime = runtime, directory = "/profil/arkszept/vos",
  })
  local controller = require("arkszept.vos_controller").new({
    io = adapter, directory = "/profil/arkszept/vos",
  })
  ui.setVosController(controller)
  eq(ui.vosPttDown("F5", false), true)
  eq(ui.viewState().vosRecording, true)
  eq(ui.viewState().vosPttActive, true)
  eq(#calls, 1)

  calls[1].callback(nil, { code = "PERMISSION", message = "brak uprawnien do mikrofonu" })
  local state = ui.viewState()
  eq(adapter.state, "idle")
  eq(controller.recording, false)
  eq(state.vosRecording, false)
  eq(state.vosPreparing, false)
  eq(state.vosPreview, nil)
  eq(state.vosPttActive, false)
  assert(ui.status.text:find("brak uprawnien do mikrofonu", 1, true))
  eq(ui.vosPttUp("F5"), false)
  eq(#f.sent, 0)

  eq(ui.vosPttDown("F5", false), true, "po bledzie wolno rozpoczac ponownie")
  eq(#calls, 2)
  calls[2].callback({ data = { session = "vos-2" } }, nil)
  eq(adapter.state, "recording")
  eq(ui.viewState().vosRecording, true)
end)

test("plik uzywa wspolnego pipeline i cooldown blokuje wejscie", function()
  local f = fixture()
  eq(ui.vosProcessFile("/wejscie/a.mp3"), true)
  eq(f.files[1].path, "/wejscie/a.mp3"); eq(f.files[1].mode, "solo")
  ui.cancelVosPreview(); f.cooldown = 1000
  local result, err = ui.vosProcessFile("/wejscie/b.mp3")
  eq(result, nil); assert(err); eq(#f.files, 1)
end)

test("fala 2: plan diety liczony z celow i przekazywany do kontrolera", function()
  local f = fixture()
  eq(ui.vosToggleRecording(), true)
  eq(f.starts[1].dietPlan.bitrateBps, 12000)
  eq(f.starts[1].dietPlan.capMs, 8720)
  eq(ui.vosToggleRecording(), true)
  eq(ui.vosProcessFile("/wejscie/a.mp3"), true)
  eq(f.files[1].dietPlan.capMs, 8720)
end)

test("fala 2: telepatia solo ma budzet 2 linie — dieta fizycznie nie wchodzi", function()
  local f = fixture()
  ui.activeContact.bearer = "telepatia"
  eq(ui.vosToggleRecording(), true)
  eq(f.starts[1].dietPlan, nil)
  ui.activeContact.bearer = "szept"
end)

test("caption odsluch wysylka i anulowanie sa osobnymi swiadomymi akcjami", function()
  local f = fixture(); ui.vosToggleRecording(); ui.vosToggleRecording()
  assert(ui.vosSetCaption("podpis")); eq(f.controller.preview.caption, "podpis")
  assert(ui.vosPreviewPlay(0)); eq(f.plays[1], 0); eq(#f.sent, 0)
  assert(ui.sendVosPreview()); eq(#f.sent, 1); eq(f.sent[1].names[1], "A")
  ui.vosToggleRecording(); ui.vosToggleRecording(); ui.cancelVosPreview()
  eq(ui.viewState().vosPreview, nil); eq(#f.sent, 1)
end)

test("autoplay jest domyslnie ON, a replay uzywa odbiorcy niezaleznie od ustawien", function()
  local oldLoad, oldSave = _G.loadPrefs, _G.savePrefs
  _G.loadPrefs = function() return nil end
  _G.savePrefs = function() end
  eq(ui.loadVoiceAutoplay(), true, "brak prefs oznacza autoplay ON")
  _G.loadPrefs, _G.savePrefs = oldLoad, oldSave

  local f = fixture()
  local replayed = {}
  ui.setVosReceiver({ enqueue = function(_, c, e, manual)
    replayed[#replayed + 1] = { c = c, e = e, manual = manual }
    return "playing"
  end })
  local entry = { dir = "in", voice = { codecId = 0, bitstream = { 1 } } }
  eq(ui.vosReplay(ui.activeContact, entry), true)
  eq(#replayed, 1); eq(replayed[1].manual, true)
  eq(replayed[1].c, ui.activeContact); eq(replayed[1].e, entry)
end)

return function()
  local ok, err = xpcall(function()
    for _, t in ipairs(tests) do t.fn(); print("PASS ui-vos/" .. t.name) end
  end, debug.traceback)
  arkszept.logic = previousLogic
  if not ok then error(err, 0) end
  print("UI VOS OK: " .. #tests .. " grup")
end
