-- F7: jeden pipeline plik/schowek, drabinka, gray i preview dokladnych bajtow wire.
package.path = "./src/?.lua;./src/?/init.lua;" .. package.path
local okModule, previewModule = pcall(require, "arkszept.ios_preview")
assert(okModule, "brak kontrolera src/arkszept/ios_preview.lua")

local tests = {}
local function test(name, fn) tests[#tests + 1] = { name = name, fn = fn } end
local function eq(a, b, msg)
  assert(a == b, (msg or "rownosc") .. ": " .. tostring(a) .. " ~= " .. tostring(b))
end
local function bytesEq(a, b)
  eq(#a, #b, "dlugosc bajtow")
  for i = 1, #a do eq(a[i], b[i], "bajt " .. i) end
end
local function contact(caps, channel)
  return { name = "Peer", machine = { peerCaps = caps or 6,
    session = { active = true } }, channel = channel or "szept",
    dative = "peerowi", genitive = "peera", history = {} }
end

local function fakeIo(sizes)
  local io = { calls = {}, decodes = 0, sourceDecodes = 0, encodes = 0, cancelled = nil, state = "idle" }
  function io:decode(options, callback)
    self.decodes = self.decodes + 1
    self.calls[#self.calls + 1] = { kind = "decode", options = options }
    if options.input and string.find(options.input, "/tmp/ios-wire-", 1, true) then
      local wire = self.lastWire
      callback({ output = options.input .. "-preview.png", width = wire.width, height = wire.height })
    else
      self.sourceDecodes = self.sourceDecodes + 1
      callback({ output = "/tmp/ios-original-decoded.png", width = 1200, height = 800 })
    end
    return true
  end
  function io:encode(options, callback)
    self.encodes = self.encodes + 1
    local index = self.encodes
    self.calls[#self.calls + 1] = { kind = "encode", options = options }
    local n = sizes[index] or sizes[#sizes] or 1000
    local bytes = {}
    for i = 1, n do bytes[i] = (index + i) % 256 end
    self.lastWire = { output = "/tmp/ios-wire-" .. index, bytes = bytes,
      width = math.min(1200, options.maxDim), height = math.min(800, options.maxDim),
      quality = options.quality, maxDim = options.maxDim }
    callback(self.lastWire)
    return true
  end
  function io:clipboard(callback)
    self.calls[#self.calls + 1] = { kind = "clipboard" }
    callback({ output = "/tmp/clipboard.png" })
    return true
  end
  function io:cancel(reason) self.cancelled = reason or true; self.state = "idle"; return true end
  function io:cleanup() self.cleaned = (self.cleaned or 0) + 1; return true end
  return io
end

local function fixture(sizes, sent)
  local io = fakeIo(sizes or { 1000 })
  local controller = previewModule.new({ io = io,
    send = function(c, image)
      sent[#sent + 1] = { contact = c, image = image }
      return { ok = true, entry = { image = image } }
    end,
  })
  return controller, io
end

test("plik PNG/JPEG nie idzie as-is: rung-0 WebP 480/q30, potem AVIF dla bit2", function()
  local sent = {}; local p, io = fixture({ 1000 }, sent)
  assert(p:startFile(contact(6), "/tmp/zdjecie.png"))
  -- fala 3: rung-0 (encode WebP 480/q30 + decode miniaturki) + drabinka AVIF
  eq(io.decodes, 3); eq(io.sourceDecodes, 1); eq(io.encodes, 2)
  eq(io.calls[1].options.input, "/tmp/zdjecie.png")
  eq(io.calls[2].kind, "encode", "rung-0 przed drabinka finalna")
  eq(io.calls[2].options.format, 0)
  eq(io.calls[2].options.maxDim, 480); eq(io.calls[2].options.quality, 30)
  eq(io.calls[2].options.gray, false)
  eq(io.calls[4].kind, "encode")
  eq(io.calls[4].options.format, 3)
  eq(io.calls[4].options.maxDim, 1024); eq(io.calls[4].options.quality, 40)
  eq(io.calls[4].options.gray, false)
  eq(p.preview.format, 3); eq(p.preview.maxDim, 1024); eq(p.preview.quality, 40)
  eq(p.preview.width, 1024); eq(p.preview.height, 800)
  eq(p.preview.decodedPath, "/tmp/ios-original-decoded.png")
  eq(p.preview.previewPath, "/tmp/ios-wire-2-preview.png")
  eq(p.preview.provisional, nil, "final nigdy nie jest prowizorka")
  eq(io.calls[5].kind, "decode", "miniatura powstaje z bajtow po kompresji")
  eq(io.calls[5].options.input, "/tmp/ios-wire-2")
end)

test("bit2 zero wybiera WebP i drabinka schodzi az do mieszczacego presetu", function()
  local p, io = fixture({ 15000, 15000, 15000, 15000, 15000, 5000 })
  assert(p:startFile(contact(2), "/tmp/zdjecie.jpg"))
  eq(io.encodes, 6); eq(p.preview.format, 0)
  eq(p.preview.maxDim, 320); eq(p.preview.quality, 40)
  eq(p.preview.lines, 3); eq(p.preview.etaSeconds, 2)
  local encodeIndex = 0
  for _, call in ipairs(io.calls) do
    if call.kind == "encode" then
      encodeIndex = encodeIndex + 1
      eq(call.options.input, "/tmp/ios-original-decoded.png",
        "kazdy preset startuje z oryginalnego decode")
    end
  end
  eq(encodeIndex, 6)
end)

test("telepatia ma cap dwoch linii mimo szescioliniowego budzetu szeptu", function()
  -- fala 3: pierwszy rozmiar to rung-0 (WebP 480/q30), drabinka AVIF idzie
  -- dalej dopiero od drugiego encode.
  local p, io = fixture({ 5000, 5000, 5000, 2000 })
  assert(p:startFile(contact(6, "telepatia"), "/tmp/zdjecie.png"))
  eq(io.encodes, 4); eq(p.preview.maxDim, 960)
  assert(p.preview.lines <= 2)
end)

test("ostatni preset za duzy daje blad bez wysylki", function()
  local sent = {}; local p, io = fixture({ 20000 }, sent)
  local ok, err = p:startFile(contact(2), "/tmp/za-duzy.png")
  eq(ok, nil); eq(err.code, "IMAGE_TOO_LARGE"); eq(io.encodes, 6)
  eq(p.preview, nil); eq(#sent, 0)
end)

test("preview i wysylka uzywaja dokladnie tych samych bajtow", function()
  local sent = {}; local p = fixture({ 1000 }, sent)
  assert(p:startFile(contact(6), "/tmp/zdjecie.png"))
  local wireCopy = {}; for i, b in ipairs(p.preview.bytes) do wireCopy[i] = b end
  p:setCaption("podpis")
  assert(p:send())
  eq(#sent, 1); bytesEq(sent[1].image.bytes, wireCopy)
  eq(sent[1].image.format, p.preview.format)
  eq(sent[1].image.caption, "podpis")
  eq(sent[1].image.previewPath, "/tmp/ios-wire-2-preview.png",
    "miniatura finalu po rung-0 (drugi encode na drucie)")
end)

test("caption 100 B UTF-8 jest blokowany na zywo bez nadpisania stanu", function()
  local p = fixture({ 1000 })
  assert(p:startFile(contact(6), "/tmp/zdjecie.png"))
  local ok, err = p:setCaption(string.rep("ł", 51))
  eq(ok, nil); eq(err.code, "CAPTION_TOO_LONG"); eq(p.preview.caption, "")
  assert(p:setCaption(string.rep("ł", 50)))
  eq(p.preview.captionBytes, 100)
end)

test("zmiana caption przelicza linie i w razie potrzeby ponawia drabinke", function()
  -- fala 3: pierwszy rozmiar = rung-0 (WebP 480/q30); 13900 B = 6 linii
  -- bez podpisu, 7 linii ze 100 B podpisem -> ponowienie drabinki.
  local p, io = fixture({ 500, 13900, 1000 })
  assert(p:startFile(contact(6), "/tmp/zdjecie.png"))
  eq(io.encodes, 2); eq(io.sourceDecodes, 1)
  local before = p.preview.bytes
  assert(p:setCaption(string.rep("a", 100)))
  eq(io.encodes, 3, "rung-0 + preset przed caption i jeden po caption")
  eq(io.sourceDecodes, 1, "caption nie dekoduje zrodla ponownie")
  assert(p.preview.bytes ~= before)
  assert(p.preview.lines <= 6)
end)

test("gray ponownie przechodzi drabinke z oryginalnego decode i zachowuje stan", function()
  local p, io = fixture({ 15000, 1000, 15000, 1000 })
  assert(p:startFile(contact(6), "/tmp/zdjecie.png"))
  eq(p.preview.gray, false)
  assert(p:setGray(true))
  eq(p.preview.gray, true); eq(io.sourceDecodes, 1)
  local lastEncode
  for _, call in ipairs(io.calls) do if call.kind == "encode" then lastEncode = call end end
  eq(lastEncode.options.input, "/tmp/ios-original-decoded.png")
  eq(lastEncode.options.gray, true)
  eq(p.preview.quality, 30)
end)

test("zmiana odbiorcy przelicza format i cap telepatii", function()
  local p, io = fixture({ 1000, 1000 })
  assert(p:startFile(contact(6), "/tmp/zdjecie.png"))
  eq(p.preview.format, 3)
  assert(p:setRecipient(contact(2, "telepatia")))
  eq(p.preview.format, 0); eq(io.sourceDecodes, 1)
  assert(string.find(p.preview.multicastNote, "multicast", 1, true))
end)

test("schowek przechodzi przez identyczny controller i drabinke", function()
  local p, io = fixture({ 1000 })
  assert(p:startClipboard(contact(2)))
  eq(io.calls[1].kind, "clipboard"); eq(io.calls[2].kind, "decode")
  eq(io.calls[3].kind, "encode"); eq(io.calls[3].options.format, 0)
  assert(p.preview and p.preview.source == "clipboard")
end)

test("anulowanie zwalnia zasoby, a pozny callback nie odtwarza preview", function()
  local io = fakeIo({ 1000 })
  local pendingDecode
  io.decode = function(self, options, callback)
    self.decodes = self.decodes + 1; pendingDecode = callback; return true
  end
  local p = previewModule.new({ io = io, send = function() error("nie moze wyslac") end })
  assert(p:startFile(contact(6), "/tmp/zdjecie.png"))
  assert(p:cancel("user")); eq(io.cancelled, "user"); eq(p.preview, nil)
  pendingDecode({ output = "/tmp/za-pozno.png" })
  eq(p.preview, nil); eq(io.encodes, 0)
end)

test("blad decode/encode nie wywoluje transportu ani nie zostawia gotowego preview", function()
  local sent = {}
  local io = fakeIo({ 1000 })
  io.decode = function(self, options, callback)
    callback(nil, { code = "DECODE_FAILED", message = "animacja niedozwolona" }); return true
  end
  local p = previewModule.new({ io = io, send = function() sent[#sent + 1] = true end })
  local ok, err = p:startFile(contact(6), "/tmp/animowany.avif")
  eq(ok, nil); eq(err.code, "DECODE_FAILED"); eq(p.preview, nil); eq(#sent, 0)
end)


test("gray jest persistowany i odczytywany przy nastepnym preview", function()
  local saved, loaded = nil, true
  local p = previewModule.new({ io = fakeIo({ 1000 }),
    send = function() return { ok = true } end,
    loadGray = function() return loaded end,
    saveGray = function(value) saved = value end,
  })
  assert(p:startFile(contact(6), "/tmp/zdjecie.png"))
  eq(p.preview.gray, true, "poczatkowy stan pochodzi z ustawien")
  assert(p:setGray(false)); eq(saved, false)
  loaded = saved
  local restored = previewModule.new({ io = fakeIo({ 1000 }),
    send = function() return { ok = true } end,
    loadGray = function() return loaded end,
  })
  assert(restored:startFile(contact(6), "/tmp/kolejne.png"))
  eq(restored.preview.gray, false, "restart kontrolera odzyskuje gray")
end)

return function()
  for _, t in ipairs(tests) do t.fn(); print("PASS ios-preview/" .. t.name) end
  print("IOS PREVIEW OK: " .. #tests .. " grup")
end
