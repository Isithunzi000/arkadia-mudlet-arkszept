-- FALA 6: odbior VoS — autoplay, kolejka, replay i cykl zycia.
package.path = "./src/?.lua;./src/?/init.lua;" .. package.path
local okModule, receiverMod = pcall(require, "arkszept.vos_receiver")
assert(okModule, "brak produkcyjnego odbiorcy src/arkszept/vos_receiver.lua")

local tests = {}
local function test(name, fn) tests[#tests + 1] = { name = name, fn = fn } end
local function eq(a, b, msg)
  assert(a == b, (msg or "rownosc") .. ": " .. tostring(a) .. " ~= " .. tostring(b))
end

local function fixture()
  local f = { calls = {}, cancels = 0, errors = {}, full = {}, autoplay = true, changes = 0 }
  f.io = {}
  function f.io:playReceived(options, callback)
    f.calls[#f.calls + 1] = { options = options, callback = callback }
    return true
  end
  function f.io:cancelPlayback(reason)
    f.cancels = f.cancels + 1
    f.cancelReason = reason
    return true
  end
  f.receiver = receiverMod.new({
    io = f.io,
    loadAutoplay = function() return f.autoplay end,
    onError = function(err) f.errors[#f.errors + 1] = err end,
    onQueueFull = function(c) f.full[#f.full + 1] = c end,
    onChanged = function() f.changes = f.changes + 1 end,
  })
  f.contact = { name = "Alojzy", voiceMuted = false, history = {} }
  function f.entry(id, codec)
    return { dir = "in", text = "głos " .. id,
      voice = { codecId = codec or 0, durationMs = 1000,
        caption = "", bitstream = { id } } }
  end
  return f
end

test("autoplay startuje natychmiast, a mute i master blokują tylko auto", function()
  local f = fixture()
  local e = f.entry(1, 6)
  eq(f.receiver:enqueue(f.contact, e, false), "playing")
  eq(#f.calls, 1); eq(f.calls[1].options.codecId, 6)
  assert(f.changes > 0, "brak sygnalu zmiany")
  eq(f.calls[1].options.bitstream, e.voice.bitstream)

  f.contact.voiceMuted = true
  eq(f.receiver:enqueue(f.contact, f.entry(2), false), "muted")
  f.contact.voiceMuted = false
  f.autoplay = false
  eq(f.receiver:enqueue(f.contact, f.entry(3), false), "autoplay-off")
  eq(#f.calls, 1)

  eq(f.receiver:enqueue(f.contact, e, true), "queued")
  eq(#f.receiver.queue, 1, "manual omija mute, autoplay i cap")
end)

test("cap 4 liczy grający wpis, a pełna kolejka zgłasza pominięcie", function()
  local f = fixture()
  for i = 1, 4 do f.receiver:enqueue(f.contact, f.entry(i), false) end
  eq(#f.calls, 1); eq(#f.receiver.queue, 3)
  eq(f.receiver:enqueue(f.contact, f.entry(5), false), "queue-full")
  eq(#f.full, 1); eq(#f.receiver.queue, 3)
  f.receiver:enqueue(f.contact, f.entry(6), true)
  eq(#f.receiver.queue, 4, "replay omija cap")
end)

test("odtwarzanie jest sekwencyjne, błąd nie blokuje kolejki i nie ma retry", function()
  local f = fixture()
  local a, b = f.entry(1), f.entry(2)
  f.receiver:enqueue(f.contact, a, false)
  f.receiver:enqueue(f.contact, b, false)
  f.calls[1].callback(nil, { code = "DECODE_FAILED", message = "uszkodzony" })
  eq(#f.errors, 1); eq(f.errors[1].code, "DECODE_FAILED")
  eq(#f.calls, 2, "następny wpis startuje po błędzie")
  eq(f.calls[2].options.bitstream, b.voice.bitstream)
  f.calls[2].callback({ status = "completed" }, nil)
  eq(f.receiver.playing, nil); eq(#f.receiver.queue, 0)
end)

test("purge kontaktu przerywa jego odtwarzanie i ignoruje późny callback", function()
  local f = fixture()
  local other = { name = "Baltazar", voiceMuted = false }
  f.receiver:enqueue(f.contact, f.entry(1), false)
  f.receiver:enqueue(f.contact, f.entry(2), false)
  f.receiver:enqueue(other, f.entry(3), false)
  f.receiver:purgeContact("alojzy")
  eq(f.cancels, 1); eq(f.cancelReason, "wipe")
  eq(#f.calls, 2, "po purge startuje wpis innego kontaktu")
  f.calls[1].callback({ status = "completed" }, nil)
  eq(#f.calls, 2, "późny callback nie pompuje drugi raz")
  eq(f.receiver.playing.contact, other)
end)

test("zmiana kontaktu zatrzymuje tylko jego dźwięk, teardown czyści wszystko", function()
  local f = fixture()
  local other = { name = "Baltazar", voiceMuted = false }
  f.receiver:enqueue(f.contact, f.entry(1), false)
  f.receiver:enqueue(other, f.entry(2), false)
  f.receiver:deactivateContact("Alojzy")
  eq(f.cancels, 1); eq(f.cancelReason, "switch")
  eq(f.receiver.playing.contact, other)
  f.receiver:stopAll("teardown")
  eq(f.cancels, 2); eq(f.receiver.playing, nil); eq(#f.receiver.queue, 0)
  f.calls[2].callback({ status = "completed" }, nil)
  eq(f.receiver.playing, nil)
end)

test("ten sam wpis można odtworzyć ręcznie wielokrotnie w bieżącej sesji", function()
  local f = fixture()
  local e = f.entry(1)
  f.receiver:enqueue(f.contact, e, true)
  f.receiver:enqueue(f.contact, e, true)
  f.calls[1].callback({ status = "completed" }, nil)
  eq(#f.calls, 2)
  eq(f.calls[1].options.bitstream, f.calls[2].options.bitstream)
end)

test("niepoprawne argumenty nie uruchamiaja odtwarzania", function()
  local f = fixture()
  eq(f.receiver:enqueue(nil, f.entry(1), false), "invalid")
  eq(f.receiver:enqueue(f.contact, nil, false), "invalid")
  eq(f.receiver:enqueue(f.contact, {}, false), "invalid")
  eq(#f.calls, 0)
end)

test("odmowa startu przekazuje blad lub domyslny komunikat", function()
  local f = fixture()
  f.startError = { code = "LOCAL_FAILURE", message = "lokalny" }
  function f.io:playReceived(options, callback)
    f.calls[#f.calls + 1] = { options = options, callback = callback }
    return false, f.startError
  end
  eq(f.receiver:enqueue(f.contact, f.entry(1), false), "playing")
  eq(#f.errors, 1); eq(f.errors[1].code, "LOCAL_FAILURE")
  f.startError = nil
  eq(f.receiver:enqueue(f.contact, f.entry(2), false), "playing")
  eq(#f.errors, 2); eq(f.errors[2].code, "PLAYBACK_FAILED")
  eq(f.receiver.playing, nil)
end)

test("puste nazwy kontaktow sa porownywane bez bledu", function()
  local f = fixture()
  local contact = { voiceMuted = false }
  eq(f.receiver:enqueue(contact, f.entry(1), false), "playing")
  eq(f.receiver:purgeContact(nil), true)
  eq(f.cancels, 1); eq(f.cancelReason, "wipe")
end)

test("opcjonalne adaptery moga byc nieobecne", function()
  local calls = {}
  local io = {}
  function io:playReceived(options, callback)
    calls[#calls + 1] = { options = options, callback = callback }
    return true
  end
  local receiver = receiverMod.new({ io = io })
  local contact = {}
  local entry = { voice = { codecId = 0, bitstream = { 1 } } }
  eq(receiver:stopAll(), true)
  eq(receiver:purgeContact("nieobecny"), false)
  for _ = 1, 4 do receiver:enqueue(contact, entry, false) end
  eq(receiver:purgeContact("inny"), false)
  eq(receiver:enqueue(contact, entry, false), "queue-full")
  eq(receiver:stopAll(), true)
  eq(receiver.playing, nil); eq(#receiver.queue, 0)
end)

test("brak tabeli zaleznosci nadal wymaga io", function()
  local ok, err = pcall(receiverMod.new)
  eq(ok, false)
  assert(string.find(tostring(err), "vos_io", 1, true))
end)

return function()
  for _, t in ipairs(tests) do t.fn(); print("PASS vos-receiver/" .. t.name) end
  print("VOS RECEIVER OK: " .. #tests .. " grup")
end
