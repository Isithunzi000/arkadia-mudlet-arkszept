-- ArkSzept Mudlet — swiadomy podglad IoS (F7).
-- Jeden pipeline dla pliku i schowka: decode -> drabinka -> dokladne bajty
-- wire -> sendImage. Zadna ramka nie powstaje przed gotowym preview.
local ios = require("arkszept.ios")

local M = {}

-- =================== F1: brzmienia kanoniczne panelu IoS ===================
-- Sekcja paritetu tekstowego 1:1 z katalogiem 332 (dg 4.0.25 / www
-- 1.5.16), znak w znak. Kontroler jest warstwa wewnetrzna (komunikaty
-- ASCII — failure() ponizej); powierzchnie uzytkownika tych brzmien
-- (statusy, tooltipy, etykiety podgladu) dochodza z logika Fal 3.
-- Kolejnosc: statusy, tooltipy/przyciski, stany podgladu postepowego
-- (ios_state.js), kody powodow wewnetrznych (www reason), etykiety.
-- ---------------------------------------------------------------------------
local IOS_TEXTS = {
  -- statusy kompresji/dekodowania (dg index.ts:7396-7750, www logic)
  COMPRESS_ERROR = "Błąd kompresji obrazu",             -- dg 7464; www 2733
  DECODE_UNSUPPORTED = "Format nieobsługiwany — nie da się zdekodować obrazu", -- dg 7396
  COOLDOWN_WAIT = "Kolejny obraz możesz wysłać po zakończeniu odliczania", -- dg 7750; www 2788
  RETRY_KEEP_LAST = "Nie udało się przetworzyć obrazu. Ostatni dobry podgląd jest zachowany — możesz wybrać obraz ponownie.", -- ios_state.js:27
  RETRY_DROP = "Nie udało się przetworzyć obrazu. Spróbuj wybrać go ponownie.", -- ios_state.js:29
  TOO_LARGE = "Obraz jest za duży — nie mieści się w limicie nawet po kompresji", -- dg 7471; www 2742
  NO_ADAPTER = "Obrazy niedostępne — brak adaptera obrazowego", -- www 2629
  ONE_RECIPIENT = "Obrazy wysyłasz zawsze do jednej osoby — do bieżącego kontaktu", -- dg 7704; www 3683
  SCALE_NO_FIT = "W tej skali obraz nie mieści się w limicie linii", -- dg 7573; www 2741
  -- tooltipy i przyciski panelu (dg index.ts:7611-7720; www panel)
  PREVIEW_ALT = "Obraz — podgląd",                       -- dg 7611; www 3576
  PREVIEW_COMPRESSED = "Podgląd obrazu po kompresji",   -- dg 7631; www 3597
  DISCARD = "Porzuć obraz",                             -- dg 7720; www 3699
  SEND_TIP = "Wyślij obraz do rozmówcy",                -- dg 7710; www 3690
  SEND_GRAY = "Wyślij w skali szarości (mniej linii)",  -- dg 7666; www 3641
  -- stany podgladu postepowego (dg/www ios_state.js)
  FULL_PENDING = "Poczekaj na obraz pełnej jakości",    -- ios_state.js:25
  GRAY_RECALC = "Przeliczam na wersję szarą — to chwilę potrwa…", -- ios_state.js:23
  FAST_PREVIEW = "Szybki podgląd — obraz pełnej jakości jeszcze się przetwarza…", -- ios_state.js:21
  -- kody powodow wewnetrznych (www logic — runBusy/status)
  REASON_NO_FINAL = "brak finalnego podglądu",          -- www 2642
  REASON_COMPRESS = "błąd kompresji",                   -- www 2734
  REASON_FRAME = "błąd ramki",                          -- www 2811
  REASON_TELEPATHY = "na telepatię",                    -- dg 7776; www 2818
  REASON_CAPTION = "podpis za długi",                   -- www 2796
  REASON_SEND = "wysyłka obrazu",                       -- www 2847
  REASON_TOO_LARGE = "za duży obraz",                   -- www 2743
  -- etykiety podgladu (dg/www ios_state.js:151-154, 2819)
  QUALITY_MARK = "· jakość",                            -- ios_state.js:154
  GRAY_MARK = "· skala szarości",                       -- ios_state.js:151
  SHRINK_HINT = "— zmniejsz obraz lub usuń podpis",     -- dg 7776; www 2819
  -- MP-05/5: negatywy limitow i timeoutu 1:1 z iosLimitStatus normy
  -- (logic.js 3102-3111) oraz fallbackami imageProcessFile.
  LIMIT_INPUT_EMPTY = "Plik obrazu jest pusty",           -- ios.js INPUT_EMPTY
  LIMIT_INPUT_TOO_LARGE = "Obraz jest za duży — maksymalny rozmiar pliku to 32 MiB",
  LIMIT_DIMENSIONS = "Obraz ma zbyt duże wymiary — maksymalnie 16 Mpx",
  LIMIT_RUNG_TIMEOUT = "Przetwarzanie obrazu trwało zbyt długo — wybierz mniejszy obraz",
}
M.IOS_TEXTS = IOS_TEXTS

