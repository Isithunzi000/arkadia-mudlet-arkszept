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
  function f.controller:processFile(path, mode, done, ladderPlan)
    f.files[#f.files + 1] = { path = path, mode = mode, ladderPlan = ladderPlan }
    self.preview = { durationMs = 1000, caption = "", sourceName = "z pliku: a.wav" }
    done(self.preview, nil); return true
  end
  function f.controller:setCaption(value) self.preview.caption = value; return true end
  function f.controller:playVariant(codec, done) f.plays[#f.plays + 1] = codec; return true end
  function f.controller:cancel() self.preview = nil; return true end
  ui.setVosController(f.controller)
  ui.setVosReceiver(nil)
  ui.resetMcState()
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

test("tooltip cooldownu formatuje kanoniczny tekst normy m:ss", function()
  eq(ui.vosCooldownTip(65000), "Kolejna wiadomość głosowa za 1:05")
  eq(ui.vosCooldownTip(60000), "Kolejna wiadomość głosowa za 1:00")
  eq(ui.vosCooldownTip(500), "Kolejna wiadomość głosowa za 0:01")
  eq(ui.vosCooldownTip(0), "Kolejna wiadomość głosowa za 0:00")
  eq(ui.vosCooldownTip(nil), "Kolejna wiadomość głosowa za 0:00")
  eq(ui.vosCooldownTip(-500), "Kolejna wiadomość głosowa za 0:00")
end)

test("plik uzywa wspolnego pipeline i cooldown blokuje wejscie", function()
  local f = fixture()
  eq(ui.vosProcessFile("/wejscie/a.mp3"), true)
  eq(f.files[1].path, "/wejscie/a.mp3"); eq(f.files[1].mode, "solo")
  ui.cancelVosPreview(); f.cooldown = 1000
  local result, err = ui.vosProcessFile("/wejscie/b.mp3")
  eq(result, nil); assert(err); eq(#f.files, 1)
end)

test("drabinka: plan z celow liczony i przekazywany do kontrolera", function()
  local f = fixture()
  eq(ui.vosToggleRecording(), true)
  eq(f.starts[1].ladderPlan.capMs, 30000, "cap nagrania solo = twardy stop 30 s")
  eq(f.starts[1].ladderPlan.budgetBytes, 13980)
  eq(f.starts[1].ladderPlan.opusEligible, false, "caps=1: brak bit5")
  eq(ui.vosToggleRecording(), true)
  eq(ui.vosProcessFile("/wejscie/a.mp3"), true)
  eq(f.files[1].ladderPlan.capMs, 8720, "cap pliku = podloga plikowa 12k")
  eq(f.files[1].ladderPlan.budgetBytes, 13980)
  eq(f.files[1].ladderPlan.opusEligible, false)
end)

test("drabinka: telepatia solo capowana do 2 linii (15 460 ms)", function()
  local f = fixture()
  ui.activeContact.bearer = "telepatia"
  eq(ui.vosToggleRecording(), true)
  eq(f.starts[1].ladderPlan.capMs, 15460)
  eq(f.starts[1].ladderPlan.budgetBytes, 4640)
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

local function hasStatus(fragment)
  assert(ui.status.text:find(fragment, 1, true),
    "status nie zawiera: " .. fragment .. "; stan=" .. tostring(ui.status.text))
end

test("VoS sortuje wybranych odbiorcow i rozroznia multi od solo", function()
  local f = fixture()
  local b = { name = "B", bearer = "szept" }
  local c = { name = "C", bearer = "szept" }
  arkszept.logic.contacts = { ui.activeContact, b, c }
  arkszept.logic.mcMatchContacts = function() return f.matched or {} end

  f.matched = { "C", "B" }
  ui.mcAutoSelect({ "B", "C" }, "Druzyna")
  eq(ui.vosToggleRecording(), true)
  eq(f.starts[1].mode, "multi")
  eq(ui.vosToggleRecording(), true)
  assert(ui.sendVosPreview())
  eq(table.concat(f.sent[1].names, ","), "B,C")

  f.matched = { "C" }
  ui.mcAutoSelect({ "C" }, "Druzyna")
  eq(ui.vosToggleRecording(), true)
  eq(f.starts[2].mode, "solo")
  eq(ui.vosToggleRecording(), true)
  assert(ui.sendVosPreview())
  eq(table.concat(f.sent[2].names, ","), "C")

  f.matched = {}
  ui.mcAutoSelect({}, "Druzyna")
  ui.onComposerEvent("mc-radio-picked")
  eq(ui.vosToggleRecording(), true)
  eq(f.starts[3].mode, "solo")
  eq(ui.vosToggleRecording(), true)
  assert(ui.sendVosPreview())
  eq(table.concat(f.sent[3].names, ","), "A")
  ui.resetMcState()
end)

test("replay odrzuca brak odbiorcy danych i nieprawidlowy status", function()
  local f = fixture()
  local entry = { dir = "in", voice = { codecId = 0, bitstream = { 1 } } }
  local unavailable = "Odtwarzanie wiadomości głosowej nie jest dostępne"
  ui.setVosReceiver(nil)
  local result, err = ui.vosReplay(ui.activeContact, entry)
  eq(result, nil); eq(err, unavailable)

  f.replayCalls = 0
  ui.setVosReceiver({ enqueue = function()
    f.replayCalls = f.replayCalls + 1
    return f.replayStatus
  end })
  result, err = ui.vosReplay(nil, entry)
  eq(result, nil); eq(err, unavailable)
  result, err = ui.vosReplay(ui.activeContact, nil)
  eq(result, nil); eq(err, unavailable)
  result, err = ui.vosReplay(ui.activeContact, {})
  eq(result, nil); eq(err, unavailable)
  eq(f.replayCalls, 0)

  f.replayStatus = "invalid"
  result, err = ui.vosReplay(ui.activeContact, entry)
  eq(result, nil); eq(err, "invalid")
  f.replayStatus = nil
  result, err = ui.vosReplay(ui.activeContact, entry)
  eq(result, nil); eq(err, nil)
  eq(f.replayCalls, 2)
end)

test("start VoS obsluguje callback i wszystkie bledy natychmiastowe", function()
  local f = fixture()
  f.controller.startRecording = function(_, options, done)
    done("rec-ok", nil)
    return "rec-ok"
  end
  eq(ui.vosToggleRecording(), true)
  eq(ui.viewState().vosRecording, true)

  local callbackErr = { message = "start callback" }
  f = fixture()
  f.controller.startRecording = function(_, options, done)
    done(nil, callbackErr)
    return "rec-ignored"
  end
  local result, err = ui.vosToggleRecording()
  eq(result, nil); eq(err, callbackErr); hasStatus("start callback")
  eq(ui.viewState().vosRecording, false)

  local cases = {
    { err = { message = "start adapter" }, expected = "start adapter" },
    { err = "start tekst", expected = "start tekst" },
    { err = nil, expected = "Nie udało się rozpocząć nagrywania" },
  }
  for _, case in ipairs(cases) do
    f = fixture()
    f.controller.startRecording = function() return nil, case.err end
    result, err = ui.vosToggleRecording()
    eq(result, nil); eq(err, case.err); hasStatus(case.expected)
    eq(ui.viewState().vosRecording, false)
  end
end)

test("zakonczenie VoS raportuje bledy adaptera i callbacku", function()
  local cases = {
    { err = { message = "stop adapter" }, expected = "stop adapter" },
    { err = "stop tekst", expected = "stop tekst" },
    { err = nil, expected = "Nie udało się zakończyć nagrywania" },
  }
  for _, case in ipairs(cases) do
    local f = fixture()
    eq(ui.vosToggleRecording(), true)
    f.controller.finishRecording = function() return nil, case.err end
    local result, err = ui.vosToggleRecording()
    eq(result, nil); eq(err, case.err); hasStatus(case.expected)
    eq(ui.viewState().vosRecording, false)
  end

  for _, case in ipairs({
    { err = { message = "stop callback" }, expected = "stop callback" },
    { err = "stop callback tekst", expected = "stop callback tekst" },
  }) do
    local f = fixture()
    eq(ui.vosToggleRecording(), true)
    f.controller.finishRecording = function(_, reason, done)
      done(nil, case.err)
      return true
    end
    eq(ui.vosToggleRecording(), true)
    hasStatus(case.expected)
    eq(ui.viewState().vosRecording, false)
  end
end)

test("plik VoS waliduje wejscie i raportuje bledy przetwarzania", function()
  local f = fixture()
  local result, err = ui.vosProcessFile(nil)
  eq(result, nil); eq(err, "Wybierz plik audio")
  result, err = ui.vosProcessFile("")
  eq(result, nil); eq(err, "Wybierz plik audio")
  eq(#f.files, 0)

  local cases = {
    { err = { message = "plik adapter" }, expected = "plik adapter" },
    { err = "plik tekst", expected = "plik tekst" },
    { err = nil, expected = "Nie udało się przetworzyć pliku" },
  }
  for _, case in ipairs(cases) do
    f = fixture()
    f.controller.processFile = function() return nil, case.err end
    result, err = ui.vosProcessFile("/wejscie/a.mp3")
    eq(result, nil); eq(err, case.err); hasStatus(case.expected)
  end

  for _, case in ipairs({
    { err = { message = "plik callback" }, expected = "plik callback" },
    { err = "plik callback tekst", expected = "plik callback tekst" },
  }) do
    f = fixture()
    f.controller.processFile = function(_, path, mode, done)
      done(nil, case.err)
      return true
    end
    eq(ui.vosProcessFile("/wejscie/a.mp3"), true)
    hasStatus(case.expected)
  end
end)

test("akcje podgladu VoS maja jawne ograniczenia i bledy", function()
  local f = fixture()
  ui.setVosController(nil)
  eq(ui.cancelVosPreview(), false)
  local result, err = ui.vosSetCaption("podpis")
  eq(result, nil); eq(err, "Brak podglądu VoS")
  result, err = ui.vosPreviewPlay(0)
  eq(result, nil); eq(err, "Brak podglądu VoS")
  result, err = ui.sendVosPreview()
  eq(result, nil); eq(err, "Nagrywanie głosowe nie jest dostępne")

  f = fixture()
  eq(ui.cancelVosPreview(), false)
  result, err = ui.vosSetCaption("podpis")
  eq(result, nil); eq(err, "Brak podglądu VoS")
  result, err = ui.vosPreviewPlay(0)
  eq(result, nil); eq(err, "Brak podglądu VoS")
  result, err = ui.sendVosPreview()
  eq(result, nil); eq(err, "Brak podglądu VoS")

  eq(ui.vosToggleRecording(), true)
  eq(ui.vosToggleRecording(), true)
  local captionErr = { message = "podpis odrzucony" }
  f.controller.setCaption = function() return false, captionErr end
  result, err = ui.vosSetCaption("podpis")
  eq(result, false); eq(err, captionErr)

  f.controller.playVariant = function(_, codec, done)
    done(nil, { message = "odsluch callback" })
    return true
  end
  eq(ui.vosPreviewPlay(0), true); hasStatus("odsluch callback")
  f.controller.playVariant = function(_, codec, done)
    done(nil, "odsluch callback tekst")
    return true
  end
  eq(ui.vosPreviewPlay(0), true); hasStatus("odsluch callback tekst")

  arkszept.logic = nil
  result, err = ui.sendVosPreview()
  eq(result, nil); eq(err, "Wysyłka VoS nie jest dostępna")

  f = fixture()
  eq(ui.vosToggleRecording(), true)
  eq(ui.vosToggleRecording(), true)
  arkszept.logic.sendVosPreview = nil
  result, err = ui.sendVosPreview()
  eq(result, nil); eq(err, "Wysyłka VoS nie jest dostępna")
end)

return function()
  local ok, err = xpcall(function()
    for _, t in ipairs(tests) do t.fn(); print("PASS ui-vos/" .. t.name) end
  end, debug.traceback)
  arkszept.logic = previousLogic
  if not ok then error(err, 0) end
  print("UI VOS OK: " .. #tests .. " grup")
end
