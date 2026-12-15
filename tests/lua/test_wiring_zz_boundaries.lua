-- Granice okablowania: swieze instancje wiring.lua z rejestrowanymi
-- zaleznosciami. Testuje wylacznie kontrakty produktu, bez macierzy natywnych.

local tests = {}
local function test(name, fn) tests[#tests + 1] = { name = name, fn = fn } end
local function eq(a, b, msg)
  assert(a == b, (msg or "rownosc") .. ": " .. tostring(a) .. " ~= " .. tostring(b))
end
local function yes(v, msg) assert(v, msg or "oczekiwano wartosci prawdziwej") end
local function no(v, msg) assert(not v, msg or "oczekiwano wartosci falszywej") end
local function count(t) local n = 0 for _ in pairs(t) do n = n + 1 end return n end
local function upvalue(fn, name)
  local i = 1
  while true do
    local key, value = debug.getupvalue(fn, i)
    assert(key ~= nil, "brak upvalue " .. name)
    if key == name then return value, i end
    i = i + 1
  end
end
local function setUpvalue(fn, name, value)
  local _, i = upvalue(fn, name)
  debug.setupvalue(fn, i, value)
end

local MODULES = {
  "arkszept.wire", "arkszept.logic", "arkszept.transport",
  "arkszept.storage", "arkszept.timers", "arkszept.caps",
  "arkszept.audio.runtime", "arkszept.vos_io", "arkszept.vos_controller",
  "arkszept.vos_receiver", "arkszept.ios_io", "arkszept.ios_preview",
  "arkszept.ios_receiver", "arkszept.ui", "arkszept.host",
  "arkszept.updater", "arkszept.gmcp_objects", "arkszept.utf8",
}

local function fixture(configure)
  local f = {
    calls = {}, echoes = {}, deleted = 0, events = {}, timers = {},
    every = {}, tempTimers = {}, machineOptions = {}, mkdirs = {},
    imagesSaved = {}, imagesRemoved = {}, contactsSaved = 0,
    status = {}, renders = 0, hostRepaints = 0, hostAttached = false,
    hostTeardowns = 0, transportTeardowns = 0, sendErrorsCleared = 0,
    resetRuntimeCalls = 0,
    prefs = {}, header = { kind = "none" }, frame = { type = "msg" },
    decoded = { 2, 3 }, applyInner = { kind = "text", text = "odebrane" },
    sessionOpen = { kind = "badtag" }, sessionActive = true,
  }
  local function record(name)
    return function(...)
      f.calls[#f.calls + 1] = { name = name, args = { ... } }
    end
  end
  f.record = record

  local utf8 = {
    encode = function(v) return tostring(v) end,
    decode = function(v) return tostring(v or "") end,
  }
  f.utf8 = utf8
  local entropy = { events = {} }
  function entropy.addEvent(v) entropy.events[#entropy.events + 1] = v end
  f.entropy = entropy
  local wire = {
    VOICE_TIER_MAX_LINES = 6,
    newEntropyPool = function(options)
      f.entropyOptions = options
      return entropy
    end,
    makeKeygen2 = function(options)
      f.keygenOptions = options
      return function() return { priv = { 1 }, pub = { 2 } } end
    end,
    newContactMachine2 = function(options)
      f.machineOptions[#f.machineOptions + 1] = options
      local machine = { state = "sparowany", caps = options.caps }
      machine.session = {
        open = function(bytes) f.openBytes = bytes return f.sessionOpen end,
        active = function() return f.sessionActive end,
      }
      machine.applyInner = function(inner)
        f.appliedInner = inner
        return f.applyInner
      end
      return machine
    end,
    base32Decode = function(v)
      f.base32Input = v
      if f.decodeThrows then error("synthetic decode") end
      return f.decoded
    end,
    parseFrame2 = function(bytes)
      f.parseCalled = true
      f.parsedBytes = bytes
      return f.frame
    end,
    matchHeader2 = function(text) f.headerText = text return f.header end,
    bufferKey = function(sender, id) return tostring(sender) .. ":" .. tostring(id) end,
    newReassembler = function(options)
      f.reassemblerOptions = options
      return {
        ingest = function(...)
          f.reassembled = { ... }
          if f.autoComplete then
            options.onComplete("buffer", f.completeText or "DATA", f.completeMetas or {
              [1] = { sender = "Nadawca", bearer = "szept", originalText = "oryginal" },
            })
          end
        end,
      }
    end,
    msgIdFromCounter = function(n) return "MSG" .. tostring(n) end,
    noticeIncoming = function(n) return "IN:" .. tostring(n) end,
    noticeTelepathy = function(n) return "TELE:" .. tostring(n) end,
    noticeTelepathyInvalid = function(n) return "BADTELE:" .. tostring(n) end,
    noticeUnknownOffer = function(n) return "UNKNOWN:" .. tostring(n) end,
    noticeEcho = function(n) return "OUT:" .. tostring(n) end,
  }
  f.wire = wire

  local logic = {
    nowMs = function() return 1234 end,
    findContactCi = function(name)
      for _, c in ipairs(f.wiring and f.wiring.contacts or {}) do
        if string.lower(c.name) == string.lower(tostring(name)) then return c end
      end
      return nil
    end,
    -- MP-07/3: lustro findByGenitive logiki (teleRemote rozstrzyga
    -- dopełniacz z linii zdalnej telepatii 1:1 z norma)
    findByGenitive = function(genitive)
      local lc = string.lower(tostring(genitive or ""))
      local out = {}
      for _, c in ipairs(f.wiring and f.wiring.contacts or {}) do
        if c.genitive and c.genitive ~= "" and c.genitive == lc then
          out[#out + 1] = c
        end
      end
      return out
    end,
    epochOf = function() return "EPOCH" end,
    voiceLabelText = function(ms, caption) return tostring(ms) .. ":" .. caption end,
    appendHistory = function(c, entry)
      f.calls[#f.calls + 1] = { name = "appendHistory", c = c, entry = entry }
      c.history = c.history or {}
      c.history[#c.history + 1] = entry
    end,
    reportDesync = record("reportDesync"),
    noteLegacyVersion = record("noteLegacyVersion"),
    handleControlFrame2 = record("handleControlFrame2"),
    handleImage = record("handleImage"),
    deleteIncoming = record("deleteIncoming"),
    reactionIncoming = record("reactionIncoming"),
    purgeHistory = function(c) c.history = {} return true end,
    sweepExpired = function() return f.swept or 0 end,
    setStatus = function(...) f.status[#f.status + 1] = { ... } end,
    sendImage = function(c, image)
      f.sentImage = { c = c, image = image }
      return f.sendImageResult or { ok = true }
    end,
    handleEcho = function() return f.echoVerdict or "keep" end,
    handleSendError = record("handleSendError"),
    sendErrors = { clear = function() f.sendErrorsCleared = f.sendErrorsCleared + 1 end },
    resetRuntime = function() f.resetRuntimeCalls = f.resetRuntimeCalls + 1 end,
  }
  f.logic = logic

  local transport = {
    handlers = {},
    sendFrameLines = record("sendFrameLines"),
    teardown = function() f.transportTeardowns = f.transportTeardowns + 1 end,
  }
  f.transport = transport
  local storage = {
    saveContacts = function() f.contactsSaved = f.contactsSaved + 1 end,
    loadContacts = function(revive)
      f.revive = revive
      if f.loadContacts then return f.loadContacts(revive) end
      return {}
    end,
    saveMachineSnapshot = record("saveMachineSnapshot"),
    loadMachineSnapshot = function(name) f.loadedMachine = name return f.machineSnapshot end,
    saveEntropySnapshot = record("saveEntropySnapshot"),
    loadEntropySnapshot = function() return f.entropySnapshot end,
    loadTtlSec = function() return 60 end,
    saveImagePreview = function(name, path)
      f.imagesSaved[#f.imagesSaved + 1] = { kind = "preview", name = name, path = path }
      return f.previewPath or "/profil/preview.png"
    end,
    saveImageBytes = function(name, image)
      f.imagesSaved[#f.imagesSaved + 1] = { kind = "bytes", name = name, image = image }
      return f.bytesPath or "/profil/image.bin"
    end,
    removeImageFiles = function(image)
      f.imagesRemoved[#f.imagesRemoved + 1] = image
    end,
  }
  f.storage = storage
  local timers = {
    after = function(key, ms, cb)
      f.timers[key] = { ms = ms, cb = cb }
      return key
    end,
    cancel = function(key) f.calls[#f.calls + 1] = { name = "timerCancel", key = key } end,
    every = function(key, seconds, cb)
      f.every[key] = { seconds = seconds, cb = cb }
      return key
    end,
  }
  f.timersModule = timers
  local caps = { forRuntime = function(audio) f.capsAudio = audio return 0x34 end }
  f.caps = caps

  local runner = { state = "ready", info = { version = 1 }, capabilities = { capture = true } }
  function runner:start() return self.info, nil end
  function runner:stopAll(reason)
    if f.stopAudioThrows then error("synthetic stop") end
    f.audioStopped = reason
    return 0
  end
  f.runner = runner
  local audioRuntime = { new = function(options)
    f.audioOptions = options
    if f.audioNewThrows then error("synthetic audio new") end
    return f.audioNewResult or runner
  end }
  f.audioRuntime = audioRuntime

  local adapter = { kind = "vos-adapter" }
  local controller = { cancel = function(self) f.vosCancelled = true end }
  local receiver = {
    purgeContact = function(self, name) record("vosPurge")(name) end,
    stopAll = function(self, reason) f.vosStopped = reason end,
    enqueue = record("vosEnqueue"),
  }
  local vosIo = { new = function(options) f.vosIoOptions = options return adapter end }
  local vosController = { new = function(options)
    f.vosControllerOptions = options
    return f.vosController or controller
  end }
  local vosReceiver = { new = function(options)
    f.vosReceiverOptions = options
    return f.vosReceiver or receiver
  end }
  f.vosIo, f.vosControllerModule, f.vosReceiverModule = vosIo, vosController, vosReceiver

  local iosIo = { new = function(options)
    f.iosIoOptions = f.iosIoOptions or {}
    f.iosIoOptions[#f.iosIoOptions + 1] = options
    return { directory = options.directory }
  end }
  local preview = {
    preview = nil,
    cancel = function(self, reason) f.iosPreviewCancelled = reason end,
  }
  local iosReceiver = {
    cancel = function(self, reason) f.iosReceiverCancelled = reason end,
    accept = function(self, c, entry, cb)
      f.imageAccept = { c = c, entry = entry, cb = cb }
      return f.imageAcceptStarted
    end,
  }
  local iosPreview = { new = function(options)
    f.iosPreviewOptions = options
    return f.iosPreview or preview
  end }
  local iosReceiverModule = { new = function(options)
    f.iosReceiverOptions = options
    return f.iosReceiver or iosReceiver
  end }
  f.iosPreviewDefault, f.iosReceiverDefault = preview, iosReceiver

  local ui = {
    contacts = nil,
    activeContact = nil,
    setVosController = function(v) f.uiVosController = v end,
    setVosReceiver = function(v) f.uiVosReceiver = v end,
    setIosController = function(v) f.uiIosController = v end,
    loadVoiceAutoplay = function() return f.autoplay end,
    renderActiveHistory = function() f.renders = f.renders + 1 end,
    switchTo = function(name) f.switchedTo = name end,
    cancelInline = function() f.inlineCancelled = true end,
    showImageEntry = function(entry, path)
      f.shownImage = { entry = entry, path = path }
      return f.showImageResult
    end,
    resetMcState = function() f.mcReset = true end,
    rewindImageLabels = function() f.imagesRewound = true end,
  }
  f.ui = ui
  local host = {
    attach = function() f.hostAttach = (f.hostAttach or 0) + 1 end,
    isAttached = function() return f.hostAttached end,
    repaint = function() f.hostRepaints = f.hostRepaints + 1 end,
    teardown = function() f.hostTeardowns = f.hostTeardowns + 1 end,
  }
  f.host = host
  local updater = { check = function(manual) f.updateManual = manual end }
  local gmcpObjects = {
    applyNums = function(v) f.gmcpNums = v end,
    applyData = function(v) f.gmcpData = v end,
  }

  local values = {
    ["arkszept.wire"] = wire, ["arkszept.logic"] = logic,
    ["arkszept.transport"] = transport, ["arkszept.storage"] = storage,
    ["arkszept.timers"] = timers, ["arkszept.caps"] = caps,
    ["arkszept.audio.runtime"] = audioRuntime, ["arkszept.vos_io"] = vosIo,
    ["arkszept.vos_controller"] = vosController, ["arkszept.vos_receiver"] = vosReceiver,
    ["arkszept.ios_io"] = iosIo, ["arkszept.ios_preview"] = iosPreview,
    ["arkszept.ios_receiver"] = iosReceiverModule, ["arkszept.ui"] = ui,
    ["arkszept.host"] = host, ["arkszept.updater"] = updater,
    ["arkszept.gmcp_objects"] = gmcpObjects, ["arkszept.utf8"] = utf8,
  }
  f.values = values
  f.fail = {}
  f.getMudletHomeDir = function() return "/profil" end
  f.lfs = { mkdir = function(path) f.mkdirs[#f.mkdirs + 1] = path return true end }

  _G.arkszept = { utf8 = utf8 }
  _G.echo = function(s) f.echoes[#f.echoes + 1] = s end
  _G.hecho = nil
  _G.deleteLine = function() f.deleted = f.deleted + 1 end
  _G.getMudletHomeDir = function() return f.getMudletHomeDir() end
  _G.lfs = f.lfs
  _G.gmcp = nil
  _G.loadPrefs = function(key) return f.prefs[key] end
  _G.savePrefs = function(key, value) f.prefs[key] = value end
  _G.tempTimer = function(seconds, cb)
    f.tempTimers[#f.tempTimers + 1] = { seconds = seconds, cb = cb }
  end
  _G.registerAnonymousEventHandler = function(name, cb) f.events[name] = cb end

  if configure then configure(f) end
  for _, name in ipairs(MODULES) do
    package.loaded[name] = nil
    if f.fail[name] then
      package.preload[name] = function() error("synthetic unavailable " .. name) end
    else
      local value = values[name]
      package.preload[name] = function() return value end
    end
  end
  local wiring = assert(loadfile("src/arkszept/wiring.lua"))()
  f.wiring = wiring
  return f
end

local function named(f, name)
  local out = {}
  for _, call in ipairs(f.calls) do if call.name == name then out[#out + 1] = call end end
  return out
end

local function withIoOpen(replacement, fn)
  local original = io.open
  io.open = replacement
  local ok, err = pcall(fn)
  io.open = original
  if not ok then error(err) end
end

test("wymagane moduly maja jawny blad ladowania", function()
  for _, name in ipairs({ "arkszept.wire", "arkszept.logic",
      "arkszept.transport", "arkszept.storage" }) do
    local f = fixture(function(f) f.fail[name] = true end)
    eq(f.wiring._error, "arkszept.wiring: brak wymaganego modulu", name)
  end
end)

test("caps odswiezaja maszyny i maja fallback", function()
  local f = fixture()
  eq(f.wiring.currentCaps(), 0x34)
  local a = f.wiring.addContact("A")
  local b = { name = "B" }
  f.wiring.contacts[#f.wiring.contacts + 1] = b
  f.wiring.currentCaps()
  eq(a.machine.caps, 0x34)
  eq(b.machine, nil)
  local missing = fixture(function(f) f.fail["arkszept.caps"] = true end)
  eq(missing.wiring.currentCaps(), 0x12)
  local wrong = fixture(function(f) f.values["arkszept.caps"] = {} end)
  eq(wrong.wiring.currentCaps(), 0x12)
end)

test("systemowe bajty losowe odrzucaja bledne wejscia i krotkie odczyty", function()
  local f = fixture()
  local random = f.keygenOptions.randomBytes
  eq(random("2"), nil)
  eq(random(0), nil)
  eq(random(1.5), nil)
  withIoOpen(function() return nil end, function() eq(random(2), nil) end)
  withIoOpen(function()
    return { read = function() error("synthetic read") end, close = function() end }
  end, function() eq(random(2), nil) end)
  withIoOpen(function()
    return { read = function() return { 1, 2 } end, close = function() end }
  end, function() eq(random(2), nil) end)
  withIoOpen(function()
    return { read = function() return "x" end, close = function() end }
  end, function() eq(random(2), nil) end)
  withIoOpen(function(path, mode)
    eq(path, "/dev/urandom"); eq(mode, "rb")
    return { read = function(self, n) return "ab" end,
      close = function() f.urandomClosed = true end }
  end, function()
    local out = random(2)
    eq(out[1], 97); eq(out[2], 98); eq(f.urandomClosed, true)
  end)
end)

test("entropia ma pusty stan brak utf8 i chronione zdarzenia", function()
  local f = fixture()
  local before = #f.entropy.events
  setUpvalue(f.wiring.stirEntropy, "entropyPool", nil)
  f.wiring.stirEntropy("bez-puli")
  eq(#f.entropy.events, before)
  local g = fixture()
  package.loaded["arkszept.utf8"] = nil
  package.preload["arkszept.utf8"] = function() error("synthetic utf8") end
  g.wiring.stirEntropy("bez-utf8")
  eq(#g.entropy.events, 0)
  local h = fixture(function(f)
    f.logic.nowMs = nil
    f.utf8.encode = function() return nil end
  end)
  h.wiring.stirEntropy("bez-kodowania")
  eq(#h.entropy.events, 0)
  local i = fixture(function(f)
    f.entropy.addEvent = function() error("synthetic entropy") end
  end)
  i.wiring.stirEntropy("chronione")
  eq(i.wiring._error, nil)
  local j = fixture()
  j.wiring.stirEntropy("poprawne-zdarzenie")
  eq(#j.entropy.events, 1, "poprawne zdarzenie trafia do puli")
  yes(string.find(j.entropy.events[1], "poprawne-zdarzenie|1234|", 1, true),
    "zdarzenie zawiera tag i znacznik czasu")
end)

test("fabryka maszyny obsluguje timery persist i snapshot", function()
  local f = fixture(function(f) f.machineSnapshot = { state = "saved" } end)
  local c = f.wiring.addContact("Kontakt")
  local options = f.machineOptions[#f.machineOptions]
  eq(options.snapshot.state, "saved")
  eq(options.caps, 0x34)
  local key = options.setTimeoutFn(function() end, 25)
  eq(f.timers[key].ms, 25)
  options.clearTimeoutFn(key)
  eq(named(f, "timerCancel")[1].key, key)
  options.persist({ x = 1 })
  eq(named(f, "saveMachineSnapshot")[1].args[1], "Kontakt")
  local without = fixture(function(f) f.fail["arkszept.timers"] = true end)
  local wc = without.wiring.addContact("BezTimerow")
  local wo = without.machineOptions[#without.machineOptions]
  eq(wo.setTimeoutFn(function() end, 1), nil)
  wo.clearTimeoutFn("brak")
  local noCancel = fixture(function(f) f.values["arkszept.timers"] = { after = f.timersModule.after } end)
  noCancel.wiring.addContact("BezCancel")
  local no = noCancel.machineOptions[#noCancel.machineOptions]
  no.clearTimeoutFn("brak")
end)

test("brak modulu audio daje kompletny niedostepny runner", function()
  local f = fixture(function(f) f.fail["arkszept.audio.runtime"] = true end)
  local runner = f.wiring.audio
  eq(runner.state, "unavailable")
  eq(runner.error.code, "AUDIO_UNAVAILABLE")
  eq(runner:supports("capture"), false)
  local callbackError
  local result, err = runner:run({}, {}, function(_, e) callbackError = e end)
  eq(result, nil); eq(err, runner.error); eq(callbackError, runner.error)
  eq(runner:run({}, {}, nil), nil)
  eq(runner:stopAll(), 0)
  eq(runner.state, "stopped")
  yes(#f.echoes > 0, "degradacja zgloszona w grze")
end)

test("inicjalizacja i start audio maja rozne bledy", function()
  local thrown = fixture(function(f) f.audioNewThrows = true end)
  eq(thrown.wiring.audio.state, "unavailable")
  eq(thrown.wiring.audio.error.code, "AUDIO_INIT")
  local wrong = fixture(function(f)
    f.audioRuntime.new = function() return "zly-runner" end
  end)
  eq(wrong.wiring.audio.error.code, "AUDIO_INIT")
  yes(string.find(wrong.wiring.audio.error.message, "zly%-runner"))
  local start = fixture(function(f)
    f.runner.start = function() error("synthetic start") end
  end)
  eq(start.wiring.audio.state, "unavailable")
  eq(start.wiring.audio.error.code, "AUDIO_START")
  local stopped = fixture(function(f) f.stopAudioThrows = true end)
  stopped.wiring.bootstrap()
  eq(stopped.runner.state, "stopped")
  eq(stopped.runner.error.code, "AUDIO_CLEANUP")
end)

test("niepoprawny modul audio ma trzy rownowazne degradacje", function()
  local missing = fixture(function(f) f.fail["arkszept.audio.runtime"] = true end)
  eq(missing.wiring.audio.error.code, "AUDIO_UNAVAILABLE")
  local scalar = fixture(function(f) f.values["arkszept.audio.runtime"] = "zly-modul" end)
  eq(scalar.wiring.audio.error.code, "AUDIO_UNAVAILABLE")
  local empty = fixture(function(f) f.values["arkszept.audio.runtime"] = {} end)
  eq(empty.wiring.audio.error.code, "AUDIO_UNAVAILABLE")
end)

test("start VoS jest opcjonalny przy kazdej brakujacej zaleznosci", function()
  for _, name in ipairs({ "arkszept.vos_io", "arkszept.vos_controller",
      "arkszept.vos_receiver" }) do
    local f = fixture(function(f) f.fail[name] = true end)
    eq(f.wiring.vosController, nil, name)
  end
  for _, name in ipairs({ "arkszept.vos_io", "arkszept.vos_controller",
      "arkszept.vos_receiver" }) do
    local f = fixture(function(f) f.values[name] = {} end)
    eq(f.wiring.vosController, nil, name .. " bez new")
  end
end)

test("callbacks VoS publikuja stan kolejki bledow i zmian", function()
  local f = fixture()
  local options = f.vosReceiverOptions
  eq(options.loadAutoplay(), nil)
  f.autoplay = true
  eq(options.loadAutoplay(), true)
  f.ui.loadVoiceAutoplay = nil
  eq(options.loadAutoplay(), true)
  local c = { name = "A", history = {} }
  options.onQueueFull(c)
  eq(c.history[1].kind, "info")
  options.onError(nil)
  options.onError({ message = "blad odtwarzania" })
  eq(f.status[2][1], "blad odtwarzania")
  f.logic.setStatus = nil
  options.onError({ message = "bez statusu" })
  options.onChanged()
  eq(f.renders, 1)
  f.wiring.bootstrap()
  eq(f.vosCancelled, true)
  eq(f.vosStopped, "reload")
end)

test("IoS zapisuje preferencje podgladu i tworzy katalogi", function()
  local f = fixture()
  local options = f.iosPreviewOptions
  eq(options.loadGray(), false)
  f.prefs["arkszept.v3.ios.gray"] = true
  eq(options.loadGray(), true)
  options.saveGray(true)
  eq(f.prefs["arkszept.v3.ios.gray"], true)
  _G.savePrefs = nil
  options.saveGray(false)
  _G.loadPrefs = nil
  eq(options.loadGray(), false)
  eq(f.wiring.iosDirectory, nil)
  eq(f.iosIoOptions[1].directory, "/profil/arkszept/ios/send")
  eq(f.iosIoOptions[2].directory, "/profil/arkszept/ios/receive")
  eq(f.uiIosController, f.wiring.iosPreview)
  f.wiring.bootstrap()
  eq(f.iosPreviewCancelled, "reload")
  eq(f.iosReceiverCancelled, "reload")
end)

test("IoS bez audio tylko anuluje poprzedni stan", function()
  local f = fixture()
  local startIos = upvalue(f.wiring.bootstrap, "startIos")
  f.wiring.audio = nil
  startIos()
  eq(f.iosPreviewCancelled, "reload")
  eq(f.iosReceiverCancelled, "reload")
  eq(f.wiring.iosPreview, nil)
  eq(f.wiring.iosReceiver, nil)
end)

test("IoS obsluguje katalog domyslny i brak lfs", function()
  local f = fixture(function(f)
    _G.getMudletHomeDir = nil
    _G.lfs = nil
  end)
  eq(f.iosIoOptions[1].directory, "./arkszept/ios/send")
  local slash = fixture(function(f)
    f.getMudletHomeDir = function() return "/profil///" end
    f.lfs.mkdir = nil
  end)
  eq(slash.iosIoOptions[1].directory, "/profil/arkszept/ios/send")
  eq(slash.vosIoOptions.directory, "/profil////arkszept/vos")
end)

test("wysylka obrazu zapisuje podglad i cofa plik przy bledzie", function()
  local f = fixture()
  local send = f.iosPreviewOptions.send
  local c = { name = "A" }
  local image = { previewPath = "/tmp/preview.png" }
  local result = send(c, image)
  eq(result.ok, true)
  eq(image.path, "/profil/preview.png")
  eq(image.previewPath, nil)
  local rejected = fixture(function(f)
    f.storage.saveImagePreview = function() return nil end
  end)
  local bad = rejected.iosPreviewOptions.send(c, { previewPath = "/tmp/x" })
  eq(bad.ok, false)
  eq(bad.reason, "Nie można zapisać podglądu obrazu")
  local failed = fixture(function(f) f.sendImageResult = { ok = false } end)
  local image2 = { previewPath = "/tmp/y" }
  eq(failed.iosPreviewOptions.send(c, image2).ok, false)
  eq(#failed.imagesRemoved, 1)
  eq(image2.path, nil)
  local nilResult = fixture(function(f) f.logic.sendImage = function() return nil end end)
  local image3 = { previewPath = "/tmp/z" }
  eq(nilResult.iosPreviewOptions.send(c, image3), nil)
  eq(image3.path, nil)
  local direct = fixture()
  eq(direct.iosPreviewOptions.send(c, { path = "/istnieje" }).ok, true)
  eq(#direct.imagesRemoved, 0)
end)

test("readFile VoS czyta bajty albo zwraca nil", function()
  local f = fixture()
  local read = f.vosControllerOptions.readFile
  withIoOpen(function() return nil end, function() eq(read("/brak"), nil) end)
  withIoOpen(function()
    return { read = function() return "ab" end, close = function() f.binaryClosed = true end }
  end, function()
    eq(read("/obraz"), "ab")
    eq(f.binaryClosed, true)
  end)
end)

test("onFrame rozdziela wszystkie rodzaje ramek", function()
  local f = fixture()
  local onFrame = f.transport.handlers.onFrame
  onFrame("A", "PUB", { kind = "none" })
  eq(#named(f, "noteLegacyVersion"), 1)
  onFrame("A", "PUB", { kind = "text", payload = "tajne", msgId = "M1" })
  onFrame("A", "PUB", { kind = "tele", payload = "tele", epoch = "E2", ttlSec = 9 })
  eq(#named(f, "appendHistory"), 2)
  onFrame("A", "PUB", { kind = "delete", counters = { 2, 5 } })
  onFrame("A", "PUB", { kind = "delete" })
  eq(#named(f, "deleteIncoming"), 2)
  onFrame("A", "PUB", { kind = "reaction", emoji = "+", counter = 4, dir = "out" })
  eq(#named(f, "reactionIncoming"), 1)
  onFrame("A", "PUB", { kind = "image", image = { bytes = { 1 } }, counter = 3, lineCount = 1 })
  eq(#named(f, "handleImage"), 1)
  for _, kind in ipairs({ "offer", "accept", "reset" }) do
    onFrame("A", "PUB", { kind = kind })
  end
  eq(#named(f, "handleControlFrame2"), 3)
  onFrame("A", "PUB", { kind = "unknown" })
  eq(pcall(onFrame, "A", "PUB", nil), false)
  f.logic.epochOf = nil
  onFrame("A", "PUB", { kind = "text", payload = "bez-epoki" })
end)

test("attach bez rejestru handlerow jest bezpieczny", function()
  local f = fixture(function(f) f.transport.handlers = nil end)
  eq(f.transport.handlers, nil)
  f.wiring.attach()
  eq(f.transport.handlers, nil)
end)

test("plaintext echo i desynchronizacja uzywaja wlasciwych kontaktow", function()
  local f = fixture()
  local existing = f.wiring.addContact("Alojzy", "alojzego", "alojzemu")
  f.transport.handlers.onIncoming("alojzy", "jawne")
  eq(named(f, "appendHistory")[1].c, existing)
  f.logic.findContactCi = nil
  f.transport.handlers.onIncoming("Nowy", "jawne")
  yes(f.wiring.find("Nowy"))
  f.echoVerdict = "hide"
  f.transport.handlers.echo("alojzemu", "x", "szept")
  eq(f.deleted, 1)
  f.echoVerdict = "keep-foreign"
  f.transport.handlers.echo("alojzemu", "x", "szept")
  eq(f.deleted, 1)
  f.echoVerdict = "keep"
  f.transport.handlers.echo("  alojzemu  ", "x", nil)
  eq(named(f, "appendHistory")[3].c, existing)
  f.transport.handlers.echo("alojzego", "x", "telepatia")
  eq(named(f, "appendHistory")[4].c, existing)
  f.transport.handlers.echo("Nieznany", "x", "szept")
  yes(f.wiring.find("Nieznany"))
  f.logic.handleEcho = nil
  f.transport.handlers.echo("alojzemu", "x", "szept")
  f.transport.handlers.onDesync("Desync")
  eq(#named(f, "reportDesync"), 1)
  f.transport.handlers.sendError("empty", "szept")
  eq(#named(f, "handleSendError"), 1)
  f.logic.handleSendError = nil
  f.transport.handlers.sendError("empty", "szept")
  _G.deleteLine = nil
  f.logic.handleEcho = function() return "hide" end
  f.transport.handlers.echo("alojzemu", "x", "szept")
end)

test("findContactCi pusta lista i findEchoContact bez dopasowania", function()
  local f = fixture(function(f) f.logic.findContactCi = nil end)
  f.transport.handlers.onIncoming("Pierwszy", "x")
  eq(#f.wiring.contacts, 1)
  f.transport.handlers.echo("  ", "x", "szept")
  yes(f.wiring.find("  "))
end)

local function beginIngest(f)
  f.header = { kind = "ok", partIdx = 1, partCount = 1, msgId = "M", fragment = "D" }
  eq(f.wiring.ingestIncomingLine("Nadawca", "MARKER", "szept"), true)
  assert(f.reassemblerOptions, "reassembly utworzone")
  return f.reassemblerOptions
end

local function complete(f, metas)
  beginIngest(f)
  f.reassemblerOptions.onComplete("buffer", "PAYLOAD", metas or {
    [1] = { sender = "Nadawca", bearer = "szept", originalText = "oryginal" },
  })
end

local function dispatchFunction(f)
  beginIngest(f)
  local decode = upvalue(f.reassemblerOptions.onComplete, "decodeAndDispatch")
  return upvalue(decode, "dispatchInner")
end

test("dekodowanie fail-open obejmuje wyjatek brak bajtow i zla ramke", function()
  local thrown = fixture(function(f) f.decodeThrows = true end)
  complete(thrown)
  eq(thrown.echoes[#thrown.echoes], "oryginal\n") -- kontrakt natywny: reprint z "\n" (F1/3)
  no(thrown.parseCalled, "wyjatek Base32 nie moze trafic do parseFrame2")
  local missing = fixture(function(f) f.decoded = nil end)
  complete(missing)
  eq(missing.echoes[#missing.echoes], "oryginal\n")
  no(missing.parseCalled, "brak bajtow nie moze trafic do parseFrame2")
  local malformed = fixture(function(f) f.frame = nil end)
  complete(malformed)
  eq(malformed.echoes[#malformed.echoes], "oryginal\n")
end)

test("legacy rozroznia dlugosc i znacznik wersji", function()
  local cases = {
    { n = 33, first = 1, legacy = true },
    { n = 41, first = 2, legacy = true },
    { n = 33, first = 2, legacy = false },
    { n = 41, first = 1, legacy = false },
    { n = 32, first = 1, legacy = false },
  }
  for _, case in ipairs(cases) do
    local f = fixture(function(f)
      f.frame = nil
      local bytes = {}
      for i = 1, case.n do bytes[i] = 0 end
      bytes[1] = case.first
      f.decoded = bytes
    end)
    complete(f)
    eq(#named(f, "noteLegacyVersion"), case.legacy and 1 or 0,
      "legacy " .. case.n .. "/" .. case.first)
    if not case.legacy then eq(f.echoes[#f.echoes], "oryginal\n") end
  end
end)

test("ramka kontrolna od nieznanego nadawcy: oferta z notka L1-3a, reszta cicho", function()
  -- L1-3a (dg index.ts:1547): oferta od postaci spoza kontaktow dostaje
  -- notke na ekran gry; ACCEPT/RESET od nieznajomych bez zmian — cicho.
  local f = fixture(function(f) f.frame = { type = "offer", pub = "P", caps = 3 } end)
  complete(f)
  eq(#named(f, "handleControlFrame2"), 0)
  eq(#f.echoes, 1)
  eq(f.echoes[1], "UNKNOWN:Nadawca\n")
  local noPub = fixture(function(f) f.frame = { type = "offer", caps = 3 } end)
  complete(noPub)
  eq(#named(noPub, "handleControlFrame2"), 0)
  eq(#noPub.echoes, 0, "oferta bez pub: bez notki")
  local known = fixture(function(f) f.frame = { type = "accept", pub = "P", caps = 4 } end)
  known.wiring.addContact("Nadawca")
  complete(known)
  eq(#named(known, "handleControlFrame2"), 1)
  local empty = fixture(function(f) f.frame = { type = "reset" } end)
  complete(empty, {})
  eq(#named(empty, "handleControlFrame2"), 0)
  eq(#empty.echoes, 0, "reset od nieznanego: cicho")
end)

test("odbior sesyjny znajduje kontakt zapasowy i obsluguje dup", function()
  local f = fixture(function(f)
    f.sessionOpen = { kind = "ok", inner = { 1 }, counter = 7 }
  end)
  local c = f.wiring.addContact("Kontakt")
  complete(f)
  eq(#named(f, "appendHistory"), 1)
  eq(named(f, "appendHistory")[1].c, c)
  eq(named(f, "appendHistory")[1].entry.counter, 7)
  local dup = fixture(function(f) f.sessionOpen = { kind = "dup" } end)
  dup.wiring.addContact("Kontakt")
  complete(dup)
  eq(#named(dup, "appendHistory"), 0)
  eq(#dup.echoes, 0)
end)

test("odbior sesyjny obsluguje pusta liste i nieaktywne maszyny", function()
  local f = fixture(function(f) f.sessionActive = false end)
  f.wiring.contacts = {
    { name = "BezMaszyny" },
    { name = "BezSesji", machine = {} },
    f.wiring.addContact("Nieaktywny"),
  }
  complete(f)
  eq(#f.echoes, 1)
  eq(#named(f, "reportDesync"), 0)
  local desync = fixture()
  desync.wiring.addContact("Aktywny")
  complete(desync)
  eq(#desync.echoes, 1)
  eq(#named(desync, "reportDesync"), 1)
  local empty = fixture()
  complete(empty, {})
  eq(#empty.echoes, 0)
  eq(#named(empty, "reportDesync"), 0)
  local primary = fixture(function(f) f.sessionOpen = { kind = "badtag" } end)
  local c = primary.wiring.addContact("Nadawca")
  c.machine.state = "niesparowany"
  complete(primary)
  eq(#named(primary, "reportDesync"), 0)
  eq(#primary.echoes, 1)
end)

test("dispatchInner voice pilnuje cap i uruchamia odbior", function()
  local f = fixture()
  local dispatch = dispatchFunction(f)
  local c = f.wiring.addContact("A")
  c.desync = true
  f.applyInner = { kind = "voice", voice = {
    caption = {}, durationMs = 100, codecId = 6, bitstream = { 1, 2 },
  } }
  dispatch(c, { 1 }, "", 3, "telepatia", 7)
  eq(c.history[1].kind, "error")
  eq(c.desync, true)
  dispatch(c, { 1 }, "", 4, "telepatia", 6)
  eq(c.history[2].kind, "msg")
  eq(c.history[2].channel, "tele")
  eq(c.desync, false)
  eq(#named(f, "vosEnqueue"), 1)
  f.wiring.vosReceiver = nil
  f.logic.epochOf = nil
  f.utf8.decode = function() return nil end
  dispatch(c, { 1 }, "Nadawca", 5, "szept", 1)
  eq(c.history[3].epoch, nil)
  eq(c.history[3].voice.caption, "")
end)

test("dispatchInner image text wipe unpair delete reaction i unknown", function()
  local f = fixture()
  local dispatch = dispatchFunction(f)
  local c = f.wiring.addContact("A")
  c.desync = true
  f.applyInner = { kind = "image", image = { bytes = { 1 } } }
  dispatch(c, {}, "", 1, "telepatia", 1)
  eq(#named(f, "handleImage"), 1)
  eq(c.desync, false)
  f.applyInner = { kind = "text", text = "wiadomosc", ttlSec = 8 }
  c.desync = true
  dispatch(c, {}, "", 2, "szept", 1)
  eq(c.desync, false)
  eq(c.history[#c.history].msgId, "MSG2")
  f.applyInner = { kind = "wipe" }
  dispatch(c, {}, "A", 3, "szept", 1)
  eq(#named(f, "vosPurge"), 1)
  eq(c.history[#c.history].kind, "info")
  f.wiring.vosReceiver = nil
  dispatch(c, {}, "A", 4, "szept", 1)
  f.applyInner = { kind = "unpair" }
  dispatch(c, {}, "A", 5, "szept", 1)
  eq(c.history[#c.history].kind, "info")
  f.applyInner = { kind = "delete", counters = { 2, 4 } }
  dispatch(c, {}, "A", 6, "szept", 1)
  f.applyInner = { kind = "delete" }
  f.logic.epochOf = nil
  dispatch(c, {}, "A", 7, "szept", 1)
  f.applyInner = { kind = "delete", counters = {} }
  dispatch(c, {}, "A", 8, "szept", 1)
  eq(#named(f, "deleteIncoming"), 2)
  f.applyInner = { kind = "reaction", emoji = "+", counter = 9, dir = "in" }
  dispatch(c, {}, "A", 9, "szept", 1)
  eq(#named(f, "reactionIncoming"), 1)
  f.applyInner = { kind = "future" }
  dispatch(c, {}, "A", 10, "szept", 1)
end)

test("reassembly ma timery timeout i porzadek sparse", function()
  local f = fixture()
  local options = beginIngest(f)
  local key = options.setTimeoutFn(function() end, 120)
  eq(f.timers[key].ms, 120)
  options.clearTimeoutFn(key)
  eq(named(f, "timerCancel")[1].key, key)
  options.onTimeout("buffer", "key", {
    [2] = { sender = "A", originalText = "drugi" },
    [1] = { sender = "A", originalText = "pierwszy" },
  })
  eq(f.echoes[1], "pierwszy\n")
  eq(f.echoes[2], "drugi\n")
  options.onTimeout("buffer", "key", {})
  options.onTimeout("buffer", "key", { [1] = false, [2] = {} })
  _G.echo = nil
  options.onTimeout("buffer", "key", { [1] = { originalText = "bez-echa" } })
  local without = fixture(function(f) f.fail["arkszept.timers"] = true end)
  local wo = beginIngest(without)
  eq(wo.setTimeoutFn(function() end, 1), "reasm1")
  wo.clearTimeoutFn("reasm1")
  without.wiring.ingestIncomingLine("Nadawca", "MARKER2", "szept")
end)

test("ingest obsluguje plaintext zdeformowany marker cap i wyjatki", function()
  local f = fixture()
  local c = f.wiring.addContact("A")
  c.encryptOut = false
  f.wiring.ingestIncomingLine("A", "jawne", "telepatia")
  eq(c.history[1].channel, "tele")
  eq(c.history[1].plain, true)
  f.wiring.ingestIncomingLine("Nieznany", "jawne", nil)
  eq(#f.wiring.contacts, 1)
  f.header = { kind = "bad" }
  f.wiring.ingestIncomingLine("A", "zly", "szept")
  eq(f.deleted, 1)
  _G.deleteLine = nil
  f.wiring.ingestIncomingLine("A", "zly", "szept")
  f.header = { kind = "ok", partCount = 3, partIdx = 1, msgId = "M", fragment = "D" }
  f.wiring.ingestIncomingLine("A", "tele", "telepatia")
  eq(f.echoes[#f.echoes], "BADTELE:A\n")
  f.wire.matchHeader2 = function() error("synthetic header") end
  eq(f.wiring.ingestIncomingLine("A", "wyjatek", "szept"), false)
  yes(f.wiring.lastIngestError)
  local broken = fixture(function(f)
    f.header = { kind = "ok", partCount = 1, partIdx = 1, msgId = "M", fragment = "D" }
    f.wire.newReassembler = function(options)
      f.reassemblerOptions = options
      return { ingest = function() error("synthetic ingest") end }
    end
  end)
  eq(broken.wiring.ingestIncomingLine("A", "MARKER", "szept"), false)
end)

test("deleteContact czysci podglad historie i aktywny widok", function()
  local f = fixture()
  local a = f.wiring.addContact("A")
  local b = f.wiring.addContact("B")
  f.ui.activeContact = a
  f.wiring.iosPreview.preview = { contact = a }
  eq(f.wiring.deleteContact("A"), true)
  eq(f.iosPreviewCancelled, "delete-contact")
  eq(f.switchedTo, "B")
  eq(f.inlineCancelled, true)
  eq(f.renders, 1)
  eq(f.wiring.deleteContact("nie-ma"), false)
  f.ui.activeContact = b
  f.ui.cancelInline = nil
  f.ui.renderActiveHistory = nil
  f.wiring.vosReceiver = nil
  f.wiring.iosPreview = nil
  eq(f.wiring.deleteContact("B"), true)
  eq(f.ui.activeContact, nil)
  local noUi = fixture(function(f) f.fail["arkszept.ui"] = true end)
  noUi.wiring.addContact("A")
  eq(noUi.wiring.deleteContact("A"), true)
end)

test("rawFallback obrazu zapisuje bajty i preferuje hosta", function()
  local f = fixture(function(f) f.hostAttached = true end)
  f.wiring.iosReceiver = nil
  local c = { name = "A", history = {} }
  eq(f.logic.onImageReceived(c, {}), true)
  local entry = { image = { bytes = { 1, 2 } } }
  eq(f.logic.onImageReceived(c, entry), true)
  eq(entry.image.path, "/profil/image.bin")
  eq(entry.image.bytes, nil)
  eq(f.shownImage, nil)
  f.hostAttached = false
  f.showImageResult = false
  local second = { image = { path = "/gotowy", bytes = { 3 } } }
  eq(f.logic.onImageReceived(c, second), false)
  eq(second.image.bytes, nil)
  eq(f.shownImage.path, "/gotowy")
  f.ui.showImageEntry = nil
  eq(f.logic.onImageReceived(c, { image = {} }), true)
  local noHost = fixture(function(f) f.fail["arkszept.host"] = true end)
  noHost.wiring.iosReceiver = nil
  noHost.showImageResult = true
  eq(noHost.logic.onImageReceived(c, { image = {} }), true)
  local noUi = fixture(function(f) f.fail["arkszept.ui"] = true end)
  noUi.wiring.iosReceiver = nil
  eq(noUi.logic.onImageReceived(c, { image = {} }), true)
end)

test("asynchroniczny odbior obrazu odrzuca usuniety wpis", function()
  local f = fixture(function(f) f.imageAcceptStarted = true end)
  local c = { name = "A", history = {} }
  local entry = { image = { path = "/obraz" } }
  eq(f.logic.onImageReceived(c, entry), true)
  f.imageAccept.cb(true)
  eq(#f.imagesRemoved, 1)
  eq(f.hostRepaints, 0)
end)

test("asynchroniczny odbior obrazu odswieza hosta albo legacy UI", function()
  local f = fixture(function(f)
    f.imageAcceptStarted = true
    f.hostAttached = true
  end)
  local c = { name = "A", history = {} }
  local entry = { image = { path = "/obraz" } }
  c.history[1] = entry
  f.logic.onImageReceived(c, entry)
  f.imageAccept.cb(true)
  eq(f.hostRepaints, 1)
  eq(f.shownImage, nil)
  f.imageAccept.cb(false)
  eq(f.hostRepaints, 2)
  eq(c.history[#c.history].kind, "msg")
  f.hostAttached = false
  f.imageAccept.cb(true)
  eq(f.shownImage.entry, entry)
  f.imageAccept.cb(false)
  eq(f.hostRepaints, 2)
  f.ui.showImageEntry = nil
  f.imageAccept.cb(true)
  local noRepaint = fixture(function(f)
    f.imageAcceptStarted = true
    f.hostAttached = true
    f.host.repaint = nil
  end)
  local e2 = { image = { path = "/obraz2" } }
  c.history[1] = e2
  noRepaint.logic.onImageReceived(c, e2)
  noRepaint.imageAccept.cb(true)
  eq(noRepaint.shownImage.entry, e2)
end)

test("accept nil wraca do rawFallback a false nie uruchamia go", function()
  local f = fixture(function(f) f.showImageResult = true end)
  local c = { name = "A", history = {} }
  local entry = { image = { bytes = { 1 } } }
  eq(f.logic.onImageReceived(c, entry), true)
  eq(entry.image.path, "/profil/image.bin")
  local held = fixture(function(f) f.imageAcceptStarted = false end)
  local e2 = { image = { bytes = { 2 } } }
  eq(held.logic.onImageReceived(c, e2), true)
  eq(e2.image.path, nil)
  eq(#held.imagesSaved, 0)
end)

test("fallback dekodowania zapisuje oryginal i informacje", function()
  local f = fixture()
  local c = { name = "A", history = {} }
  local entry = { image = { bytes = { 1 } } }
  f.logic.onImageFallback(c, entry)
  eq(entry.image.path, "/profil/image.bin")
  eq(entry.image.bytes, nil)
  yes(string.find(c.history[1].text, "/profil/image.bin", 1, true))
  local existing = { image = { path = "/juz", bytes = { 2 } } }
  f.logic.onImageFallback(c, existing)
  eq(existing.image.bytes[1], 2)
  f.logic.onImageFallback(c, {})
  yes(string.find(c.history[#c.history].text, "?", 1, true))
  f.logic.onImagePurge({ path = "/x" })
  eq(f.imagesRemoved[#f.imagesRemoved].path, "/x")
  f.logic.onVosPurgeContact("A")
  eq(#named(f, "vosPurge"), 1)
  f.wiring.vosReceiver = nil
  f.logic.onVosPurgeContact("A")
end)

test("readFileBytes obsluguje brak pliku pustosc i bajty", function()
  local f = fixture()
  withIoOpen(function() return nil end, function()
    eq(f.logic.readFileBytes("/brak"), nil)
  end)
  withIoOpen(function()
    return { read = function() return "" end, close = function() end }
  end, function()
    eq(#f.logic.readFileBytes("/pusty"), 0)
  end)
  withIoOpen(function()
    return { read = function() return "AB" end, close = function() f.readClosed = true end }
  end, function()
    local bytes = f.logic.readFileBytes("/dane")
    eq(bytes[1], 65); eq(bytes[2], 66); eq(f.readClosed, true)
  end)
end)

test("sweep TTL reaguje tylko na usuniete wpisy", function()
  local f = fixture()
  local tick = f.every["ttl-sweep"].cb
  tick()
  eq(f.renders, 0)
  f.swept = 2
  tick()
  eq(f.renders, 1)
  f.logic.sweepExpired = nil
  tick()
  f.ui.renderActiveHistory = nil
  f.logic.sweepExpired = function() return 1 end
  tick()
  local noUi = fixture(function(f) f.fail["arkszept.ui"] = true end)
  noUi.swept = 1
  noUi.every["ttl-sweep"].cb()
end)

test("bootstrap wiaze kontakty revive update i jednokrotny timer", function()
  local f = fixture(function(f)
    f.loadContacts = function(revive)
      local c = { name = "Zapisany", history = {} }
      revive(c, { machine = true })
      return { c }
    end
  end)
  eq(f.wiring.contacts[1].machine ~= nil, true)
  eq(f.ui.contacts, f.wiring.contacts)
  eq(f.logic.contacts, f.wiring.contacts)
  eq(f.hostAttach, 1)
  eq(#f.tempTimers, 1)
  eq(f.tempTimers[1].seconds, 10)
  f.tempTimers[1].cb()
  eq(f.updateManual, false)
  f.wiring.bootstrap()
  eq(#f.tempTimers, 1)
  local missing = fixture(function(f) f.fail["arkszept.updater"] = true end)
  missing.tempTimers[1].cb()
  local empty = fixture(function(f) f.values["arkszept.updater"] = {} end)
  empty.tempTimers[1].cb()
  local noTimer = fixture(function(f) _G.tempTimer = nil end)
  eq(#noTimer.tempTimers, 0)
end)

test("bootstrap toleruje brak UI hosta i timerow", function()
  local f = fixture(function(f)
    f.fail["arkszept.ui"] = true
    f.fail["arkszept.host"] = true
    f.fail["arkszept.timers"] = true
  end)
  eq(f.hostAttach, nil)
  eq(count(f.every), 0)
  local empty = fixture(function(f)
    f.values["arkszept.host"] = {}
    f.values["arkszept.timers"] = {}
  end)
  eq(empty.hostAttach, nil)
  eq(count(empty.every), 0)
end)

test("printGame i status audio maja powierzchnie zastepcze", function()
  local f = fixture()
  local colored = {}
  _G.hecho = function(s) colored[#colored + 1] = s end
  f.logic.printGame("pomarancz")
  eq(colored[1], "#e08a3c pomarancz\n")
  _G.hecho = nil
  f.logic.printGame("zwykly")
  eq(f.echoes[#f.echoes], "zwykly\n")
  _G.echo = nil
  f.logic.printGame("cicho")
  f.audioOptions.onStatus("ready", {}, nil)
  f.audioOptions.onStatus("unavailable", nil, nil)
end)

test("zdarzenia wyjscia i deinstalacji sprzataja zaleznosci", function()
  local f = fixture()
  local before = f.contactsSaved
  f.events["sysExitEvent"]()
  eq(f.resetRuntimeCalls, 1)
  eq(f.contactsSaved, before + 1)
  eq(f.audioStopped, "exit")
  f.logic.sendErrors = nil
  f.events["sysExitEvent"]()
  f.logic.resetRuntime = nil -- brak API resetu przy wyjsciu jest bezpieczny
  f.events["sysExitEvent"]()
  eq(f.contactsSaved, before + 3)
  f.logic.resetRuntime = function() f.resetRuntimeCalls = f.resetRuntimeCalls + 1 end
  f.events["sysUninstallPackage"]("sysUninstallPackage", "inna")
  eq(f.transportTeardowns, 0)
  f.events["sysUninstallPackage"]("sysUninstallPackage", "arkszept")
  eq(f.transportTeardowns, 1)
  eq(f.hostTeardowns, 1)
  eq(f.mcReset, true)
  eq(f.imagesRewound, true)
  f.transport.teardown = nil
  f.events["sysUninstallPackage"]("sysUninstallPackage", "arkszept")
  eq(f.transportTeardowns, 1)
  local minimal = fixture(function(f)
    f.fail["arkszept.host"] = true
    f.ui.resetMcState = nil
    f.ui.rewindImageLabels = nil
    f.logic.resetRuntime = nil -- brak API resetu jest bezpieczny (guard)
  end)
  minimal.events["sysUninstallPackage"]("sysUninstallPackage", "arkszept")
  eq(minimal.transportTeardowns, 1)
end)

test("GMCP Objects przekazuje Nums Data i braki paczek", function()
  local f = fixture()
  local nums, data = 0, 0
  f.values["arkszept.gmcp_objects"].applyNums = function(v)
    nums = nums + 1; f.gmcpNums = v
  end
  f.values["arkszept.gmcp_objects"].applyData = function(v)
    data = data + 1; f.gmcpData = v
  end
  f.events["gmcp.Objects.Nums"]()
  f.events["gmcp.Objects.Data"]()
  eq(nums, 1); eq(data, 1)
  eq(f.gmcpNums, nil); eq(f.gmcpData, nil)
  _G.gmcp = { Objects = { Nums = { 1, 2 }, Data = { name = "Cel" } } }
  f.events["gmcp.Objects.Nums"]()
  f.events["gmcp.Objects.Data"]()
  eq(f.gmcpNums[2], 2); eq(f.gmcpData.name, "Cel")
  _G.gmcp = { Objects = {} }
  f.events["gmcp.Objects.Nums"]()
  f.events["gmcp.Objects.Data"]()
  package.loaded["arkszept.gmcp_objects"] = nil
  package.preload["arkszept.gmcp_objects"] = function() error("synthetic gmcp") end
  f.events["gmcp.Objects.Nums"]()
  f.events["gmcp.Objects.Data"]()
  eq(nums, 3); eq(data, 3)
end)

test("rejestracja zdarzen bez API Mudleta jest no-op", function()
  local f = fixture(function(f) _G.registerAnonymousEventHandler = nil end)
  eq(count(f.events), 0)
  f.wiring.registerEvents()
  eq(count(f.events), 0)
end)

test("domkniecie caps persist audio i opcjonalnych UI", function()
  local f = fixture()
  local c = f.wiring.addContact("A")
  f.wiring.contacts[#f.wiring.contacts + 1] = { name = "BezMaszyny" }
  f.audioOptions.onStatus("ready", {}, nil)
  eq(c.machine.caps, 0x34)
  f.audioOptions.onStatus("unavailable", nil, {})
  f.entropyOptions.persist({ events = 1 })
  eq(#named(f, "saveEntropySnapshot"), 1)
  for _, mode in ipairs({ "missing", "false", "empty" }) do
    local g = fixture(function(f)
      if mode == "missing" then f.fail["arkszept.ui"] = true
      elseif mode == "false" then f.values["arkszept.ui"] = false
      else f.ui.renderActiveHistory = nil end
    end)
    if mode == "empty" then eq(g.vosReceiverOptions.loadAutoplay(), nil)
    else eq(g.vosReceiverOptions.loadAutoplay(), true) end
    g.vosReceiverOptions.onChanged()
  end
  local noAfter = fixture(function(f)
    f.values["arkszept.timers"] = { cancel = f.timersModule.cancel }
  end)
  noAfter.wiring.addContact("A")
  local options = noAfter.machineOptions[#noAfter.machineOptions]
  eq(options.setTimeoutFn(function() end, 1), nil)
  options.clearTimeoutFn("K")
  eq(#named(noAfter, "timerCancel"), 1)
end)

test("domkniecie opcjonalnych modulow IoS i wyniku wysylki", function()
  for _, name in ipairs({ "arkszept.ios_io", "arkszept.ios_preview",
      "arkszept.ios_receiver" }) do
    local f = fixture(function(f) f.fail[name] = true end)
    eq(f.wiring.iosPreview, nil)
  end
  local f = fixture()
  local result = f.iosPreviewOptions.send({ name = "A" }, {})
  eq(result.ok, true)
  f.sendImageResult = { ok = false }
  eq(f.iosPreviewOptions.send({ name = "A" }, {}).ok, false)
  eq(#f.imagesRemoved, 0)
end)

test("domkniecie legacy bez nadawcy i sesji glownej", function()
  local legacy = fixture(function(f)
    f.frame = nil
    f.decoded = { 1 }
    for i = 2, 33 do f.decoded[i] = 0 end
  end)
  complete(legacy, {})
  eq(#named(legacy, "noteLegacyVersion"), 1)
  local noSender = fixture(function(f)
    f.frame = nil
    f.decoded = { 1 }
    for i = 2, 33 do f.decoded[i] = 0 end
  end)
  complete(noSender, { [1] = { bearer = "szept", originalText = "x" } })
  eq(#named(noSender, "noteLegacyVersion"), 1)

  local ok = fixture(function(f)
    f.sessionOpen = { kind = "ok", inner = { 1 }, counter = 8 }
  end)
  ok.wiring.addContact("Nadawca")
  complete(ok)
  eq(#named(ok, "appendHistory"), 1)
  local dup = fixture(function(f) f.sessionOpen = { kind = "dup" } end)
  dup.wiring.addContact("Nadawca")
  complete(dup)
  eq(#dup.echoes, 0)
  local bad = fixture(function(f) f.sessionOpen = { kind = "badtag" } end)
  bad.wiring.addContact("Nadawca")
  complete(bad)
  eq(#named(bad, "reportDesync"), 1)
  local secondary = fixture(function(f)
    f.sessionOpen = { kind = "ok", inner = { 1 }, counter = 9 }
  end)
  secondary.wiring.addContact("Zapasowy")
  complete(secondary, { [1] = { sender = "", bearer = "szept", originalText = "x" } })
  eq(named(secondary, "appendHistory")[1].entry.text, "odebrane")
  local unpaired = fixture(function(f) f.sessionOpen = { kind = "badtag" } end)
  local c = unpaired.wiring.addContact("Zapasowy")
  c.machine.state = "niesparowany"
  complete(unpaired)
  eq(#named(unpaired, "reportDesync"), 0)
end)

test("domkniecie dispatch telepatii i pustych metadanych", function()
  local f = fixture()
  local dispatch = dispatchFunction(f)
  local c = f.wiring.addContact("A")
  f.applyInner = { kind = "image", image = {} }
  dispatch(c, {}, "Nadawca", 1, "szept", 1)
  eq(c.desync, false)
  f.applyInner = { kind = "text", text = "tele" }
  dispatch(c, {}, "Nadawca", 2, "telepatia", 1)
  eq(c.history[#c.history].channel, "tele")
  f.logic.epochOf = nil
  dispatch(c, {}, "", 3, "szept", 1)
  eq(c.history[#c.history].epoch, nil)
end)

test("domkniecie reassembly i ingest bez API usuwania", function()
  for _, mode in ipairs({ "empty", "after", "cancel" }) do
    local f = fixture(function(f)
      if mode == "empty" then f.values["arkszept.timers"] = {}
      elseif mode == "after" then f.values["arkszept.timers"] = { after = f.timersModule.after }
      else f.values["arkszept.timers"] = { cancel = f.timersModule.cancel } end
    end)
    local options = beginIngest(f)
    options.setTimeoutFn(function() end, 1)
    options.clearTimeoutFn("K")
  end
  local f = fixture()
  f.wiring.ingestIncomingLine("Nieznany", "jawny", "szept")
  local c = f.wiring.addContact("A")
  c.encryptOut = false
  f.wiring.ingestIncomingLine("A", "jawny", "szept")
  f.header = { kind = "ok", partCount = 3, partIdx = 1, msgId = "M", fragment = "D" }
  f.wiring.ingestIncomingLine("A", "tele", "telepatia")
  eq(f.deleted, 1)
  f.header = { kind = "ok", partCount = 1, partIdx = 1, msgId = "M", fragment = "D" }
  _G.deleteLine = nil
  eq(f.wiring.ingestIncomingLine("A", "MARKER", nil), true)
  eq(f.reassembled[1], "A:M")
end)

test("domkniecie deleteContact i handlerow opakowan", function()
  local empty = fixture()
  eq(empty.wiring.deleteContact("A"), false)
  local f = fixture()
  local a = f.wiring.addContact("A")
  f.wiring.addContact("B")
  f.ui.activeContact = f.wiring.contacts[2]
  eq(f.wiring.deleteContact("A"), true)
  eq(f.switchedTo, nil)
  local calls = {}
  f.wiring.ingestIncomingLine = function(who, text, bearer)
    calls[#calls + 1] = { who = who, text = text, bearer = bearer }
  end
  f.transport.handlers.incoming("A", "x")
  f.transport.handlers.teleRemote("B", "y")
  f.transport.handlers.teleLocal("C", "z")
  eq(calls[1].bearer, "szept")
  eq(calls[2].bearer, "telepatia")
  eq(calls[3].bearer, "telepatia")
  local before = f.contactsSaved
  f.logic.onContactsPersist()
  f.ui.onContactsPersist()
  eq(f.contactsSaved, before + 2)
end)

-- MP-07/3: teleRemote rozstrzyga dopełniacz PRZED ingestem (1:1 z norma
-- TELEPATHY_REMOTE_RE -> findByGenitive); bez tego ramki kontrolne z
-- linii zdalnej nie trafialy na kontakt i ginęły cicho.
test("teleRemote rozstrzyga dopełniacz jednoznaczny, kolizja = surowy tekst", function()
  local f = fixture()
  f.wiring.addContact("Adal", "adala", "adali")
  local calls = {}
  f.wiring.ingestIncomingLine = function(who, text, bearer)
    calls[#calls + 1] = { who = who, text = text, bearer = bearer }
  end
  f.transport.handlers.teleRemote("adala", "x")
  eq(calls[1].who, "Adal", "jedyny kandydat zastepuje dopełniacz")
  eq(calls[1].bearer, "telepatia")
  f.wiring.addContact("Adal2", "adala", "adali2")
  f.transport.handlers.teleRemote("adala", "y")
  eq(calls[2].who, "adala", "kolizja form = surowy dopelniacz (jak w normie)")
end)

test("domkniecie onFrame delete i form echo", function()
  local f = fixture()
  local c = f.wiring.addContact("A", nil, nil)
  f.logic.epochOf = nil
  f.transport.handlers.onFrame("A", "P", { kind = "delete", counters = { 1 } })
  f.logic.handleEcho = function() return "keep" end
  f.transport.handlers.echo("A", "x", "szept")
  eq(named(f, "appendHistory")[1].c, c)
  f.logic.findContactCi = nil
  f.transport.handlers.echo("Inny", "x", "szept")
  local empty = fixture(function(f) f.logic.findContactCi = nil end)
  empty.transport.handlers.echo("Nowy", "x", "szept")
  empty.transport.handlers.echo(nil, "x", "szept")
end)

test("domkniecie obrazu bez historii hosta i UI", function()
  local f = fixture(function(f) f.imageAcceptStarted = true end)
  local c = { name = "A" }
  local entry = { image = { path = "/x" } }
  f.logic.onImageReceived(c, entry)
  f.imageAccept.cb(true)
  eq(#f.imagesRemoved, 1)
  local noHost = fixture(function(f)
    f.imageAcceptStarted = true
    f.fail["arkszept.host"] = true
  end)
  local c2 = { name = "A", history = {} }
  local e2 = { image = { path = "/y" } }
  c2.history[1] = e2
  noHost.logic.onImageReceived(c2, e2)
  noHost.imageAccept.cb(true)
  eq(noHost.shownImage.entry, e2)
  local noAttached = fixture(function(f)
    f.imageAcceptStarted = true
    f.host.isAttached = nil
  end)
  noAttached.logic.onImageReceived(c2, e2)
  noAttached.imageAccept.cb(true)
  local noUi = fixture(function(f)
    f.imageAcceptStarted = true
    f.fail["arkszept.ui"] = true
  end)
  noUi.logic.onImageReceived(c2, e2)
  noUi.imageAccept.cb(true)
end)

test("domkniecie nil sweep i odinstalowania z pelnymi zaleznosciami", function()
  local f = fixture(function(f)
    f.logic.sweepExpired = function() return nil end
  end)
  f.every["ttl-sweep"].cb()
  eq(f.renders, 0)
  f.events["sysUninstallPackage"]("sysUninstallPackage", "arkszept")
  eq(f.resetRuntimeCalls, 1)
  local noUi = fixture(function(f) f.fail["arkszept.ui"] = true end)
  noUi.events["sysUninstallPackage"]("sysUninstallPackage", "arkszept")
  eq(noUi.transportTeardowns, 1)
end)

test("jawne false zaleznosci zamyka krotkie zwarcia", function()
  local noCaps = fixture(function(f) f.values["arkszept.caps"] = false end)
  eq(noCaps.wiring.currentCaps(), 0x12)
  local f = fixture(function(f) f.values["arkszept.timers"] = false end)
  f.wiring.addContact("A")
  local machine = f.machineOptions[#f.machineOptions]
  eq(machine.setTimeoutFn(function() end, 1), nil)
  machine.clearTimeoutFn("K")
  local reassembly = beginIngest(f)
  reassembly.setTimeoutFn(function() end, 1)
  reassembly.clearTimeoutFn("K")
  eq(count(f.every), 0)
end)

test("echo i obraz maja niepasujace istniejace wpisy", function()
  local f = fixture(function(f)
    f.logic.findContactCi = nil
    f.loadContacts = function()
      return { { name = "A", genitive = nil, dative = nil, history = {} } }
    end
  end)
  f.transport.handlers.echo("Inny", "x", "szept")
  yes(f.wiring.find("Inny"))
  local g = fixture(function(f) f.imageAcceptStarted = true end)
  local c = { name = "A", history = { { image = { path = "/inny" } } } }
  local entry = { image = { path = "/x" } }
  g.logic.onImageReceived(c, entry)
  g.imageAccept.cb(true)
  eq(#g.imagesRemoved, 1)
end)

test("martwy adapter sendFrame zostal usuniety strukturalnie", function()
  local file = assert(io.open("src/arkszept/wiring.lua", "rb"))
  local source = file:read("*a")
  file:close()
  no(string.find(source, "local function sendFrame(", 1, true),
    "osierocony sendFrame nadal istnieje")
  no(string.find(source, "sendFrameLines(frame)", 1, true),
    "osierocone wywolanie sendFrameLines nadal istnieje")
end)

return function()
  for _, t in ipairs(tests) do
    local ok, err = pcall(t.fn)
    if not ok then error(t.name .. ": " .. tostring(err), 0) end
    print("PASS wiring-boundaries/" .. t.name)
  end
  print("WIRING BOUNDARIES OK: " .. #tests .. " grup")
end