local MULTICAST_NOTE = "IoS jest zawsze 1-do-1; picker multicastu jest ignorowany."

local function failure(code, message)
  return { code = code, message = message, retryable = false }
end

-- MP-05/5 D3: kod TIMEOUT runtime helpera odpowiada IOS_RUNG_TIMEOUT normy
-- (withIosTimeout rzuca jeden kod dla dekodu 15 s i kazdego rungu 30 s).
-- Znane kody limitow dostaja kanoniczne teksty uzytkownika; nieznane
-- zwracaja nil i obowiazuje fallback sciezki (DECODE_UNSUPPORTED albo
-- COMPRESS_ERROR), 1:1 z imageProcessFile normy.
local function iosLimitText(err)
  local code = err and err.code
  if code == "TIMEOUT" then return IOS_TEXTS.LIMIT_RUNG_TIMEOUT end
  if code == "IOS_INPUT_EMPTY" then return IOS_TEXTS.LIMIT_INPUT_EMPTY end
  if code == "IOS_INPUT_TOO_LARGE" then return IOS_TEXTS.LIMIT_INPUT_TOO_LARGE end
  if code == "IOS_DIMENSIONS_TOO_LARGE" or code == "IOS_PIXELS_TOO_LARGE" then
    return IOS_TEXTS.LIMIT_DIMENSIONS
  end
  return nil
end

-- MP-05/5 D1: synchroniczne odmowy wejscia adaptera (DECODE_UNAVAILABLE =
-- brak wsparcia kodekow w helperze, odpowiednik no-adaptera normy).
local function decodeEntryFailure(err)
  local text = iosLimitText(err)
  if text then return failure(err.code, text) end
  if err and err.code == "DECODE_UNAVAILABLE" then
    return failure("DECODE_UNAVAILABLE", IOS_TEXTS.NO_ADAPTER)
  end
  return err
end

local function copyBytes(bytes)
  local out = {}
  for i = 1, #(bytes or {}) do out[i] = bytes[i] end
  return out
end

local function peerCaps(contact)
  return contact and contact.machine and tonumber(contact.machine.peerCaps) or 0
end

local function isTelepathy(contact)
  local channel = contact and (contact.channel or contact.bearer)
  return channel == "telepatia" or channel == "tele"
end

