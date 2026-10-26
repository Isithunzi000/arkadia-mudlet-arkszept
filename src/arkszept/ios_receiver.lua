-- ArkSzept Mudlet — odbior IoS niezalezny od qtimageformats.
-- AVIF/WebP/PNG/JPEG -> helper -> kanoniczny PNG w profilu. Dopiero ten PNG
-- trafia do miniatury i overlayu. Przy bledzie zachowujemy oryginalny plik.
local M = {}

function M.new(dependencies)
  local deps = type(dependencies) == "table" and dependencies or {}
  local io = assert(deps.io, "ios_io wymagane")
  local storage = assert(deps.storage, "storage wymagane")
  local receiver = { _generation = 0, _queue = {}, _active = nil }

  local pump

  local function finish(item, ok, err)
    if item.generation ~= receiver._generation or receiver._active ~= item then return end
    receiver._active = nil
    if io.cleanup then io:cleanup() end
    local callbackOk, callbackError = true, nil
    if item.callback then callbackOk, callbackError = pcall(item.callback, ok, err) end
    pump()
    if not callbackOk then error(callbackError) end
  end

  local function fallback(item, decodeError)
    local image = item.entry.image
    image.path = storage.saveImageBytes(item.contact.name, image)
    image.bytes = nil
    image.decodeError = decodeError and decodeError.message or "Dekodowanie nie powiodlo sie"
    finish(item, false, decodeError)
  end

  pump = function()
    if receiver._active or #receiver._queue == 0 then return end
    local item = table.remove(receiver._queue, 1)
    if item.generation ~= receiver._generation then return pump() end
    receiver._active = item
    local image = item.entry.image
    local started, startError = io:decode({ bytes = image.bytes }, function(data, decodeError)
      if item.generation ~= receiver._generation or receiver._active ~= item then return end
      if data and data.output then
        local path = storage.saveImagePreview(item.contact.name, data.output)
        if path then
          image.path = path
          image.previewFormat = 1
          image.width = data.width or image.width
          image.height = data.height or image.height
          image.bytes = nil
          image.decodeError = nil
          finish(item, true, nil)
          return
        end
        decodeError = { code = "WRITE_FAILED", message = "Nie mozna zapisac obrazu w profilu" }
      end
      fallback(item, decodeError)
    end)
    if not started and receiver._active == item then fallback(item, startError) end
    return true
  end

  function receiver:accept(contact, entry, callback)
    local image = entry and entry.image
    if not image or type(image.bytes) ~= "table" then return nil, {
      code = "INVALID_DATA", message = "Brak bajtow odebranego obrazu", retryable = false,
    } end
    self._queue[#self._queue + 1] = {
      contact = contact, entry = entry, callback = callback,
      generation = self._generation,
    }
    if self._active then return true end
    return pump()
  end

  function receiver:cancel(reason)
    self._generation = self._generation + 1
    self._queue, self._active = {}, nil
    if io.cancel then io:cancel(reason or "receiver-cancel") end
    if io.cleanup then io:cleanup() end
    return true
  end

  return receiver
end

return M
