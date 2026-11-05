-- F8.4: scenariusz wysyłki obrazka z natywnego runnera odpalony lokalnie.
-- Test ładuje PRAWDZIWY sendImage z tests/native/runner.lua (tekst źródłowy,
-- chunk z domkniętym środowiskiem) i puszcza go przez produkcyjny kontroler
-- ios_preview z io odtwarzającym kolejność rung-0: onDone(prowizorka) jest
-- wywoływane PRZED onDone(final), a wysyłka z prowizorki jest kontraktowo
-- blokowana (1:1 z ios_state.js). Runner musi pominąć zdarzenie prowizorki;
-- bez tego pada na "brak wyniku IoS" (dowód: run CI 41940042285 initial-006).
package.path = "./src/?.lua;./src/?/init.lua;" .. package.path
local okModule, previewModule = pcall(require, "arkszept.ios_preview")
assert(okModule, "brak kontrolera src/arkszept/ios_preview.lua")

local function eq(a, b, msg)
  assert(a == b, (msg or "rownosc") .. ": " .. tostring(a) .. " ~= " .. tostring(b))
end

-- io odtwarzające dokładną sekwencję drabinki po PNG 24x16:
-- decode(zrodlo) -> encode(rung-0 WebP 480/q30) -> decode(miniatura prowizorki)
--   => onDone(prowizorka)
-- -> encode(final AVIF preset) -> decode(miniatura finalu) => onDone(final)
local function fakeIoSequence()
  local io = { calls = {} }
  function io:decode(options, callback)
    self.calls[#self.calls + 1] = { kind = "decode", input = options.input }
    local n = #self.calls
    if n == 1 then
      callback({ output = "/tmp/f9-decoded.png", width = 24, height = 16 })
    elseif n == 3 then
      callback({ output = "/tmp/f9-prov.webp.preview.png", width = 24, height = 16 })
    else
      callback({ output = "/tmp/f9-final.avif.preview.png", width = 24, height = 16 })
    end
    return true
  end
  function io:encode(options, callback)
    self.calls[#self.calls + 1] = { kind = "encode", format = options.format }
    local bytes = {}
    local size = #self.calls == 2 and 400 or 500
    for i = 1, size do bytes[i] = (i * 7) % 256 end
    local output = #self.calls == 2 and "/tmp/f9-prov.webp" or "/tmp/f9-final.avif"
    callback({ output = output, bytes = bytes, width = 24, height = 16 })
    return true
  end
  function io:cancel(reason) self.cancelled = reason or true; return true end
  function io:cleanup() self.cleaned = (self.cleaned or 0) + 1; return true end
  return io
end

local function driveSendImage()
  local fake = fakeIoSequence()
  local sent = {}
  local contact = { name = "Peer", machine = { peerCaps = 6, session = { active = true } },
    channel = "szept", dative = "peerowi", genitive = "peera", history = {} }
  local controller = previewModule.new({
    io = fake,
    send = function(c, image)
      sent[#sent + 1] = image
      c.history[#c.history + 1] = { dir = "out", image = image, status = "delivered" }
      return { ok = true, entry = { image = image } }
    end,
  })
  local failures = {}
  local env = setmetatable({
    contact = function() return contact end,
    wiring = function() return { iosPreview = controller } end,
    protected = function(id, fn)
      local ok, err = xpcall(fn, debug.traceback)
      if not ok then failures[#failures + 1] = tostring(err) end
    end,
    waitFor = function(id, predicate)
      for _ = 1, 100 do
        if predicate() then return end
      end
      error("waitFor: warunek nie spelniony")
    end,
    log = function() end,
  }, { __index = _G })

  local runnerSrc = assert(io.open("tests/native/runner.lua", "rb")):read("*all")
  local block = assert(runnerSrc:match("(local function sendImage%(id, path%).-\nend)\n"),
    "nie udalo sie wyciagnac sendImage z tests/native/runner.lua")
  local chunk = assert(loadstring(block .. "\nreturn sendImage"))
  setfenv(chunk, env)
  local sendImage = chunk()
  sendImage("native-image", "/tmp/f9-obrazek.png")
  return failures, sent, fake
end

return function()
  local failures, sent, fake = driveSendImage()
  eq(#failures, 0, "runner nie moze miec bledow: " .. table.concat(failures, " | "))
  eq(#sent, 1, "dokladnie jedna wysylka (final, nie prowizorka)")
  eq(fake.calls[2].kind, "encode", "rung-0 przed finalna drabinka")
  eq(fake.calls[4].kind, "encode", "final po prowizorce")
  eq(#sent[1].bytes, 500, "wyslano bajty FINALU, nie prowizorki (400 B)")
  eq(sent[1].format, 3, "format finalu AVIF (3) zgodny z caps odbiorcy")
  print("PASS native-image-phase/runner pomija prowizorki rung-0")
  print("NATIVE IMAGE PHASE OK")
end