function M.new(dependencies)
  local deps = type(dependencies) == "table" and dependencies or {}
  local io = assert(deps.io, "ios_io wymagane")
  local sendImage = assert(deps.send, "funkcja sendImage wymagana")
  local controller = {
    status = "idle", preview = nil, lastError = nil,
    work = nil, _generation = 0,
    encoding = false,   -- fala 3: drabinka/encode w toku (1:1 ios_state.js)
    grayRecalc = false, -- fala 3: re-enkod szarosci w toku, stary final zostaje
  }

  local function currentLines(work, byteCount)
    local captionBytes = #(work.caption or "")
    local frameBytes = 25 + 8 + captionBytes + byteCount
    return ios.imageLines(frameBytes)
  end

  local function fits(work, byteCount)
    local lines = currentLines(work, byteCount)
    if not ios.imageFits(25 + 8 + #(work.caption or "") + byteCount) then return false end
    if isTelepathy(work.contact) and lines > 2 then return false end
    return true
  end

  -- Fala 3 (1:1 z fail() ios_state.js): porażka drabinki. Prowizorka bez
  -- finalu leci do pustki z RETRY_DROP; przy żywym finalu stary podgląd
  -- zostaje z RETRY_KEEP_LAST (re-enkod szarości / podpis).
  local function finishError(generation, err)
    if generation ~= controller._generation then return end
    controller.encoding = false
    controller.grayRecalc = false
    local done = controller.work and controller.work.onDone
    if controller.preview and controller.preview.provisional then
      controller.preview = nil
      controller.status = "error"
      controller.lastError = failure(err.code or "ENCODE_FAILED", IOS_TEXTS.RETRY_DROP)
      if done then pcall(done, nil, controller.lastError) end
      return
    end
    if controller.preview then
      controller.status = "ready"
      if controller.work and controller.work.grayPrev ~= nil then
        controller.work.gray = controller.work.grayPrev
        controller.work.grayPrev = nil
      end
      if controller.work then controller.work.grayTarget = nil end
      controller.lastError = failure(err.code or "ENCODE_FAILED", IOS_TEXTS.RETRY_KEEP_LAST)
      if done then pcall(done, nil, controller.lastError) end
      return
    end
    controller.status, controller.lastError = "error", err
    if done then pcall(done, nil, err) end
  end

  local runLadder

  local function decoded(generation, data, err)
    if generation ~= controller._generation then return end
    if not data then
      -- MP-05/5 D3: kody limitow (np. TIMEOUT dekodu) dostaja kanoniczny
      -- tekst; kazdy inny blad dekodu = fallback formatu 1:1 z normy.
      local text = iosLimitText(err)
      if text then
        finishError(generation, failure(err.code, text))
      elseif err and err.code then
        finishError(generation, failure(err.code, IOS_TEXTS.DECODE_UNSUPPORTED))
      else
        -- Blad bez kodu przechodzi surowo (1:1 ze starym kontraktem):
        -- finishError decyduje o kodzie i tekscie wg stanu podgladu.
        finishError(generation, err or failure("DECODE_FAILED",
          IOS_TEXTS.DECODE_UNSUPPORTED))
      end
      return
    end
    -- MP-05/5 D2: wymiary zdekodowanego zrodla 1:1 z validateDecodedImage
    -- normy (ios.js): niewazne wymiary = fallback formatu; pojedynczy
    -- wymiar > 16384 albo powierzchnia > 16 Mpx = jeden kanoniczny tekst
    -- (iosLimitStatus normy mapuje DIMENSIONS i PIXELS identycznie).
    local w = tonumber(data.width) or 0
    local h = tonumber(data.height) or 0
    if w < 1 or h < 1 then
      finishError(generation,
        failure("IOS_DIMENSIONS_INVALID", IOS_TEXTS.DECODE_UNSUPPORTED))
      return
    end
    if w > ios.IMAGE_SOURCE_MAX_DIM or h > ios.IMAGE_SOURCE_MAX_DIM then
      finishError(generation,
        failure("IOS_DIMENSIONS_TOO_LARGE", IOS_TEXTS.LIMIT_DIMENSIONS))
      return
    end
    if w * h > ios.IMAGE_SOURCE_MAX_PIXELS then
      finishError(generation,
        failure("IOS_PIXELS_TOO_LARGE", IOS_TEXTS.LIMIT_DIMENSIONS))
      return
    end
    local work = controller.work
    work.decodedPath = data.output
    work.sourceWidth, work.sourceHeight = data.width, data.height
    -- Fala 3 (1:1 z norma index.ts:7401-7430): rung-0 wyłącznie przy
    -- finalnym formacie AVIF — natychmiastowa prowizorka WebP 480/q30,
    -- best-effort (awaria nie blokuje drabinki finalnej).
    if work.format == ios.IMAGE_FORMAT_AVIF then
      local provOk = io:encode({
        input = work.decodedPath, format = ios.IMAGE_FORMAT_WEBP,
        maxDim = 480, quality = 30, gray = work.gray,
      }, function(provData, provErr)
        if generation ~= controller._generation or controller.work ~= work then return end
        if not provData or type(provData.bytes) ~= "table" then
          runLadder(generation); return
        end
        local provLines = ios.imageLines(25 + 8 + #provData.bytes)
        local thumbOk = io:decode({ input = provData.output },
          function(provPreview, provPreviewErr)
            if generation ~= controller._generation or controller.work ~= work then return end
            if not provPreview or not provPreview.output then
              runLadder(generation); return
            end
            local scale = math.min(1, 480 / math.max(work.sourceWidth, work.sourceHeight))
            controller.preview = {
              source = work.source, contact = work.contact,
              decodedPath = work.decodedPath, encodedPath = provData.output,
              previewPath = provPreview.output,
              bytes = provData.bytes, format = ios.IMAGE_FORMAT_WEBP,
              width = math.max(1, math.floor(work.sourceWidth * scale + 0.5)),
              height = math.max(1, math.floor(work.sourceHeight * scale + 0.5)),
              quality = 30, maxDim = 480, gray = work.gray,
              caption = work.caption, captionBytes = #work.caption,
              lines = provLines, etaSeconds = math.max(1, math.ceil(provLines * 0.65)),
              multicastNote = MULTICAST_NOTE,
              provisional = true,
            }
            controller.status = "provisional"
            if work.onDone then pcall(work.onDone, controller.preview, nil) end
            runLadder(generation)
          end)
        if not thumbOk then runLadder(generation) end
      end)
      if not provOk then runLadder(generation) end
      return
    end
    runLadder(generation)
  end

  runLadder = function(generation)
    if generation ~= controller._generation then return end
    local work = controller.work
    if not work or not work.decodedPath then return end
    -- Fala 3: widoczny podgląd (prowizorka albo stary final przy
    -- re-enkodzie) ZOSTAJE na ekranie przez całą drabinkę.
    controller.lastError = nil
    controller.encoding = true
    if not controller.preview then controller.status = "processing" end
    work.presetIndex = 1

    local function attempt()
      if generation ~= controller._generation or controller.work ~= work then return end
      local family = work.format == ios.IMAGE_FORMAT_AVIF and "avif" or "webp"
      local mode = work.gray and "gray" or "color"
      local presets = ios.IOS_PRESETS[family][mode]
      local preset = presets[work.presetIndex]
      if not preset then
        finishError(generation, failure("IMAGE_TOO_LARGE",
          "Obraz nie miesci sie w limicie linii po ostatnim precie"))
        return
      end
      work.presetIndex = work.presetIndex + 1
      local options = {
        input = work.decodedPath, format = work.format,
        maxDim = preset[1], quality = preset[2], gray = work.gray,
      }
      local ok, runError = io:encode(options, function(data, err)
        if generation ~= controller._generation or controller.work ~= work then return end
        if not data or type(data.bytes) ~= "table" then
          -- MP-05/5 D3: timeout rungu = kanoniczny tekst limitu czasu;
          -- kazdy inny blad enkodu = fallback kompresji 1:1 z normy.
          local text = iosLimitText(err)
          if text then
            finishError(generation, failure(err.code, text))
          elseif err and err.code then
            finishError(generation, failure(err.code, IOS_TEXTS.COMPRESS_ERROR))
          else
            -- Blad bez kodu przechodzi surowo (1:1 ze starym kontraktem):
            -- finishError decyduje o kodzie i tekscie wg stanu podgladu.
            finishError(generation, err or failure("ENCODE_FAILED",
              IOS_TEXTS.COMPRESS_ERROR))
          end
          return
        end
        if not fits(work, #data.bytes) then attempt(); return end
        local lines = currentLines(work, #data.bytes)
        local encoded = data
        -- Miniatura i historia pokazuja wynik kompresji, nie oryginalny PNG.
        -- Drugi decode daje tez podglad AVIF/WebP niezalezny od wtyczek Qt.
        local decodeOk, decodeStartError = io:decode({ input = encoded.output }, function(decodedPreview, previewError)
          if generation ~= controller._generation or controller.work ~= work then return end
          if not decodedPreview or not decodedPreview.output then
            local text = iosLimitText(previewError)
            finishError(generation, text and failure(previewError.code, text)
              or previewError or failure("DECODE_FAILED",
                "Nie udalo sie przygotowac podgladu po kompresji"))
            return
          end
          controller.preview = {
            source = work.source, contact = work.contact,
            decodedPath = work.decodedPath, encodedPath = encoded.output,
            previewPath = decodedPreview.output,
            bytes = encoded.bytes, format = work.format,
            width = decodedPreview.width or encoded.width or work.sourceWidth,
            height = decodedPreview.height or encoded.height or work.sourceHeight,
            quality = preset[2], maxDim = preset[1], gray = work.gray,
            caption = work.caption, captionBytes = #work.caption,
            lines = lines, etaSeconds = math.max(1, math.ceil(lines * 0.65)),
            multicastNote = MULTICAST_NOTE,
          }
          controller.encoding = false
          controller.grayRecalc = false
          if work.grayTarget ~= nil then
            if type(deps.saveGray) == "function" then deps.saveGray(work.gray) end
            work.grayTarget = nil
            work.grayPrev = nil
          end
          controller.status, controller.lastError = "ready", nil
          if work.onDone then pcall(work.onDone, controller.preview, nil) end
        end)
        if not decodeOk then finishError(generation, decodeStartError) end
      end)
      if not ok then finishError(generation, runError) end
    end

    attempt()
  end

  local function start(contact, source, starter)
    if controller.status ~= "idle" then controller:cancel("replace") end
    controller._generation = controller._generation + 1
    local generation = controller._generation
    controller.status, controller.lastError, controller.preview = "processing", nil, nil
    controller.encoding, controller.grayRecalc = true, false
    controller.work = {
      contact = contact, source = source, caption = "",
      gray = type(deps.loadGray) == "function" and deps.loadGray() == true or false,
      format = math.floor(peerCaps(contact) / 4) % 2 == 1
        and ios.IMAGE_FORMAT_AVIF or ios.IMAGE_FORMAT_WEBP,
    }
    starter(generation)
    if controller.status == "error" then return nil, controller.lastError end
    return true
  end

  function controller:startFile(contact, path, callback)
    if type(path) ~= "string" or path == "" then
      return nil, failure("INVALID_DATA", "Nie wybrano pliku obrazu")
    end
    return start(contact, "file", function(generation)
      controller.work.onDone = callback
      local ok, err = io:decode({ input = path }, function(data, decodeError)
        decoded(generation, data, decodeError)
      end)
      if not ok then finishError(generation, decodeEntryFailure(err)) end
    end)
  end

  function controller:startClipboard(contact, callback)
    return start(contact, "clipboard", function(generation)
      controller.work.onDone = callback
      local ok, err = io:clipboard(function(data, clipboardError)
        if generation ~= controller._generation then return end
        if not data or not data.output then
          finishError(generation, clipboardError or failure("CLIPBOARD_EMPTY",
            "Schowek nie zawiera obrazu"))
          return
        end
        local decodeOk, decodeError = io:decode({ input = data.output }, function(decodedData, err)
          decoded(generation, decodedData, err)
        end)
        if not decodeOk then finishError(generation, decodeEntryFailure(decodeError)) end
      end)
      if not ok then finishError(generation, err) end
    end)
  end

  function controller:setCaption(caption, callback)
    local work, preview = self.work, self.preview
    -- Fala 3: podpis dozwolony też na prowizorce (norma B6 — użytkownik
    -- wpisuje podpis na prowizorce, final go przejmuje).
    if not work or (self.status ~= "ready" and self.status ~= "provisional")
        or not preview then
      return nil, failure("NOT_READY", "Podglad obrazu nie jest gotowy")
    end
    caption = tostring(caption or "")
    if #caption > ios.IMAGE_CAPTION_MAX_BYTES then
      return nil, failure("CAPTION_TOO_LONG", "Podpis obrazu przekracza 100 bajtow UTF-8")
    end
    work.caption, work.onDone = caption, callback
    preview.caption, preview.captionBytes = caption, #caption
    preview.lines = currentLines(work, #preview.bytes)
    preview.etaSeconds = math.max(1, math.ceil(preview.lines * 0.65))
    if self.status == "provisional" then
      -- Budżet waliduje finalna drabinka; prowizorka tylko przelicza etykietę.
      if callback then callback(preview, nil) end
      return true
    end
    if fits(work, #preview.bytes) then
      if callback then callback(preview, nil) end
      return true
    end
    local generation = self._generation
    runLadder(generation)
    if self.status == "error" then return nil, self.lastError end
    return true
  end

  function controller:setGray(gray, callback)
    local work = self.work
    if not work or not work.decodedPath then
      return nil, failure("NOT_READY", "Brak zdekodowanego obrazu")
    end
    gray = gray == true
    -- Fala 3 (1:1 z beginGrayRecalc ios_state.js): ten sam cel w toku =
    -- no-op maszyny (B5 — restart osieracałby bieżący enkod na wolnym
    -- silniku); spokojny final bez zmiany = no-op.
    if self.grayRecalc and work.grayTarget == gray then return true end
    if work.gray == gray and self.status == "ready" and not self.grayRecalc then
      return true
    end
    work.grayPrev = work.gray
    work.grayTarget = gray
    work.gray = gray
    work.onDone = callback
    self.grayRecalc = true
    -- Nowa generacja: ewentualny w locie enkod z poprzedniej fazy
    -- zostaje sierotą i nie opublikuje się ponad stary final.
    self._generation = self._generation + 1
    runLadder(self._generation)
    if self.status == "error" then return nil, self.lastError end
    return true
  end

  function controller:setRecipient(contact, callback)
    local work = self.work
    if not work or not work.decodedPath then
      return nil, failure("NOT_READY", "Brak zdekodowanego obrazu")
    end
    work.contact, work.onDone = contact, callback
    work.format = math.floor(peerCaps(contact) / 4) % 2 == 1
      and ios.IMAGE_FORMAT_AVIF or ios.IMAGE_FORMAT_WEBP
    runLadder(self._generation)
    if self.status == "error" then return nil, self.lastError end
    return true
  end

  function controller:send()
    local p = self.preview
    -- Fala 3 (1:1 z index.ts:7739): wysyłka tylko ze spokojnego GOTOWY;
    -- z prowizorki lub w trakcie przeliczania — kontraktowa notka.
    if self.status ~= "ready" or self.encoding or not p then
      if self.status == "provisional" or self.encoding then
        return nil, failure("NOT_READY", IOS_TEXTS.FULL_PENDING)
      end
      return nil, failure("NOT_READY", "Podglad obrazu nie jest gotowy")
    end
    return sendImage(p.contact, {
      format = p.format, width = p.width, height = p.height,
      caption = p.caption, bytes = copyBytes(p.bytes),
      previewPath = p.previewPath, gray = p.gray,
      quality = p.quality, maxDim = p.maxDim,
    })
  end

  function controller:finishSend()
    -- PNG zostal juz skopiowany do historii przez adapter wysylki.
    -- Usuwamy wszystkie robocze bajty i zamykamy swiadomy podglad.
    io:cleanup()
    self._generation = self._generation + 1
    self.work, self.preview, self.lastError = nil, nil, nil
    self.status = "idle"
    self.encoding, self.grayRecalc = false, false
    return true
  end

  function controller:cancel(reason)
    self._generation = self._generation + 1
    io:cancel(reason or "preview-cancel")
    io:cleanup()
    self.work, self.preview, self.lastError = nil, nil, nil
    self.status = "idle"
    self.encoding, self.grayRecalc = false, false
    return true
  end

  -- Fala 3 (1:1 z snapshot() ios_state.js): zamrożona migawka wyłącznie
  -- ze spokojnego GOTOWY; mutacja kopii nie rusza stanu kontrolera.
  function controller:snapshot()
    local p = self.preview
    if self.status ~= "ready" or self.encoding or not p then return nil end
    local copy = {}
    for k, v in pairs(p) do copy[k] = v end
    copy.bytes = copyBytes(p.bytes)
    return copy
  end

  return controller
end

return M
