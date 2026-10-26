-- ArkSzept Mudlet — odbior VoS: RAM-only, autoplay, kolejka i replay.
-- Bitstreamy naleza do wpisow historii; ten modul trzyma wylacznie referencje.
local M = {}

local QUEUE_CAP = 4

local function sameName(a, b)
  return string.lower(tostring(a or "")) == string.lower(tostring(b or ""))
end

function M.new(dependencies)
  local deps = type(dependencies) == "table" and dependencies or {}
  local audio = assert(deps.io, "vos_io wymagany")
  local receiver = { queue = {}, playing = nil }
  local generation = 0

  local function changed()
    if type(deps.onChanged) == "function" then pcall(deps.onChanged) end
  end

  local pump
  local function finish(item, data, err)
    if receiver.playing ~= item or item.generation ~= generation then return end
    receiver.playing = nil
    if err and type(deps.onError) == "function" then pcall(deps.onError, err) end
    changed()
    pump()
  end

  pump = function()
    if receiver.playing then return end
    local item = table.remove(receiver.queue, 1)
    if not item then changed(); return end
    generation = generation + 1
    item.generation = generation
    receiver.playing = item
    changed()
    local started, startErr = audio:playReceived({
      codecId = item.entry.voice.codecId,
      bitstream = item.entry.voice.bitstream,
    }, function(data, err) finish(item, data, err) end)
    if not started then
      finish(item, nil, startErr or {
        code = "PLAYBACK_FAILED", message = "Błąd odtwarzania wiadomości głosowej",
      })
    end
  end

  function receiver:enqueue(contact, entry, manual)
    if not contact or not entry or not entry.voice then return "invalid" end
    if not manual then
      if contact.voiceMuted then return "muted" end
      if type(deps.loadAutoplay) == "function" and not deps.loadAutoplay() then
        return "autoplay-off"
      end
      if #self.queue + (self.playing and 1 or 0) >= QUEUE_CAP then
        if type(deps.onQueueFull) == "function" then pcall(deps.onQueueFull, contact) end
        return "queue-full"
      end
    end
    self.queue[#self.queue + 1] = { contact = contact, entry = entry }
    local wasIdle = self.playing == nil
    pump()
    return wasIdle and "playing" or "queued"
  end

  local function cancelActive(reason)
    local item = receiver.playing
    if not item then return false end
    generation = generation + 1
    receiver.playing = nil
    if type(audio.cancelPlayback) == "function" then
      pcall(audio.cancelPlayback, audio, reason)
    end
    changed()
    return true
  end

  local function purge(name, reason)
    for i = #receiver.queue, 1, -1 do
      if sameName(receiver.queue[i].contact.name, name) then table.remove(receiver.queue, i) end
    end
    local active = receiver.playing
    local cancelled = active and sameName(active.contact.name, name)
      and cancelActive(reason) or false
    if cancelled then pump() else changed() end
    return cancelled
  end

  function receiver:purgeContact(name)
    return purge(name, "wipe")
  end

  function receiver:deactivateContact(name)
    return purge(name, "switch")
  end

  function receiver:stopAll(reason)
    receiver.queue = {}
    cancelActive(reason or "teardown")
    changed()
    return true
  end

  return receiver
end

return M
