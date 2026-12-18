-- F5: integracja produkcyjnego VoS z wiringiem i natywnym hostem.
-- Atrapa zastepuje tylko proces runnera i API Mudleta; vos_io, kontroler,
-- UI, wiring i host sa prawdziwe. Runner: tests/lua/run.lua.

local stub = assert(loadfile("tests/lua/mudlet_stub.lua"))()
stub.install()
_G.arkszept = {}

local audioFake = { calls = {}, runtimes = {}, starts = 0, stops = {} }
package.preload["arkszept.audio.runtime"] = function()
  return { new = function(options)
    local runtime = { state = "new", capabilities = {}, info = nil, error = nil }
    function runtime:start()
      audioFake.starts = audioFake.starts + 1
      self.state = "ready"
      self.info = { path = "/helper/arkszept-audio", version = "f5-integration" }
      self.capabilities = {
        captureApi = true, audioDecode = true, codec2 = true,
        opus = true, diet = true, playback = true, ptt = true, focus = true,
      }
      if options.onStatus then options.onStatus(self.state, self.info, nil) end
      return self.info
    end
    function runtime:supports(name)
      return self.state == "ready" and self.capabilities[name] == true
    end
    function runtime:run(args, runOptions, callback)
      local call = { args = args, options = runOptions, callback = callback,
        runtime = self }
      audioFake.calls[#audioFake.calls + 1] = call
      -- MP-05/3: uchwyt z cancel — adapter moze zabic biezacy run helpera
      -- (np. abort w trakcie odsłuchu); zapisujemy wywolania do asercji.
      local handle = { call = call, cancelled = false, cancelReason = nil }
      function handle:cancel(reason)
        self.cancelled = true
        self.cancelReason = reason
      end
      call.handle = handle
      return handle
    end
    function runtime:stopAll(reason)
      audioFake.stops[#audioFake.stops + 1] = reason
      self.state = "stopped"
      self.info, self.capabilities = nil, {}
      return 1
    end
    audioFake.runtimes[#audioFake.runtimes + 1] = runtime
    return runtime
  end }
end
package.loaded["arkszept.audio.runtime"] = nil

local keyBindings, killedKeys = {}, {}
_G.mudlet = _G.mudlet or {}
_G.mudlet.key = _G.mudlet.key or { F5 = 115 }
-- F4: kontrakt tempKey([modifier], keycode, fn) — suma modyfikatorow
-- z mudlet.keymodifier; wywolanie 2-argumentowe = bez modyfikatora.
_G.mudlet.keymodifier = _G.mudlet.keymodifier or {
  None = 0, Shift = 33554432, Control = 67108864, Alt = 134217728,
}
_G.tempKey = function(a, b, c)
  local modifier, keycode, fn
  if c == nil then modifier, keycode, fn = 0, a, b
  else modifier, keycode, fn = a, b, c end
  local item = { id = #keyBindings + 1, modifier = modifier, key = keycode,
    fn = fn }
  keyBindings[#keyBindings + 1] = item
  return item.id
end
_G.killKey = function(id) killedKeys[#killedKeys + 1] = id end
_G.invokeFileDialog = function() return "" end

os.execute('rm -rf "' .. stub.state().config.home .. '"')

local MODULES = { "version", "base32", "utf8", "caps", "emoji",
  "gmcp_objects", "ios", "storage", "timers", "wire", "vos", "webm",
  "transport", "wav", "vos_io", "vos_controller", "vos_receiver", "logic", "ui",
  "host", "updater", "wiring" }
for _, name in ipairs(MODULES) do
  package.loaded["arkszept." .. name] = nil
  package.preload["arkszept." .. name] = function()
    return assert(loadfile("src/arkszept/" .. name .. ".lua"))()
  end
end
local loaded = {}
for _, name in ipairs(MODULES) do
  local module = require("arkszept." .. name)
  assert(module ~= nil, "modul " .. name .. " zwrocil nil")
  if type(module) == "table" then assert(not module._error,
    "modul " .. name .. ": " .. tostring(module._error)) end
  loaded[name] = module
  _G.arkszept[name] = module
end

local wiring, ui, host, logic = loaded.wiring, loaded.ui, loaded.host, loaded.logic
local wav = loaded.wav
local HOME = stub.state().config.home
local VOS_DIR = HOME .. "/arkszept/vos"
local WIN = "arkszeptPanel"

local function complete(call, data)
  assert(call and call.callback, "brak oczekujacego wywolania helpera")
  call.callback({ ok = true, protocol = 1,
    operation = call.options.operation, data = data }, nil)
end

local function lastCall()
  return audioFake.calls[#audioFake.calls]
end

-- drabinka 1.1.0: uprawniony odbiorca (caps 0x20) wymusza enkod kandydata
-- Opus po zatrzymaniu nagrania lub zdekodowaniu pliku; fixture musi
-- domknac wywolanie helpera, inaczej adapter zostaje w stanie processing
-- i blokuje kolejne operacje. Bajty to POPRAWNY kontener diet (1 pakiet
-- 2 B) — reuse na wysylce wymaga kompletnego bitstreamu (1.2.0).
local function settlePreviewEncode()
  local c = lastCall()
  if c and c.args and c.args[1] == "audio" and c.args[2] == "encode" then
    local diet = VOS_DIR .. "/candidate.diet"
    local f = assert(io.open(diet, "wb")); f:write(string.char(1, 0, 2, 0, 1, 2)); f:close()
    complete(c, { output = diet, outputSha256 = "test" })
  end
end

local function argValue(args, name)
  for i = 1, #args - 1 do if args[i] == name then return args[i + 1] end end
end

local function makeVoiceWav(path, samples)
  local pcm = {}
  for i = 1, samples or 24000 do pcm[i] = 1000 end
  wav.write(path, pcm, 8000)
end

local function startAndConfirmMic()
  local before = #audioFake.calls
  assert(stub.click(WIN .. "/comp/mic"), "klik mikrofonu")
  assert(#audioFake.calls == before + 1, "mikrofon ma jeden record.start")
  local call = lastCall()
  assert(call.args[1] == "record" and call.args[2] == "start")
  complete(call, { session = argValue(call.args, "--session") })
  return call
end

local function stopAndConfirmMic()
  local before = #audioFake.calls
  assert(stub.click(WIN .. "/comp/mic"), "drugi klik mikrofonu")
  assert(#audioFake.calls == before + 1, "mikrofon ma jeden record.stop")
  local call = lastCall()
  local output = VOS_DIR .. "/recorded.wav"
  makeVoiceWav(output)
  complete(call, { output = output, samples = 24000, outputSha256 = "test" })
  settlePreviewEncode()
  return call
end

local function openConversation()
  host.open()
  local c = wiring.addContact("Kazik", "kazika", "kazikowi")
  -- drabinka: bit5 uprawnia do kandydata Opus (i wariantu 6 w planie)
  c.machine.peerCaps = 0x21
  ui.switchTo(c.name, true)
  host.repaint()
end

local function t_wiring_directory_and_binary_read()
  assert(type(wiring.vosIo) == "table", "wiring publikuje prawdziwy vos_io")
  assert(type(wiring.vosController) == "table", "wiring publikuje prawdziwy kontroler")
  assert(wiring.vosDirectory == VOS_DIR, "katalog VoS jest per profil")
  local f = assert(io.open(VOS_DIR .. "/probe", "wb"))
  f:write("ok") f:close()
  os.remove(VOS_DIR .. "/probe")

  openConversation()
  local diet = VOS_DIR .. "/binary.diet"
  wav.write(diet, { 1 }, 8000) -- nadpisany ponizej dowolnymi bajtami
  local out = assert(io.open(diet, "wb"))
  out:write(string.char(0, 255, 1, 2, 3, 4, 128, 0)) out:close()
  wiring.vosController.preview = {
    pcm = { 1000 }, pcmPath = VOS_DIR .. "/unused.wav", durationMs = 1000,
    caption = "", sampleRate = 8000, dietPath = diet,
  }
  local plan = assert(wiring.vosController:plan({
    { name = "Kazik", caps = 0x21 },
  }, "szept"))
  assert(plan.variants[1] and plan.variants[1].codecId == 6,
    "binarny odczyt diet zasila plan Opus")
  wiring.vosController:cancel()
end

local function t_native_mic_preview_and_explicit_actions()
  openConversation()
  local sendCalls = 0
  local sendDone = nil
  local originalSend = logic.sendVosPreview
  logic.sendVosPreview = function(c, controller, names, done)
    sendCalls = sendCalls + 1
    sendDone = done
    assert(c == ui.activeContact and controller == wiring.vosController)
    assert(#names == 1 and names[1] == "Kazik")
    return { ok = true, pending = true }
  end
  local originalRepaint = ui.onRepaint
  assert(type(originalRepaint) == "function", "host podpina prawdziwe przerysowanie")
  local vosRepaints = 0
  ui.onRepaint = function(what)
    if what == "vos" then vosRepaints = vosRepaints + 1 end
    return originalRepaint(what)
  end

  startAndConfirmMic()
  host.repaint()
  assert(ui.viewState().vosRecording == true, "wskaznik nagrywania w viewState")
  local status = stub.echoesOf(WIN .. "/vos/status")
  -- MP-HOST-005: kropka + czas m:ss bez etykiety (norma: www recBar).
  assert(status[#status] and string.match(status[#status], "^● %d+:%d%d$"),
    "natywny wskaznik nagrywania: " .. tostring(status[#status]))
  assert(not string.find(status[#status], "Nagrywanie", 1, true),
    "wskaznik bez dodatkowej etykiety")
  assert(sendCalls == 0, "nagrywanie nie wysyla automatycznie")

  stopAndConfirmMic()
  host.repaint()
  local preview = wiring.vosController.preview
  assert(preview and preview.pcmPath, "stop tworzy obowiazkowy podglad")
  assert(sendCalls == 0, "podglad nadal nie wysyla automatycznie")
  for _, name in ipairs({ "/vos/info", "/vos/caption", "/vos/play",
      "/vos/send", "/vos/cancel" }) do
    assert(stub.state().widgets.byName[WIN .. name], "brak kontrolki " .. name)
  end
  assert(stub.pressCmdLine(WIN .. "/vos/caption", "Probny podpis"))
  assert(preview.caption == "Probny podpis", "caption trafia do tego samego preview")

  local beforePlay = #audioFake.calls
  assert(stub.click(WIN .. "/vos/play"), "klik odsluchu")
  assert(#audioFake.calls == beforePlay + 1, "odsluch uruchamia wariant kodeka")
  -- fala 2: dieta zawsze enkoduje kandydata, wiec odsłuch ma bitstream
  -- gotowy i dekoduje wariant 1:1 (bez kroku encode z PCM jak w Codec2).
  assert(lastCall().args[2] == "decode"
    and argValue(lastCall().args, "--codec") == "opus",
    "odsluch dekoduje dokladny wariant")
  complete(lastCall(), { output = VOS_DIR .. "/preview-play.wav" })
  assert(lastCall().args[2] == "play", "odsluch odtwarza zdekodowany WAV")
  complete(lastCall(), { finished = true })
  assert(sendCalls == 0, "odsluch nie jest akceptacja wysylki")

  assert(stub.click(WIN .. "/vos/send"), "jawna akceptacja VoS")
  assert(sendCalls == 1, "dokladnie jedna swiadoma wysylka")
  assert(type(sendDone) == "function", "wysylka otrzymuje callback zakonczenia")
  local beforeDoneRepaints = vosRepaints
  sendDone({ ok = true })
  assert(vosRepaints == beforeDoneRepaints + 1,
    "zakonczenie wysylki VoS przerysowuje podglad")
  logic.sendVosPreview = originalSend
  ui.onRepaint = originalRepaint

  assert(stub.click(WIN .. "/vos/cancel"), "anulowanie podgladu")
  assert(wiring.vosController.preview == nil, "anulowanie czysci preview")
end

local function t_file_dialog_drop_and_cooldown()
  openConversation()
  local input = VOS_DIR .. "/input.audio"
  makeVoiceWav(input)
  _G.invokeFileDialog = function(file, title)
    assert(file == true and string.find(title, "audio", 1, true))
    return input
  end
  local before = #audioFake.calls
  assert(stub.click(WIN .. "/comp/audio"), "wybor pliku audio")
  assert(#audioFake.calls == before + 1 and lastCall().args[2] == "decode",
    "wybor pliku uruchamia wspolny decode")
  complete(lastCall(), { output = input })
  settlePreviewEncode()
  assert(wiring.vosController.preview
    and wiring.vosController.preview.sourceName == "z pliku: input.audio",
    "podglad pochodzi z wybranego pliku")
  assert(stub.click(WIN .. "/vos/cancel"))

  before = #audioFake.calls
  stub.emitEvent("sysDropEvent", "sysDropEvent", input, "audio", 1, 2, "main")
  assert(#audioFake.calls == before + 1 and lastCall().args[2] == "decode",
    "sysDropEvent uzywa tego samego pipeline")
  -- MP-05/3: output dekodu jest konsumowany przez cykl (RAM-only), wiec
  -- helper drugiego przebiegu materializuje swiecy plik wyjsciowy.
  makeVoiceWav(input)
  complete(lastCall(), { output = input })
  settlePreviewEncode()
  assert(wiring.vosController.preview ~= nil)
  assert(stub.click(WIN .. "/vos/cancel"))

  logic.vosCooldownStart("file")
  host.repaint()
  before = #audioFake.calls
  assert(stub.click(WIN .. "/comp/mic"))
  assert(#audioFake.calls == before, "cooldown blokuje mikrofon przed helperem")
  assert(stub.click(WIN .. "/comp/audio"))
  assert(#audioFake.calls == before, "cooldown blokuje plik przed dialogiem/helperem")
  savePrefs("arkszept.v3.vos.cooldown", nil)
  savePrefs("arkszept.v3.vos.cooldown.src", nil)
end

local function t_ptt_focus_and_teardown()
  openConversation()
  savePrefs("arkszept.voice_ptt", true)
  -- F4/D2: bind z prefow — bez zapisu brak hotkeyu; tu scenariusz PTT
  -- ustawia F5 jawnie, jak uzytkownik po capture.
  savePrefs("arkszept.voice_bind", { code = "F5" })
  host.applyVoiceBind()
  -- MP-04/3: w rejestrze jest też globalny bind Escape (tempKey 27) —
  -- scenariusz F5 filtruje po klawiszu, nie po liczbie wszystkich bindów.
  local f5 = {}
  for _, kb in ipairs(keyBindings) do
    if kb.key == mudlet.key.F5 then f5[#f5 + 1] = kb end
  end
  assert(#f5 == 1 and f5[1].modifier == 0, "jeden natywny bind F5")
  local f5bind = f5[1]
  local before = #audioFake.calls
  f5bind.fn()
  assert(#audioFake.calls == before + 1, "keydown PTT uruchamia nagrywanie")
  complete(lastCall(), { session = argValue(lastCall().args, "--session") })
  f5bind.fn()
  assert(#audioFake.calls == before + 1, "powtorzony keydown jest ignorowany")
  assert(ui.vosPttUp("F5"), "keyup konczy wlasciwy PTT")
  assert(lastCall().args[2] == "stop")
  -- MP-05/3: output stopu materializuje helper cyklu (RAM-only nie zostawia
  -- plikow z poprzednich cykli do ponownego uzycia).
  makeVoiceWav(VOS_DIR .. "/recorded.wav")
  complete(lastCall(), { output = VOS_DIR .. "/recorded.wav", samples = 24000 })
  settlePreviewEncode()
  assert(stub.click(WIN .. "/vos/cancel"))
  assert(ui.vosPttUp("F5") == false, "pozny keyup jest idempotentny")

  -- MP-06/3 G-B: kolejne swiadome wcisniecia rozstrzelone zegarem
  -- (auto-powtorzenia zjadane przez okno debounce 0,6 s)
  stub.advanceClock(1)
  f5bind.fn()
  complete(lastCall(), { session = argValue(lastCall().args, "--session") })
  stub.emitEvent("sysProfileFocusChangeEvent", "sysProfileFocusChangeEvent", false)
  assert(lastCall().args[2] == "stop"
    and argValue(lastCall().args, "--reason") == "blur",
    "utrata fokusu zatrzymuje nagrywanie z powodem blur")
  makeVoiceWav(VOS_DIR .. "/recorded.wav")
  complete(lastCall(), { output = VOS_DIR .. "/recorded.wav", samples = 24000 })
  settlePreviewEncode()
  assert(stub.click(WIN .. "/vos/cancel"))

  stub.advanceClock(1)
  f5bind.fn()
  complete(lastCall(), { session = argValue(lastCall().args, "--session") })
  stub.emitEvent("sysApplicationFocusChangeEvent", "sysApplicationFocusChangeEvent", false)
  assert(lastCall().args[2] == "stop"
    and argValue(lastCall().args, "--reason") == "blur",
    "utrata fokusu aplikacji zatrzymuje nagrywanie z powodem blur")
  makeVoiceWav(VOS_DIR .. "/recorded.wav")
  complete(lastCall(), { output = VOS_DIR .. "/recorded.wav", samples = 24000 })
  settlePreviewEncode()
  assert(stub.click(WIN .. "/vos/cancel"))

  host.teardown()
  assert(#killedKeys == 2 and killedKeys[2] == f5bind.id,
    "teardown zdejmuje natywny binding F5 (poza bindem Escape)")
end

local function t_reload_exit_uninstall_invalidate_late_results()
  openConversation()
  savePrefs("arkszept.voice_ptt", false)
  host.attach()

  startAndConfirmMic()
  local oldController = wiring.vosController
  local oldRunner = wiring.audio
  wiring.bootstrap()
  assert(oldRunner.state == "stopped", "reload zatrzymuje stary runner")
  assert(wiring.vosController ~= oldController, "reload wymienia kontroler")
  assert(oldController.recording == false and oldController.preview == nil,
    "reload uniewaznia stary kontroler")
  assert(ui.viewState().vosRecording == false, "reload czysci wskaznik UI")

  startAndConfirmMic()
  local exitController = wiring.vosController
  local before = #audioFake.calls
  assert(stub.click(WIN .. "/comp/mic"))
  assert(#audioFake.calls == before + 1, "stop przed exit")
  local lateStop = lastCall()
  stub.emitEvent("sysExitEvent")
  assert(exitController.recording == false and exitController.preparing == false,
    "exit czysci stan kontrolera")
  complete(lateStop, { output = VOS_DIR .. "/recorded.wav", samples = 24000 })
  -- MP-05/3: pozny wynik stopu po aborcie jest uniewazniony; gdyby helper
  -- zdazyl utworzyc plik, warstwa io sprzata go sama.
  settlePreviewEncode()
  assert(exitController.preview == nil and ui.viewState().vosPreview == nil,
    "pozny WAV po exit nie odtwarza podgladu")

  wiring.bootstrap()
  openConversation()
  startAndConfirmMic()
  local uninstallController = wiring.vosController
  stub.emitEvent("sysUninstallPackage", "sysUninstallPackage", "arkszept")
  assert(uninstallController.recording == false
    and uninstallController.preview == nil, "uninstall czysci kontroler")
  assert(ui.viewState().vosRecording == false, "uninstall czysci UI")
end

local function t_received_voice_replay_and_ram_lifecycle()
  wiring.bootstrap()
  host.attach()
  openConversation()
  local c = ui.activeContact
  savePrefs("arkszept.voice_autoplay", false)
  c.voiceMuted = true
  local entry = { ts = os.time(), dir = "in", channel = "szept",
    text = "wiadomość głosowa (1,0 s)",
    voice = { codecId = 2, durationMs = 1000, caption = "",
      bitstream = { 1, 2, 3, 4 } } }
  c.history[#c.history + 1] = entry
  host.repaint()
  assert(stub.clickLink(WIN .. "/hist/console", "Odtwórz ponownie"),
    "wpis glosowy ma natywny replay")
  assert(lastCall().args[2] == "decode"
    and argValue(lastCall().args, "--codec") == "c2-1300",
    "replay dekoduje codec 2 mimo mute i autoplay OFF")
  complete(lastCall(), { output = VOS_DIR .. "/incoming.wav" })
  assert(lastCall().args[2] == "play", "replay uruchamia odtwarzanie")
  complete(lastCall(), { status = "completed" })

  wiring.vosReceiver:purgeContact(c.name)
  c.history = {}
  host.repaint()
  assert(entry.voice.bitstream[1] == 1, "bitstream zyje tylko z referencji RAM sesji")
  savePrefs("arkszept.voice_autoplay", nil)
end

-- --- MP-05/3: RAM-only — pliki robocze cyklu nie przetrwają zakończenia ---
local function fileExists(path)
  local f = io.open(path, "rb")
  if f then f:close() return true end
  return false
end

local function t_ramonly_temp_files_discarded()
  openConversation()
  savePrefs("arkszept.voice_ptt", false)

  -- cykl 1: nagranie -> stop -> podglad -> odsłuch -> anuluj
  startAndConfirmMic()
  local recorded = VOS_DIR .. "/recorded.wav"
  stopAndConfirmMic()
  local preview = wiring.vosController.preview
  assert(preview and preview.pcmPath and preview.dietPath,
    "podglad z plikami pcm i diet")
  assert(not fileExists(recorded),
    "output nagrania usuniety po zbudowaniu podgladu (RAM-only)")
  assert(fileExists(preview.pcmPath) and fileExists(preview.dietPath),
    "pliki podgladu istnieja w trakcie zycia podgladu")

  local beforePlay = #audioFake.calls
  assert(stub.click(WIN .. "/vos/play"), "klik odsluchu")
  assert(#audioFake.calls == beforePlay + 1, "odsłuch dekoduje wariant")
  complete(lastCall(), { output = VOS_DIR .. "/preview-play.wav" })
  assert(lastCall().args[2] == "play", "odsłuch odtwarza zdekodowany WAV")
  complete(lastCall(), { finished = true })
  assert(not fileExists(VOS_DIR .. "/preview-play.wav"),
    "zdekodowany plik odsłuchu usuniety po zakończeniu (RAM-only)")

  assert(stub.click(WIN .. "/vos/cancel"), "anulowanie podgladu")
  assert(not fileExists(preview.pcmPath),
    "pcm podgladu usuniety po anulowaniu (RAM-only)")
  assert(not fileExists(preview.dietPath),
    "diet podgladu usuniety po anulowaniu (RAM-only)")

  -- cykl 2: abort w trakcie odsłuchu zabija run helpera
  startAndConfirmMic()
  stopAndConfirmMic()
  local preview2 = wiring.vosController.preview
  assert(preview2 and preview2.dietPath, "drugi podglad z diet")
  beforePlay = #audioFake.calls
  assert(stub.click(WIN .. "/vos/play"), "klik odsluchu (cykl 2)")
  assert(#audioFake.calls == beforePlay + 1, "dekodowanie wariantu (cykl 2)")
  local playDecode = lastCall()
  complete(playDecode, { output = VOS_DIR .. "/preview-play2.wav" })
  local playRun = lastCall()
  assert(playRun.args[2] == "play", "odtwarzanie (cykl 2)")
  assert(stub.click(WIN .. "/vos/cancel"), "anulowanie w trakcie odsłuchu")
  assert(playRun.handle.cancelled,
    "abort w trakcie odsłuchu zabija run helpera (brak zombie)")
  assert(not fileExists(preview2.pcmPath)
    and not fileExists(preview2.dietPath),
    "pliki cyklu 2 usuniete po anulowaniu (RAM-only)")
  assert(not fileExists(VOS_DIR .. "/preview-play2.wav"),
    "zdekodowany plik odsłuchu usuniety po aborcie (RAM-only)")
end

return function()
  t_wiring_directory_and_binary_read()
  t_native_mic_preview_and_explicit_actions()
  t_file_dialog_drop_and_cooldown()
  t_ptt_focus_and_teardown()
  t_reload_exit_uninstall_invalidate_late_results()
  t_received_voice_replay_and_ram_lifecycle()
  t_ramonly_temp_files_discarded()
  print("VOS INTEGRATION OK: 7 grup")
end
