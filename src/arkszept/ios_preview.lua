-- ArkSzept Mudlet — swiadomy podglad IoS (F7).
-- Jeden pipeline dla pliku i schowka: decode -> drabinka -> dokladne bajty
-- wire -> sendImage. Zadna ramka nie powstaje przed gotowym preview.
local ios = require("arkszept.ios")

local M = {}

local MULTICAST_NOTE = "IoS jest zawsze 1-do-1; picker multicastu jest ignorowany."

local function failure(code, message)
  return { code = code, message = message, retryable = false }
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

  local function finishError(generation, err)
    if generation ~= controller._generation then return end
    controller.status, controller.lastError = "error", err
    controller.preview = nil
    local done = controller.work and controller.work.onDone
    if done then pcall(done, nil, err) end
  end

  local runLadder

  local function decoded(generation, data, err)
    if generation ~= controller._generation then return end
    if not data then
      finishError(generation, err or failure("DECODE_FAILED", "Nie udalo sie zdekodowac obrazu"))
      return
    end
    local work = controller.work
    work.decodedPath = data.output
    work.sourceWidth, work.sourceHeight = data.width, data.height
    runLadder(generation)
  end

  runLadder = function(generation)
    if generation ~= controller._generation then return end
    local work = controller.work
    if not work or not work.decodedPath then return end
    controller.status, controller.lastError, controller.preview = "processing", nil, nil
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
          finishError(generation, err or failure("ENCODE_FAILED", "Nie udalo sie zakodowac obrazu"))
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
            finishError(generation, previewError or failure("DECODE_FAILED",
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
      if not ok then finishError(generation, err) end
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
        if not decodeOk then finishError(generation, decodeError) end
      end)
      if not ok then finishError(generation, err) end
    end)
  end

  function controller:setCaption(caption, callback)
    local work, preview = self.work, self.preview
    if not work or self.status ~= "ready" or not preview then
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
    if work.gray == gray and self.status == "ready" then return true end
    work.gray, work.onDone = gray, callback
    if type(deps.saveGray) == "function" then deps.saveGray(gray) end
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
    if self.status ~= "ready" or not p then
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
    return true
  end

  function controller:cancel(reason)
    self._generation = self._generation + 1
    io:cancel(reason or "preview-cancel")
    io:cleanup()
    self.work, self.preview, self.lastError = nil, nil, nil
    self.status = "idle"
    return true
  end

  function controller:snapshot()
    return self.preview
  end

  return controller
end

return M
