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

  -- Najlepszy (najwyzszy) rung Opus, w ktorym nagranie o zadanej dlugosci
  -- miesci sie w budzecie; nil = za dlugie na kazdy rung Opus (wysylka
  -- zejdzie lancuchem na Codec2). 1:1 z bestOpusRung / bestFileOpusRung
  -- (arkszept_logic.js www@49ce0962).
  local function bestOpusRung(rungs, budgetBytes, durationMs)
    for _, bps in ipairs(rungs) do
      if vos.opusDietBytes(bps, durationMs) <= budgetBytes then return bps end
    end
    return nil
  end

  -- Indeks rungu o zadanym bps; 0 = brak (pusta drabinka albo rung
  -- spoza listy — helper zawsze zwraca poprawny indeks albo 0).
  local function rungIndex(rungs, rungBps)
    for i, bps in ipairs(rungs) do
      if bps == rungBps then return i end
    end
    return 0
  end

  local function buildPreview(decoded, mode, sourceName, token, done, plan)
    if token ~= generation then return end
    local ok, result, buildErr = pcall(function()
      local trimmed = vos.trimSilence(decoded.pcm, decoded.sampleRate)
      if trimmed.durationMs < 1 then return nil, failure("SILENCE", "Za cicho — brak slyszalnego dzwieku") end
      -- drabinka 1.1.0: cap nagrania = min(twardy stop trybu, cap
      -- najgorszego rungu dla budzetu linii); bez planu sufit v1.8 per
      -- tryb. 1:1 z finishVosRecording / vosProcessAudioFile
      -- (index.ts dg 4.6.0, arkszept_logic.js www 1.11.0).
      local capMs = plan and plan.capMs
        or (mode == "multi" and vos.VOICE_HARD_STOP_MS or vos.VOICE_HARD_STOP_SOLO_MS)
      local capped = vos.cutVoiceCap(trimmed.pcm, decoded.sampleRate, mode,
        plan and plan.capMs or nil)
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
    -- drabinka 1.1.0: rung Opus wybierany analitycznie PO trimie —
    -- best-fit dla faktycznej dlugosci w budzecie linii; enkodowanie
    -- tylko gdy uprawniony odbiorca ma caps 0x20 (bez 0x20 Opus i tak
    -- nie przeszedlby pickera). Pliki: wylacznie rungi plikowe [24k, 12k].
    -- Brak rungu = podglad bez kandydata; wysylka zejdzie lancuchem C2.
    if not plan or not plan.opusEligible or not plan.budgetBytes then
      done(preview, nil); return
    end
    local rungs = preview.sourceName and vos.VOICE_OPUS_FILE_RUNGS
      or vos.VOICE_OPUS_RUNGS
    local rungBps = bestOpusRung(rungs, plan.budgetBytes, preview.durationMs)
    if not rungBps then done(preview, nil); return end
    -- Opus jest tylko kandydatem. drabinka 1.2.0: awaria enkodera rungu
    -- = zejscie o schodek w rungach Opus; diete daje pierwszy rung, ktory
    -- sie uda; 3200/2400 dobiera wysylka lancuchem.
    -- Guard tokenu na wejsciu tryRung był martwy: wszystkie sciezki
    -- wywolujace (start z buildPreview, zejscie po schodku z callbacku
    -- i odmowa startu) weryfikuja generacje wczesniej, synchronicznie.
    local startIdx = rungIndex(rungs, rungBps)
    local function tryRung(idx)
      if idx > #rungs then done(preview, nil); return end
      local started = audio:encode(
        { codecId = 6, input = preview.pcmPath, bitrateBps = rungs[idx] },
        function(data, encodeErr)
          if token ~= generation then
            -- MP-05/3: spóźniony wynik enkodu z poprzedniej generacji —
            -- helper zdążył utworzyć plik; RAM-only wymaga sprzątnięcia.
            local lateOutput = data and data.output
            if lateOutput then pcall(removeFile, lateOutput) end
            return
          end
          if not encodeErr and data and data.output then
            preview.dietPath = data.output
            track(data.output)
            done(preview, nil)
          else
            tryRung(idx + 1)
          end
        end)
      if not started and token == generation then
        -- odmowa startu enkodera rungu = zejscie o schodek (1:1 catch)
        tryRung(idx + 1)
      end
    end
    tryRung(startIdx)
  end

  function controller:startRecording(options, done)
    if self.recording or self.preparing or self.preview then
      return nil, failure("BUSY", "Nagrywanie lub podglad VoS jest aktywny")
    end
    options = type(options) == "table" and options or {}
    -- drabinka 1.1.0: plan drabinki z ui (cap + budzet + uprawnienie
    -- Opus); cap jedzie do helpera jako twardy stop nagrywania
    -- (stopTimer w normie, --max-ms w porcie).
    self.ladderPlan = options.ladderPlan or nil
    self.processingFile = false
    local audioOptions = {}
    for k, v in pairs(options) do audioOptions[k] = v end
    if self.ladderPlan then audioOptions.maxMs = self.ladderPlan.capMs end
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
      buildPreview(decoded, mode, nil, token, finish, self.ladderPlan)
    end)
    if not started then finish(nil, err); return nil, err end
    return true
  end

  function controller:processFile(path, mode, done, ladderPlan)
    if self.recording or self.preparing or self.preview then
      return nil, failure("BUSY", "Nagrywanie lub podglad VoS jest aktywny")
    end
    self.ladderPlan = ladderPlan or nil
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
        "z pliku: " .. name, token, finish, self.ladderPlan)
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
    -- drabinka 1.2.0: plan liczy warianty analitycznie z dlugosci —
    -- bez dietBytes z probnego enkodu (1:1 z vosPreviewPlan www 1.11.0).
    self._planLines = lines
    self._planCaptionLen = #captionBytes
    local result = vos.planMulticastVariants({
      durationMs = self.preview.durationMs, captionLen = #captionBytes,
      budgetBytes = require("arkszept.wire").voiceBudgetBytes(lines),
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

  -- drabinka 1.2.0: lancuch bezpieczenstwa enkodera na wysylce —
  -- rungChain daje rungi od best-fit do podlogi (mikrofon 2400 / plik
  -- 3200); enkod probuje po kolei, pierwszy sukces wygrywa; wyczerpany
  -- lancuch = odmowa calej wysylki. Rung faktycznie zakodowany decyduje
  -- o codecId nog (grupa Opus moze spasc na C2 3200 — dedupe po codecId
  -- daje jeden enkod na obie grupy). 1:1 z sendVosPreview
  -- (arkszept_logic.js www@49ce0962 / index.ts dg 4.6.0).
  function controller:encodeVariants(variants, done)
    if not self.preview then return nil, failure("NO_PREVIEW", "Brak podgladu VoS") end
    if #(variants or {}) < 1 or #variants > 2 then
      return nil, failure("TOO_MANY_VARIANTS", "VoS wymaga jednego lub dwoch wariantow")
    end
    local preview = self.preview
    local bits, variantCodecs = {}, {}
    local captionLen = self._planCaptionLen or 0
    local lines = self._planLines or 1
    local fitBudget = require("arkszept.wire").voiceBudgetBytes(lines) - captionLen
    local readFile = deps.readFile
      or (deps.wavOptions and deps.wavOptions.readFile)
    local vi = 0
    local token = generation
    local finished = false
    local function finish(result, err)
      if finished or token ~= generation then return end
      finished = true
      done(result, err, variantCodecs)
    end
    local advanceVariant
    local function bytesOf(path)
      if type(path) ~= "string" or not readFile then return nil end
      local okR, content = pcall(readFile, path)
      if not okR or type(content) ~= "string" then return nil end
      return content
    end
    local function toBytes(content)
      local t = {}
      for i = 1, #content do t[i] = content:byte(i) end
      return t
    end
    -- walidacja 1:1 z voiceBitstreamComplete: kompletny kontener/ramki
    local function complete(codecId, content)
      return vos.voiceBitstreamComplete(codecId, toBytes(content))
    end
    local function advanceRung(chain, ri, encodeError)
      if finished or token ~= generation then return end
      ri = ri + 1
      local rung = chain[ri]
      if not rung then
        -- wyczerpany lancuch: awaria enkodera = blad przetwarzania;
        -- brak awarii = nagranie za krotkie lub niekompletne (1:1 normy)
        if encodeError then
          finish(nil, failure("ENCODE_FAILED", "Nie udalo sie zakodowac audio"))
        else
          finish(nil, failure("SHORT_OR_INCOMPLETE",
            "Nagranie jest za krotkie lub niekompletne — sprobuj ponownie"))
        end
        return
      end
      -- PCM ponizej minimum rungu = zejscie o schodek, nie abort
      local pcmLen = type(preview.pcm) == "table" and #preview.pcm or math.huge
      if pcmLen < vos.voiceMinimumSamples(preview.sampleRate, rung.codecId) then
        return advanceRung(chain, ri, encodeError)
      end
      -- dedupe po codecId: rung juz zakodowany = reuse bez enkodu
      if bits[rung.codecId] then
        variantCodecs[vi] = rung.codecId
        return advanceVariant()
      end
      if rung.codecId == 6 then
        -- dieta z podgladu, ktora pasuje do budzetu = bez redundowanego
        -- re-enkodu (1:1 reuse w normie)
        local dietContent = preview.dietPath and bytesOf(preview.dietPath)
        if dietContent and #dietContent <= fitBudget and complete(6, dietContent) then
          bits[6] = { output = preview.dietPath, bytes = toBytes(dietContent) }
          variantCodecs[vi] = 6
          return advanceVariant()
        end
      end
      local options
      if rung.codecId == 6 then
        options = { codecId = 6, input = preview.pcmPath, bitrateBps = rung.bps }
      else
        options = { codecId = rung.codecId, input = preview.pcmPath }
      end
      local called = false
      local started, startErr = audio:encode(options, function(data, encodeErr)
        called = true
        if token ~= generation then
          -- MP-05/3: spozniony wynik enkodu po aborcie — plik helpera
          -- musi zniknac (RAM-only)
          local lateOutput = data and data.output
          if lateOutput then pcall(removeFile, lateOutput) end
          return
        end
        if encodeErr then
          -- awaria enkodera rungu = zejscie o schodek (16.5 1.2.0)
          return advanceRung(chain, ri, true)
        end
        local out = data and data.output
        local content = bytesOf(out)
        if not content or not complete(rung.codecId, content) then
          -- niekompletny bitstream = zejscie o schodek bez flagi awarii
          return advanceRung(chain, ri, encodeError)
        end
        bits[rung.codecId] = { output = out, bytes = toBytes(content) }
        -- MP-05/3: bity wariantu są czytane do pamięci przy wysyłce;
        -- plik roboczy sprząta cancel() razem z resztą cyklu (RAM-only).
        track(out)
        variantCodecs[vi] = rung.codecId
        advanceVariant()
      end)
      if not started and not called and token == generation then
        -- odmowa startu enkodera = awaria rungu (zejscie o schodek; 1:1
        -- catch w normie — startErr adaptera nie wyplywa do modelu)
        return advanceRung(chain, ri, true)
      end
    end
    advanceVariant = function()
      if finished or token ~= generation then return end
      vi = vi + 1
      local v = variants[vi]
      if not v then finish(bits, nil); return end
      local chain = vos.rungChain(fitBudget, preview.durationMs or 0,
        v.codecId == 6 and 0x20 or 0, 1)
      if #chain == 0 then
        finish(nil, failure("SHORT_OR_INCOMPLETE",
          "Nagranie jest za krotkie lub niekompletne — sprobuj ponownie"))
        return
      end
      advanceRung(chain, 0, false)
    end
    advanceVariant()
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
