-- Kontroler produkcyjnego nagrania/pliku i obowiazkowego podgladu VoS.
local vos = require("arkszept.vos")
local wav = require("arkszept.wav")
local utf8 = require("arkszept.utf8")

local M = {}
local function failure(code, message) return { code = code, message = message } end

-- =================== F1: brzmienia kanoniczne panelu VoS ===================
-- Sekcja paritetu tekstow 1:1 z katalogiem 332 (dg 4.0.25 / www 1.5.16),
-- znak w znak. Kontroler jest warstwa wewnetrzna (komunikaty ASCII —
-- patrz failure() ponizej); powierzchnie uzytkownika tych brzmien
-- (statusy, tooltipy, placeholder podgladu) dochodza z logika Fal 2-4.
-- Kolejnosc: komunikaty statusu, tooltipy, etykiety podgladu, kody
-- powodow wewnetrznych (www reason), placeholder.
-- ---------------------------------------------------------------------------
local VOS_TEXTS = {
  -- statusy nagrywania/preview (dg index.ts:6402-6790, www logic)
  MIC_DENIED = "Brak dostępu do mikrofonu — sprawdź uprawnienia przeglądarki", -- dg 6402; www 2248
  REC_ERROR = "Błąd nagrywania",                        -- dg 6476; www 2274
  PREVIEW_PLAY_ERROR = "Błąd odtwarzania podglądu",     -- dg 6589; www 2359
  DECODE_UNSUPPORTED = "Format nieobsługiwany — nie da się zdekodować pliku audio", -- dg 6783; www 2518
  NO_AUDIO_ADAPTER = "Głos niedostępny — brak adaptera audio", -- www 2181
  REC_UNAVAILABLE = "Nagrywanie niedostępne",           -- dg 2078; www 4053
  CANCELLED = "Wiadomość głosowa anulowana",            -- dg 6736; www 2305
  TOO_QUIET_FILE = "Za cicho — plik nie zawiera słyszalnego dźwięku", -- dg 6790
  NEEDS_ENCRYPTION = "Wiadomości głosowe wymagają szyfrowania — włącz „Szyfruj szepty”", -- dg 4894; www 2177
  -- wskazniki nagrywania (dg 6438-6439; www 2238-2239)
  REC_TOGGLE = "Nagrywanie… kliknij ponownie 🎤, aby zakończyć (",
  REC_PTT = "Nagrywanie… puść klawisz, aby zakończyć (",
  -- tooltipy i przyciski panelu (dg 6880-6976; www panel)
  CUT_TO = "Nagranie przycięte do",                     -- dg 6880; www 3016
  DISCARD = "Porzuć nagranie",                          -- dg 6976; www 3107
  PREVIEW_TITLE = "Wiadomość głosowa — podgląd",        -- dg 6851
  SEND_TIP = "Wyślij wiadomość głosową do wskazanych odbiorców", -- dg 6965; www 3094
  CAPTION_PLACEHOLDER = "np. atakujemy o świcie",       -- dg 6918; www 3054
  -- etykiety podgladu (dg 6889; www 3024/2235)
  QUALITY_SUFFIX = "s · jakość:",
  MULTI_SUFFIX = "s — wielu odbiorców",
  -- kody powodow wewnetrznych (www logic — runBusy/status)
  REASON_NO_PREVIEW = "brak podglądu",                  -- www 2366
  REASON_REC_ERROR = "błąd nagrywania",                 -- www 2275
  REASON_UNSUPPORTED = "format nieobsługiwany",         -- www 2519
  REASON_CRYPTO_OFF = "szyfrowanie wyłączone",          -- www 2178
}
M.VOS_TEXTS = VOS_TEXTS

local function defaultNextPath(directory)
  local n = 0
  return function()
    n = n + 1
    return directory .. "/preview-" .. tostring(n) .. ".wav"
  end
end

function M.new(dependencies)
  local deps = type(dependencies) == "table" and dependencies or {}
  local audio = assert(deps.io, "io wymagane")
  local directory = deps.directory or "."
  local nextPath = deps.nextPath or defaultNextPath(directory)
  -- MP-05/3: RAM-only — pliki robocze cyklu (output helpera po odczycie,
  -- pcm podglądu, kandydat diety, bity wariantów) istnieją tylko w trakcie
  -- cyklu. Norma www trzyma media wyłącznie w pamięci (vosPreview = {pcm,
  -- diet, ...}); port na helperze z plikami osiąga ten sam efekt: cancel()
  -- sprząta wszystko naraz (1:1 porzucenia vosPreview w normie).
  local removeFile = deps.removeFile or function(path)
    if path then os.remove(path) end
    return true
  end
  -- MP-04/3: processingFile rozróżnia dekodowanie pliku (processFile) od
  -- kończenia nagrania (finishRecording) — oba ustawiają preparing, a stos
  -- Escape w modelu traktuje je odmiennie (abort+status vs dokończenie).
  local controller = { recording = false, preparing = false, preview = nil,
    processingFile = false, starting = false }
  local generation = 0
  -- MP-05/3: rejestr plików roboczych bieżącego cyklu; dedykowane ścieżki
  -- (późny wynik enkodu) sprzątają się w miejscu powstania.
  local tracked = {}
  local function track(path)
    if type(path) == "string" then tracked[#tracked + 1] = path end
  end
  local function discardTracked()
    for i = #tracked, 1, -1 do
      local path = tracked[i]
      tracked[i] = nil
      pcall(removeFile, path)
    end
  end

  local function buildPreview(decoded, mode, sourceName, token, done, diet)
    if token ~= generation then return end
    local ok, result, buildErr = pcall(function()
      local trimmed = vos.trimSilence(decoded.pcm, decoded.sampleRate)
      if trimmed.durationMs < 1 then return nil, failure("SILENCE", "Za cicho — brak slyszalnego dzwieku") end
      -- fala 2 (dieta): cap z planu diety (solo 8720 / duo 6320 / trio
      -- 5140 ms); bez planu sufit v1.8 per tryb. 1:1 z finish/
      -- vosProcessAudioFile (index.ts 4.0.25).
      local capMs = diet and diet.capMs
        or (mode == "multi" and vos.VOICE_HARD_STOP_MS or vos.VOICE_HARD_STOP_SOLO_MS)
      local capped = vos.cutVoiceCap(trimmed.pcm, decoded.sampleRate, mode,
        diet and diet.capMs or nil)
      local pcmPath = nextPath()
      wav.write(pcmPath, capped.pcm, decoded.sampleRate, deps.wavOptions)
      track(pcmPath)
      return {
        pcm = capped.pcm, durationMs = math.min(
          math.floor(#capped.pcm / decoded.sampleRate * 1000 + 0.5), capMs),
        pcmPath = pcmPath, caption = "", sourceName = sourceName,
        cut = capped.cut, cutToMs = capMs, sampleRate = decoded.sampleRate,
      }
    end)
    if not ok then done(nil, failure("PCM_FAILED", tostring(result))); return end
    local preview = result
    if not preview then done(nil, buildErr); return end
    if token ~= generation then return end
    controller.preview = preview
    -- fala 2: z planem diety kandydat Opus idzie ZAWSZE (przed fala próg
    -- ~2,6 s odcinal dluzsze nagrania od Opusa); bez planu stary próg.
    if not diet and preview.durationMs > 2600 then done(preview, nil); return end
    -- Opus jest tylko kandydatem. Awaria kodowania konczy sie drabinka Codec2,
    -- bez ponawiania operacji i bez blokowania podgladu.
    local encOptions = { codecId = 6, input = preview.pcmPath }
    if diet then encOptions.bitrateBps = diet.bitrateBps end
    local started = audio:encode(encOptions,
      function(data)
        if token ~= generation then
          -- MP-05/3: spóźniony wynik enkodu z poprzedniej generacji —
          -- helper zdążył utworzyć plik; RAM-only wymaga jego sprzątnięcia.
          local lateOutput = data and data.output
          if lateOutput then pcall(removeFile, lateOutput) end
          return
        end
        if data and data.output then
          preview.dietPath = data.output
          track(data.output)
        end
        done(preview, nil)
      end)
    if not started and token == generation then done(preview, nil) end
  end

  function controller:startRecording(options, done)
    if self.recording or self.preparing or self.preview then
      return nil, failure("BUSY", "Nagrywanie lub podglad VoS jest aktywny")
    end
    options = type(options) == "table" and options or {}
    -- fala 2: plan diety z ui (bitrate + cap); cap jedzie do helpera jako
    -- twardy stop nagrywania (stopTimer w normie, --max-ms w porcie).
    self.dietPlan = options.dietPlan or nil
    self.processingFile = false
    local audioOptions = {}
    for k, v in pairs(options) do audioOptions[k] = v end
    if self.dietPlan then audioOptions.maxMs = self.dietPlan.capMs end
    generation = generation + 1
    local token = generation
    local startError = nil
    self.recording = true
    self.recordingMode = options.mode or "solo"
    -- MP-05/1: pending start (1:1 vosStarting) — widoczny dla modelu od
    -- wywolania do potwierdzenia przez io; sygnaly PTT/blur/Escape/close
    -- w tym oknie abortuja cicho zamiast domykac nagranie.
    self.starting = true
    local session, err = audio:startRecording(audioOptions, function(_, callbackError)
      self.starting = false
      if token ~= generation then return end
      if not callbackError then return end
      startError = callbackError
      self.recording = false
      self.recordingMode = nil
      self.preparing = false
      self.preview = nil
      if done then done(nil, callbackError) end
    end)
    if not session or startError then
      self.recording = false
      self.recordingMode = nil
      self.starting = false
      return nil, startError or err
    end
    return session
  end

  function controller:finishRecording(reason, done)
    if not self.recording then return nil, failure("NOT_RECORDING", "Nagrywanie nie jest aktywne") end
    if self.starting then
      -- MP-05/1: norma finishVoice na vosStarting — cichy abort pending
      -- startu (PTT release/blur/Escape/close), bez preview i bez
      -- bledu NOT_RECORDING; spozniony sukces startu nie rodzi nagrania.
      self:cancel()
      return nil, failure("ABORTED", "przerwane")
    end
    self.recording = false
    self.preparing = true
    self.processingFile = false
    local mode = self.recordingMode
    generation = generation + 1
    local token = generation
    local finished = false
    local function finish(preview, err)
      if finished or token ~= generation then return end
      finished = true
      self.preparing = false
      if err then self.preview = nil end
      if done then done(preview, err) end
    end
    local started, err = audio:stopRecording(reason, function(data, stopErr)
      if token ~= generation then return end
      if stopErr then finish(nil, stopErr); return end
      local output = data and data.output or nil
      local ok, decoded = pcall(wav.read, output, deps.wavOptions)
      -- MP-05/3: output helpera jest konsumowany przez podgląd — po odczycie
      -- (udanym lub nie) plik znika (RAM-only).
      pcall(removeFile, output)
      if not ok then finish(nil, failure("PCM_FAILED", tostring(decoded))); return end
      buildPreview(decoded, mode, nil, token, finish, self.dietPlan)
    end)
    if not started then finish(nil, err); return nil, err end
    return true
  end

  function controller:processFile(path, mode, done, dietPlan)
    if self.recording or self.preparing or self.preview then
      return nil, failure("BUSY", "Nagrywanie lub podglad VoS jest aktywny")
    end
    self.dietPlan = dietPlan or nil
    self.preparing = true
    self.processingFile = true
    generation = generation + 1
    local token = generation
    local finished = false
    local function finish(preview, err)
      if finished or token ~= generation then return end
      finished = true
      self.preparing = false
      self.processingFile = false
      if err then self.preview = nil end
      if done then done(preview, err) end
    end
    local name = tostring(path):gsub("^.*[/\\]", "")
    local started, err = audio:decodeFile(path, function(data, decodeErr)
      if token ~= generation then return end
      if decodeErr then finish(nil, decodeErr); return end
      local output = data and data.output or nil
      local ok, decoded = pcall(wav.read, output, deps.wavOptions)
      -- MP-05/3: tak jak w finishRecording — output helpera konsumuje
      -- podgląd i nie przetrwa cyklu (RAM-only).
      pcall(removeFile, output)
      if not ok then finish(nil, failure("PCM_FAILED", tostring(decoded))); return end
      buildPreview(decoded, mode == "multi" and "multi" or "solo",
        "z pliku: " .. name, token, finish, self.dietPlan)
    end)
    if not started then finish(nil, err); return nil, err end
    return true
  end

  function controller:setCaption(caption)
    if not self.preview then return nil, failure("NO_PREVIEW", "Brak podgladu VoS") end
    local bytes = utf8.encode(tostring(caption or ""))
    if not bytes then return nil, failure("CAPTION_UTF8", "Nieprawidlowy UTF-8") end
    if #bytes > 100 then
      return nil, failure("CAPTION_TOO_LONG", "Podpis moze miec najwyzej 100 bajtow UTF-8")
    end
    self.preview.caption = tostring(caption or "")
    return true
  end

  function controller:plan(recipients, bearer, initialSkipped)
    if not self.preview then return nil, failure("NO_PREVIEW", "Brak podgladu VoS") end
    local captionBytes = utf8.encode(self.preview.caption or "") or {}
    local count = #(recipients or {})
    local lines = count == 0 and 1 or vos.voiceTierLines(count)
    if count == 1 and bearer == "telepatia" then lines = math.min(lines, 2) end
    local dietBytes
    if self.preview.dietPath then
      local readFile = deps.readFile or (deps.wavOptions and deps.wavOptions.readFile)
      if readFile then
        local ok, bytes = pcall(readFile, self.preview.dietPath)
        if ok and type(bytes) == "string" then dietBytes = #bytes end
      end
    end
    local result = vos.planMulticastVariants({
      durationMs = self.preview.durationMs, captionLen = #captionBytes,
      dietBytes = dietBytes, budgetBytes = require("arkszept.wire").voiceBudgetBytes(lines),
      recipients = recipients or {},
    })
    result.targets = recipients or {}
    result.lines = lines
    result.captionLen = #captionBytes
    if initialSkipped then
      for i = #initialSkipped, 1, -1 do table.insert(result.skipped, 1, initialSkipped[i]) end
    end
    return result
  end

  function controller:encodeVariants(variants, done)
    if not self.preview then return nil, failure("NO_PREVIEW", "Brak podgladu VoS") end
    if #(variants or {}) < 1 or #variants > 2 then
      return nil, failure("TOO_MANY_VARIANTS", "VoS wymaga jednego lub dwoch wariantow")
    end
    local bits, index = {}, 0
    local token = generation
    local finished = false
    local function finish(result, err)
      if finished or token ~= generation then return end
      finished = true
      done(result, err)
    end
    local function advance()
      if finished or token ~= generation then return end
      index = index + 1
      local variant = variants[index]
      if not variant then finish(bits, nil); return end
      if variant.codecId == 6 and self.preview.dietPath then
        bits[6] = { output = self.preview.dietPath }
        advance()
        return
      end
      local called = false
      local started, err = audio:encode({ codecId = variant.codecId,
        input = self.preview.pcmPath }, function(data, encodeErr)
        called = true
        if token ~= generation then return end
        if encodeErr then finish(nil, encodeErr); return end
        bits[variant.codecId] = data
        -- MP-05/3: bity wariantu są czytane do pamięci przy wysyłce;
        -- plik roboczy sprząta cancel() razem z resztą cyklu (RAM-only).
        if data and data.output then track(data.output) end
        advance()
      end)
      if not started and not called then finish(nil, err) end
    end
    advance()
    return true
  end

  function controller:playVariant(codecId, done)
    if not self.preview then return nil, failure("NO_PREVIEW", "Brak podgladu VoS") end
    local token = generation
    return audio:playVariant({ codecId = codecId, pcmPath = self.preview.pcmPath,
      bitstreamPath = codecId == 6 and self.preview.dietPath or nil },
      function(data, err)
        -- MP-05/1: spozniony wynik odsłuchu po cancelu nie wolno
        -- wypuscic do UI (1:1 lateResultsFromPreviousGeneration=ignored).
        if token ~= generation then return end
        if done then done(data, err) end
      end)
  end

  function controller:cancel()
    generation = generation + 1
    self.recording = false
    self.recordingMode = nil
    self.preview = nil
    self.preparing = false
    self.processingFile = false
    self.starting = false
    -- MP-05/3: porzucenie podglądu (1:1 vosPreview=nil w normie) sprząta
    -- wszystkie pliki robocze cyklu — po cancelu zostaje zero plików.
    discardTracked()
    -- MP-05/1: jeden abort obejmuje tez proces helpera (record start/
    -- stop, dekodowanie, enkodowanie) — brak zombie i poznych wynikow.
    -- audio nie moze byc nil (assert w konstruktorze); wyjatek braku
    -- metody abort to galeaz false ponizej, bez niedosiegalnego
    -- short-circuitu.
    if type(audio.abort) == "function" then
      pcall(function() audio:abort("cancel") end)
    end
    return true
  end

  return controller
end

return M
