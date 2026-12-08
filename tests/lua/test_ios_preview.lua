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
  local newContact = contact(2, "telepatia")
  local done = 0
  assert(p:setRecipient(newContact, function(got, err)
    eq(err, nil); eq(got.contact, newContact); done = done + 1
  end))
  eq(done, 1); eq(p.preview.contact, newContact)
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
  eq(p.work.grayTarget, nil); eq(p.work.grayPrev, nil)
  loaded = saved
  local restored = previewModule.new({ io = fakeIo({ 1000 }),
    send = function() return { ok = true } end,
    loadGray = function() return loaded end,
  })
  assert(restored:startFile(contact(6), "/tmp/kolejne.png"))
  eq(restored.preview.gray, false, "restart kontrolera odzyskuje gray")
end)

local function getUpvalue(fn, wanted)
  for index = 1, 100 do
    local name, value = debug.getupvalue(fn, index)
    if not name then break end
    if name == wanted then return value end
  end
  error("brak upvalue " .. wanted)
end

-- Pelny runner moze zachowac ios_preview z inna instancja zaleznosci niz
-- pozniejszy require. Podmieniamy zawsze dokladnie tabele uzywana przez produkt.
local ios = getUpvalue(previewModule.new, "ios")

local function withPatched(target, key, replacement, action)
  local old = target[key]
  target[key] = replacement
  local ok, err = pcall(action)
  target[key] = old
  if not ok then error(err) end
end

local function manualIo()
  local io = { calls = {}, decodes = 0, encodes = 0, sourceDecodes = 0,
    decodeRequests = {}, encodeRequests = {}, clipboardRequests = {}, cleaned = 0 }
  function io:decode(options, callback)
    self.decodes = self.decodes + 1
    self.calls[#self.calls + 1] = { kind = "decode", options = options }
    self.decodeRequests[#self.decodeRequests + 1] = { options = options, callback = callback }
    return self.decodeOk ~= false, self.decodeError
  end
  function io:encode(options, callback)
    self.encodes = self.encodes + 1
    self.calls[#self.calls + 1] = { kind = "encode", options = options }
    self.encodeRequests[#self.encodeRequests + 1] = { options = options, callback = callback }
    return self.encodeOk ~= false, self.encodeError
  end
  function io:clipboard(callback)
    self.calls[#self.calls + 1] = { kind = "clipboard" }
    self.clipboardRequests[#self.clipboardRequests + 1] = { callback = callback }
    return self.clipboardOk ~= false, self.clipboardError
  end
  function io:cancel(reason) self.cancelled = reason or true; return true end
  function io:cleanup() self.cleaned = self.cleaned + 1; return true end
  return io
end

local function manualFixture(extra)
  local io = manualIo()
  local sent = {}
  local deps = { io = io, send = function(c, image)
    sent[#sent + 1] = { contact = c, image = image }
    return { ok = true }
  end }
  if extra then for k, v in pairs(extra) do deps[k] = v end end
  return previewModule.new(deps), io, sent
end

local function byteArray(n, first)
  local out = {}
  for i = 1, n do out[i] = ((first or 0) + i) % 256 end
  return out
end

local function wire(path, n, width, height)
  return { output = path, bytes = byteArray(n), width = width, height = height }
end

local function decodeSource(io, width, height)
  io.decodeRequests[1].callback({ output = "/tmp/manual-source.png",
    width = width or 1200, height = height or 800 })
end

local function readyManual(callback)
  local p, io, sent = manualFixture()
  assert(p:startFile(contact(2), "/tmp/manual.png", callback))
  decodeSource(io)
  eq(p.encoding, true)
  io.encodeRequests[1].callback(wire("/tmp/manual-wire-1", 1000, 640, 480))
  io.decodeRequests[2].callback({ output = "/tmp/manual-final.png", width = 640, height = 480 })
  eq(p.status, "ready")
  return p, io, sent
end

local function beginAvif(p, io, callback)
  assert(p:startFile(contact(6), "/tmp/manual.avif", callback))
  decodeSource(io)
  io.encodeRequests[1].callback(wire("/tmp/manual-provisional.webp", 500, 480, 320))
  io.decodeRequests[2].callback({ output = "/tmp/manual-provisional.png", width = 480, height = 320 })
  eq(p.status, "provisional")
  eq(#io.encodeRequests, 2)
  eq(p.encoding, true)
end

test("zaleznosci sa wymagane, a nietypowe kontakty maja bezpieczne fallbacki", function()
  local ok, err = pcall(previewModule.new, nil)
  eq(ok, false); assert(string.find(tostring(err), "ios_io wymagane", 1, true))
  ok, err = pcall(previewModule.new, { io = fakeIo({ 1000 }) })
  eq(ok, false); assert(string.find(tostring(err), "funkcja sendImage wymagana", 1, true))
  local contacts = { [2] = {}, [3] = { machine = { peerCaps = "zle" } },
    [4] = { bearer = "tele" }, [5] = { channel = "tele" },
    [6] = { channel = "szept", bearer = "telepatia" } }
  for index = 1, 6 do
    local c = contacts[index]
    local tele = index == 4 or index == 5
    local p, io = fixture(tele and { 5000, 5000, 5000, 2000 } or { 1000 })
    assert(p:startFile(c, "/tmp/kontakt-" .. index .. ".png"))
    eq(p.preview.format, 0); eq(p.preview.gray, false)
    if tele then
      assert(p.preview.lines <= 2); assert(io.encodes > 1)
    end
  end
end)

test("niepoprawna sciezka i zastapienie aktywnego preview maja jawny kontrakt", function()
  local p = fixture({ 1000 })
  local ok, err = p:startFile(contact(2), nil)
  eq(ok, nil); eq(err.code, "INVALID_DATA")
  ok, err = p:startFile(contact(2), "")
  eq(ok, nil); eq(err.code, "INVALID_DATA")
  local pending, io = manualFixture()
  assert(pending:startFile(contact(2), "/tmp/pierwszy.png"))
  eq(pending.encoding, true)
  local lateDecode = io.decodeRequests[1].callback
  assert(pending:startClipboard(contact(2)))
  eq(io.cancelled, "replace"); eq(pending.work.source, "clipboard")
  eq(#io.clipboardRequests, 1)
  lateDecode({ output = "/tmp/stara-decode.png", width = 100, height = 100 })
  eq(#io.encodeRequests, 0)
end)

test("bledy decode maja fallback, callback i obsluge odmowy startu", function()
  local p, io = manualFixture()
  local done = 0
  assert(p:startFile(contact(2), "/tmp/decode.png", function(got, err)
    eq(got, nil); eq(err.code, "DECODE_FAILED"); done = done + 1
  end))
  io.decodeRequests[1].callback(nil, nil)
  eq(done, 1); eq(p.status, "error"); eq(p.lastError.code, "DECODE_FAILED")
  local refused, refusedIo = manualFixture()
  refusedIo.decodeOk = false
  refusedIo.decodeError = { code = "DECODE_START", message = "start" }
  local ok, err = refused:startFile(contact(2), "/tmp/odmowa.png", function() error("callback") end)
  eq(ok, nil); eq(err.code, "DECODE_START"); eq(refused.status, "error")
end)

test("prowizorka AVIF zachowuje drabinke przy pustych wynikach i odmowach", function()
  local p1, io1 = manualFixture(); assert(p1:startFile(contact(6), "/tmp/a.avif")); decodeSource(io1)
  io1.encodeRequests[1].callback(nil, nil); eq(#io1.encodeRequests, 2); eq(p1.preview, nil)
  local p2, io2 = manualFixture(); assert(p2:startFile(contact(6), "/tmp/b.avif")); decodeSource(io2)
  io2.encodeRequests[1].callback({ output = "/tmp/zle", bytes = "zle" })
  eq(#io2.encodeRequests, 2); eq(p2.preview, nil)
  local p3, io3 = manualFixture(); assert(p3:startFile(contact(6), "/tmp/c.avif")); decodeSource(io3)
  io3.encodeRequests[1].callback(wire("/tmp/prov", 500, 480, 320))
  io3.decodeRequests[2].callback(nil, nil); eq(#io3.encodeRequests, 2)
  local p4, io4 = manualFixture(); assert(p4:startFile(contact(6), "/tmp/d.avif")); decodeSource(io4)
  io4.encodeRequests[1].callback(wire("/tmp/prov", 500, 480, 320))
  io4.decodeRequests[2].callback({}); eq(#io4.encodeRequests, 2)
  local p5, io5 = manualFixture(); assert(p5:startFile(contact(6), "/tmp/e.avif")); decodeSource(io5)
  io5.decodeOk = false; io5.decodeError = { code = "THUMB_START" }
  io5.encodeRequests[1].callback(wire("/tmp/prov", 500, 480, 320))
  eq(#io5.encodeRequests, 2); eq(p5.preview, nil)
  local p6, io6 = manualFixture(); assert(p6:startFile(contact(6), "/tmp/f.avif"))
  io6.encodeOk = false; io6.encodeError = { code = "PROV_START", message = "start" }
  decodeSource(io6); eq(#io6.encodeRequests, 2); eq(p6.status, "error")
end)

test("blad finalu usuwa prowizorke i sygnalizuje callback dokladnie raz", function()
  local p, io = manualFixture()
  local done = 0
  beginAvif(p, io, function(got, err)
    eq(got, nil); eq(err.code, "ENCODE_FAILED"); done = done + 1
  end)
  io.encodeRequests[2].callback(nil, {})
  eq(done, 1); eq(p.preview, nil); eq(p.status, "error")
  eq(p.lastError.message, previewModule.IOS_TEXTS.RETRY_DROP)
  eq(p.encoding, false); eq(p.grayRecalc, false)
  local withoutCallback, io2 = manualFixture()
  beginAvif(withoutCallback, io2)
  io2.encodeRequests[2].callback({ bytes = false }, { code = "ENCODE_BAD" })
  eq(withoutCallback.status, "error"); eq(withoutCallback.preview, nil)
end)

test("blad przy gotowym finalu zachowuje stary podglad i przywraca gray", function()
  local p, io = readyManual()
  local original = p.preview
  local done = 0
  assert(p:setGray(true, function(got, err)
    eq(got, nil); eq(err.code, "ENCODE_FAILED"); done = done + 1
  end))
  io.encodeRequests[2].callback(nil, {})
  eq(done, 1); eq(p.preview, original); eq(p.status, "ready")
  eq(p.work.gray, false); eq(p.work.grayPrev, nil); eq(p.work.grayTarget, nil)
  eq(p.lastError.message, previewModule.IOS_TEXTS.RETRY_KEEP_LAST)
  local p2, io2 = readyManual()
  assert(p2:setRecipient(contact(6)))
  io2.encodeRequests[2].callback({ bytes = nil }, { code = "RECIPIENT_FAILED" })
  eq(p2.status, "ready"); eq(p2.work.grayPrev, nil); eq(p2.work.grayTarget, nil)
  local p3, io3 = readyManual()
  io3.encode = function()
    p3.work = nil
    return false, { code = "NO_WORK" }
  end
  assert(p3:setRecipient(contact(6)))
  eq(p3.status, "ready"); eq(p3.lastError.code, "NO_WORK")
  local p4, io4 = readyManual()
  assert(p4:setGray(true))
  io4.encodeRequests[2].callback(nil, { code = "OLD_ERROR" })
  assert(p4.lastError ~= nil)
  assert(p4:setRecipient(contact(2)))
  eq(p4.lastError, nil); eq(p4.encoding, true)
  local p5, io5 = manualFixture()
  assert(p5:startFile(contact(2), "/tmp/processing.png")); decodeSource(io5)
  io5.encodeRequests[1].callback(nil, { code = "FIRST_ERROR" })
  eq(p5.status, "error"); eq(p5.preview, nil)
  assert(p5:setGray(true)); eq(p5.status, "processing"); eq(p5.encoding, true)
end)

test("puste wyniki encode i decode finalu maja niezalezne fallbacki", function()
  local p1, io1 = manualFixture(); assert(p1:startFile(contact(2), "/tmp/a.png")); decodeSource(io1)
  io1.encodeRequests[1].callback(nil, nil); eq(p1.lastError.code, "ENCODE_FAILED")
  local p2, io2 = manualFixture(); assert(p2:startFile(contact(2), "/tmp/b.png")); decodeSource(io2)
  io2.encodeRequests[1].callback({ bytes = 1 }, { code = "BAD_BYTES" })
  eq(p2.lastError.code, "BAD_BYTES")
  local p3, io3 = manualFixture(); assert(p3:startFile(contact(2), "/tmp/c.png")); decodeSource(io3)
  io3.encodeRequests[1].callback(wire("/tmp/c-wire", 1000))
  io3.decodeRequests[2].callback(nil, nil); eq(p3.lastError.code, "DECODE_FAILED")
  local p4, io4 = manualFixture(); assert(p4:startFile(contact(2), "/tmp/d.png")); decodeSource(io4)
  io4.encodeRequests[1].callback(wire("/tmp/d-wire", 1000))
  io4.decodeRequests[2].callback({}, { code = "NO_PREVIEW" }); eq(p4.lastError.code, "NO_PREVIEW")
  local p5, io5 = manualFixture(); assert(p5:startFile(contact(2), "/tmp/e.png")); decodeSource(io5)
  io5.decodeOk = false; io5.decodeError = { code = "FINAL_DECODE_START" }
  io5.encodeRequests[1].callback(wire("/tmp/e-wire", 1000)); eq(p5.lastError.code, "FINAL_DECODE_START")
  local p6, io6 = manualFixture(); assert(p6:startFile(contact(2), "/tmp/f.png"))
  io6.encodeOk = false; io6.encodeError = { code = "FINAL_ENCODE_START" }
  decodeSource(io6); eq(p6.lastError.code, "FINAL_ENCODE_START")
end)

test("schowek obsluguje pusty wynik, odmowe decode, odmowe startu i pozny callback", function()
  local p1, io1 = manualFixture(); assert(p1:startClipboard(contact(2)))
  io1.clipboardRequests[1].callback(nil, nil); eq(p1.lastError.code, "CLIPBOARD_EMPTY")
  local p2, io2 = manualFixture(); assert(p2:startClipboard(contact(2)))
  io2.clipboardRequests[1].callback({}, { code = "CLIPBOARD_NO_OUTPUT" })
  eq(p2.lastError.code, "CLIPBOARD_NO_OUTPUT")
  local p3, io3 = manualFixture(); assert(p3:startClipboard(contact(2)))
  io3.decodeOk = false; io3.decodeError = { code = "CLIPBOARD_DECODE_START" }
  io3.clipboardRequests[1].callback({ output = "/tmp/clip.png" })
  eq(p3.lastError.code, "CLIPBOARD_DECODE_START")
  local p4, io4 = manualFixture(); io4.clipboardOk = false
  io4.clipboardError = { code = "CLIPBOARD_START" }
  local ok, err = p4:startClipboard(contact(2)); eq(ok, nil); eq(err.code, "CLIPBOARD_START")
  local p5, io5 = manualFixture(); assert(p5:startClipboard(contact(2)))
  assert(p5:cancel()); io5.clipboardRequests[1].callback({ output = "/tmp/late-clipboard.png" })
  eq(p5.status, "idle"); eq(p5.lastError, nil); eq(#io5.decodeRequests, 0)
end)

test("caption obsluguje strażnikow, prowizorke, callbacki i koncowy brak miejsca", function()
  local fresh = fixture({ 1000 })
  local ok, err = fresh:setCaption("x"); eq(ok, nil); eq(err.code, "NOT_READY")
  local pending = manualFixture(); assert(pending:startFile(contact(2), "/tmp/pending.png"))
  ok, err = pending:setCaption("x"); eq(ok, nil); eq(err.code, "NOT_READY")
  pending.status = "ready"; ok, err = pending:setCaption("x")
  eq(ok, nil); eq(err.code, "NOT_READY")
  local p, io = manualFixture(); beginAvif(p, io)
  local calls = 0
  local fitCalls = 0
  withPatched(ios, "imageFits", function()
    fitCalls = fitCalls + 1
    return true
  end, function()
    assert(p:setCaption(nil, function(got, e)
      eq(e, nil); eq(got.caption, ""); calls = calls + 1
    end))
  end)
  eq(fitCalls, 0)
  eq(calls, 1); eq(#io.encodeRequests, 2); eq(p.preview.captionBytes, 0)
  assert(p:setCaption(123)); eq(p.preview.caption, "123")
  local ready = readyManual(); calls = 0
  assert(ready:setCaption(false, function(got, e) eq(e, nil); calls = calls + 1 end))
  eq(calls, 1); eq(ready.preview.caption, "")
  local linePreview = fixture({ 2250 })
  assert(linePreview:startFile(contact(2), "/tmp/lines.png"))
  eq(linePreview.preview.lines, 1); eq(linePreview.preview.etaSeconds, 1)
  assert(linePreview:setCaption(string.rep("a", 100)))
  eq(linePreview.preview.lines, 2); eq(linePreview.preview.etaSeconds, 2)
  local tooLarge, largeIo = fixture({ 13900, 20000 })
  assert(tooLarge:startFile(contact(2), "/tmp/caption.png"))
  local reentered = 0
  ok, err = tooLarge:setCaption(string.rep("a", 100), function()
    reentered = reentered + 1
    largeIo.decode = function(self, options, callback)
      callback(nil, { code = "REENTERED_DECODE", message = "decode" })
      return true
    end
    local newOk, newErr = tooLarge:startFile(contact(2), "/tmp/reentered.png")
    eq(newOk, nil); eq(newErr.code, "REENTERED_DECODE")
  end)
  eq(reentered, 1); eq(ok, nil); eq(err.code, "REENTERED_DECODE")
end)

test("gray i odbiorca maja strażnikow, no-op oraz bledy ponowionej drabinki", function()
  local fresh = fixture({ 1000 })
  local ok, err = fresh:setGray(true); eq(ok, nil); eq(err.code, "NOT_READY")
  ok, err = fresh:setRecipient(contact(2)); eq(ok, nil); eq(err.code, "NOT_READY")
  local p, io = readyManual(); eq(#io.encodeRequests, 1)
  assert(p:setGray(false)); eq(#io.encodeRequests, 1)
  assert(p:setGray(true)); eq(#io.encodeRequests, 2)
  local generation = p._generation
  assert(p:setGray(true)); eq(p._generation, generation); eq(#io.encodeRequests, 2)
  assert(p:setGray(false)); eq(#io.encodeRequests, 3)
  local decodeCount = #io.decodeRequests
  io.encodeRequests[2].callback(wire("/tmp/stale-gray", 1000))
  eq(#io.decodeRequests, decodeCount)
  local normalized, normalizedIo = readyManual()
  assert(normalized:setGray(1)); eq(normalized.work.gray, false)
  eq(#normalizedIo.encodeRequests, 1)
  local noDecode = readyManual(); noDecode.work.decodedPath = nil
  ok, err = noDecode:setGray(true); eq(ok, nil); eq(err.code, "NOT_READY")
  ok, err = noDecode:setRecipient(contact(2)); eq(ok, nil); eq(err.code, "NOT_READY")
  local processing = readyManual(); processing.status = "processing"
  assert(processing:setGray(false)); eq(processing.grayRecalc, true)
  local inconsistent = readyManual()
  inconsistent.grayRecalc = true; inconsistent.work.grayTarget = true
  assert(inconsistent:setGray(false)); eq(inconsistent.work.gray, false)
  local failing, failingIo = manualFixture()
  failingIo.encodeOk = false; failingIo.encodeError = { code = "STILL_FAILING", message = "blad" }
  assert(failing:startFile(contact(2), "/tmp/fail.png"))
  decodeSource(failingIo); eq(failing.status, "error")
  ok, err = failing:setGray(true); eq(ok, nil); eq(err.code, "STILL_FAILING")
  ok, err = failing:setRecipient(contact(6)); eq(ok, nil); eq(err.code, "STILL_FAILING")
  local recipients = fixture({ 1000, 1000, 1000 })
  assert(recipients:startFile(contact(6), "/tmp/recipients.png"))
  assert(recipients:setRecipient(nil)); eq(recipients.preview.format, 0)
  assert(recipients:setRecipient({})); eq(recipients.preview.format, 0)
end)

test("send snapshot finishSend i cancel maja komplet strażnikow i kopie bajtow", function()
  local fresh, freshIo, freshSent = manualFixture()
  local ok, err = fresh:send(); eq(ok, nil); eq(err.code, "NOT_READY"); eq(fresh:snapshot(), nil)
  assert(fresh:cancel()); eq(freshIo.cancelled, "preview-cancel"); eq(freshIo.cleaned, 1)
  local provisional, provisionalIo = manualFixture(); beginAvif(provisional, provisionalIo)
  ok, err = provisional:send(); eq(ok, nil); eq(err.message, previewModule.IOS_TEXTS.FULL_PENDING)
  eq(provisional:snapshot(), nil)
  local p, io, sent = readyManual(); local original = p.preview.bytes
  p.encoding = true
  ok, err = p:send(); eq(ok, nil); eq(err.message, previewModule.IOS_TEXTS.FULL_PENDING)
  eq(p:snapshot(), nil)
  p.encoding = false; p.preview = nil
  ok, err = p:send(); eq(ok, nil); eq(err.code, "NOT_READY"); eq(p:snapshot(), nil)
  p.preview = { contact = contact(2), bytes = original, previewPath = "/tmp/copy.png" }
  local copy = p:snapshot()
  eq(copy.previewPath, "/tmp/copy.png"); eq(copy.contact, p.preview.contact)
  copy.bytes[1] = (copy.bytes[1] + 1) % 256
  assert(copy.bytes[1] ~= original[1]); assert(p:send()); eq(#sent, 1)
  assert(sent[1].image.bytes ~= original)
  bytesEq(sent[1].image.bytes, original)
  p.preview = {}; local empty = p:snapshot(); eq(#empty.bytes, 0)
  assert(p:send()); eq(#sent[2].image.bytes, 0)
  local generation = p._generation
  assert(p:finishSend()); eq(p._generation, generation + 1); eq(p.status, "idle")
  eq(p.work, nil); eq(p.preview, nil); eq(p.lastError, nil)
  eq(p.encoding, false); eq(p.grayRecalc, false); eq(io.cleaned, 1)
end)

test("wymiary finalu maja fallback do encode i zrodla, a caption moze byc nil", function()
  local p1, io1 = manualFixture(); assert(p1:startFile(contact(2), "/tmp/a.png")); decodeSource(io1)
  io1.encodeRequests[1].callback(wire("/tmp/a-wire", 1000, 500, 400))
  io1.decodeRequests[2].callback({ output = "/tmp/a-preview" })
  eq(p1.preview.width, 500); eq(p1.preview.height, 400)
  local p2, io2 = manualFixture(); assert(p2:startFile(contact(2), "/tmp/b.png")); decodeSource(io2)
  io2.encodeRequests[1].callback(wire("/tmp/b-wire", 1000))
  io2.decodeRequests[2].callback({ output = "/tmp/b-preview" })
  eq(p2.preview.width, 1200); eq(p2.preview.height, 800)
  local p3, io3 = readyManual(); assert(p3:setRecipient(contact(2)))
  p3.work.caption = nil
  io3.encodeRequests[2].callback(wire("/tmp/too-large", 20000))
  eq(#io3.encodeRequests, 3)
end)

test("callbacki sukcesu sa wywolywane pod ochrona i nie zmieniaja kontraktu", function()
  local p, io = manualFixture()
  assert(p:startFile(contact(2), "/tmp/callback.png", function() error("koncowy callback") end))
  decodeSource(io)
  io.encodeRequests[1].callback(wire("/tmp/callback-wire", 1000))
  io.decodeRequests[2].callback({ output = "/tmp/callback-preview" })
  eq(p.status, "ready")
  local avif, avifIo = manualFixture()
  beginAvif(avif, avifIo, function(got) assert(got.provisional); error("prowizorka callback") end)
  eq(avif.status, "provisional")
end)

test("finishError ignoruje odmowe startu z juz uniewaznionej generacji", function()
  local io = fakeIo({ 1000 })
  local p
  p = previewModule.new({ io = io, send = function() return { ok = true } end })
  io.encode = function()
    p:cancel("stale-finish")
    return false, { code = "LATE_ERROR" }
  end
  assert(p:startFile(contact(2), "/tmp/stale-finish.png"))
  eq(p.status, "idle"); eq(p.lastError, nil); eq(p.preview, nil); eq(io.cleaned, 1)
end)

test("callbacki prowizorki rozrozniaja stara generacje i obce work", function()
  local p1, io1 = manualFixture(); assert(p1:startFile(contact(6), "/tmp/a.avif")); decodeSource(io1)
  assert(p1:cancel()); io1.encodeRequests[1].callback(wire("/tmp/late-prov", 500))
  eq(#io1.decodeRequests, 1); eq(#io1.encodeRequests, 1); eq(p1.preview, nil)
  local p2, io2 = manualFixture(); assert(p2:startFile(contact(6), "/tmp/b.avif")); decodeSource(io2)
  p2.work = {}; io2.encodeRequests[1].callback(wire("/tmp/foreign-prov", 500))
  eq(#io2.decodeRequests, 1); eq(#io2.encodeRequests, 1)
  local p3, io3 = manualFixture(); assert(p3:startFile(contact(6), "/tmp/c.avif")); decodeSource(io3)
  io3.encodeRequests[1].callback(wire("/tmp/prov-c", 500))
  assert(p3:cancel()); io3.decodeRequests[2].callback({ output = "/tmp/late-thumb" })
  eq(#io3.encodeRequests, 1); eq(p3.preview, nil)
  local p4, io4 = manualFixture(); assert(p4:startFile(contact(6), "/tmp/d.avif")); decodeSource(io4)
  io4.encodeRequests[1].callback(wire("/tmp/prov-d", 500))
  p4.work = {}; io4.decodeRequests[2].callback({ output = "/tmp/foreign-thumb" })
  eq(#io4.encodeRequests, 1)
end)

test("runLadder odrzuca stara generacje, brak work i brak decodedPath", function()
  local p, io = manualFixture()
  local runLadder = getUpvalue(p.setGray, "runLadder")
  assert(p:startFile(contact(2), "/tmp/stale-generation.png"))
  p.work.decodedPath = "/tmp/valid-decoded.png"
  local marker = { code = "KEEP_STALE_ERROR" }
  p.lastError = marker
  runLadder(p._generation + 1)
  eq(io.encodes, 0); eq(p.status, "processing"); eq(p.lastError, marker)
  p.work = nil
  runLadder(p._generation)
  eq(io.encodes, 0); eq(p.status, "processing")
  local missing, missingIo = manualFixture()
  assert(missing:startFile(contact(2), "/tmp/not-decoded.png"))
  runLadder(missing._generation)
  eq(missingIo.encodes, 0); eq(missing.status, "processing")
end)

test("rekurencja drabinki nie wchodzi po zmianie generacji ani work", function()
  local p1, io1 = manualFixture(); assert(p1:startFile(contact(2), "/tmp/a.png")); decodeSource(io1)
  withPatched(ios, "imageFits", function()
    p1:cancel("recursive-stale")
    return false
  end, function()
    io1.encodeRequests[1].callback(wire("/tmp/recursive-a", 20000))
  end)
  eq(#io1.encodeRequests, 1); eq(p1.status, "idle")
  local p2, io2 = manualFixture(); assert(p2:startFile(contact(2), "/tmp/b.png")); decodeSource(io2)
  withPatched(ios, "imageFits", function()
    p2.work = {}
    return false
  end, function()
    io2.encodeRequests[1].callback(wire("/tmp/recursive-b", 20000))
  end)
  eq(#io2.encodeRequests, 1); eq(p2.status, "processing")
end)

test("callbacki finalu rozrozniaja stara generacje i obce work", function()
  local p1, io1 = manualFixture(); assert(p1:startFile(contact(2), "/tmp/a.png")); decodeSource(io1)
  assert(p1:cancel()); io1.encodeRequests[1].callback(nil, nil)
  eq(p1.lastError, nil); eq(#io1.decodeRequests, 1)
  local p2, io2 = manualFixture(); assert(p2:startFile(contact(2), "/tmp/b.png")); decodeSource(io2)
  p2.work = {}; io2.encodeRequests[1].callback(nil, nil)
  eq(p2.lastError, nil); eq(#io2.decodeRequests, 1)
  local p3, io3 = manualFixture(); assert(p3:startFile(contact(2), "/tmp/c.png")); decodeSource(io3)
  io3.encodeRequests[1].callback(wire("/tmp/c-wire", 1000))
  assert(p3:cancel()); io3.decodeRequests[2].callback(nil, nil)
  eq(p3.lastError, nil); eq(p3.preview, nil)
  local p4, io4 = manualFixture(); assert(p4:startFile(contact(2), "/tmp/d.png")); decodeSource(io4)
  io4.encodeRequests[1].callback(wire("/tmp/d-wire", 1000))
  p4.work = {}; io4.decodeRequests[2].callback(nil, nil)
  eq(p4.lastError, nil); eq(p4.preview, nil)
end)

test("dekod zbyt duzej powierzchni konczy pipeline kanonicznym tekstem normy", function()
  -- MP-05/5 D2: w*h > 16 Mpx (IMAGE_SOURCE_MAX_PIXELS) — jeden kanoniczny
  -- tekst normy dla kodu PIXELS_TOO_LARGE, pipeline pada przed enkodem.
  local p, io = manualFixture()
  local ok, err = p:startFile(contact(2), "/tmp/szeroki.png")
  assert(ok)
  io.decodeRequests[1].callback({ output = "/tmp/duzo-pikseli.png",
    width = 4096, height = 4097 })
  eq(p.status, "error")
  eq(err, nil, "odmowa nastepuje asynchronicznie przez onDone")
  eq(p.lastError.code, "IOS_PIXELS_TOO_LARGE")
  eq(p.lastError.message, "Obraz ma zbyt duże wymiary — maksymalnie 16 Mpx")
  eq(#io.encodeRequests, 0, "drabinka nie startuje dla przekroczonych wymiarow")
end)

test("wymiar ponad 16384 px konczy pipeline tym samym tekstem co powierzchnia", function()
  -- MP-05/5 D2: pojedynczy wymiar > 16384 (IMAGE_SOURCE_MAX_DIM) daje kod
  -- DIMENSIONS_TOO_LARGE; iosLimitStatus normy mapuje oba kody jednakowo.
  local p, io = manualFixture()
  assert(p:startFile(contact(2), "/tmp/waski.png"))
  io.decodeRequests[1].callback({ output = "/tmp/dlugi.png",
    width = 16385, height = 1 })
  eq(p.status, "error")
  eq(p.lastError.code, "IOS_DIMENSIONS_TOO_LARGE")
  eq(p.lastError.message, "Obraz ma zbyt duże wymiary — maksymalnie 16 Mpx")
  eq(#io.encodeRequests, 0)
end)

test("niewazne wymiary po dekodzie dostaja tekst nieobslugiwanego formatu", function()
  -- MP-05/5 D2: wymiary < 1 (DIMENSIONS_INVALID) — iosLimitStatus normy
  -- nie zna tego kodu, wiec obowiazuje fallback DECODE_UNSUPPORTED.
  local p, io = manualFixture()
  assert(p:startFile(contact(2), "/tmp/zerowy.png"))
  io.decodeRequests[1].callback({ output = "/tmp/zerowy.png", width = 0, height = 10 })
  eq(p.status, "error")
  eq(p.lastError.code, "IOS_DIMENSIONS_INVALID")
  eq(p.lastError.message, "Format nieobsługiwany — nie da się zdekodować obrazu")
end)

test("timeout dekodowania mapuje na kanoniczny tekst limitu czasu normy", function()
  -- MP-05/5 D3: kod TIMEOUT runtime helpera odpowiada IOS_RUNG_TIMEOUT
  -- normy (withIosTimeout rzuca jeden kod dla dekodu i rungu): tekst 1:1
  -- z iosLimitStatus normy, kod bledu zachowany.
  local p, io = manualFixture()
  local done = 0
  assert(p:startFile(contact(2), "/tmp/wolny.png", function(got, err)
    eq(got, nil); eq(err.code, "TIMEOUT"); done = done + 1
  end))
  io.decodeRequests[1].callback(nil, { code = "TIMEOUT",
    message = "Przekroczono limit czasu helpera" })
  eq(done, 1); eq(p.status, "error")
  eq(p.lastError.message, "Przetwarzanie obrazu trwało zbyt długo — wybierz mniejszy obraz")
  eq(#io.encodeRequests, 0)
end)

test("timeout rungu drabinki mapuje na ten sam tekst limitu czasu", function()
  -- MP-05/5 D3: rung przekraczajacy limit czasu konczy cala operacje
  -- (norma: nie wolno uruchamiac kolejnego enkodu rownolegle).
  local p, io = manualFixture()
  assert(p:startFile(contact(2), "/tmp/wolny-rung.png"))
  decodeSource(io)
  io.encodeRequests[1].callback(nil, { code = "TIMEOUT",
    message = "Przekroczono limit czasu helpera" })
  eq(p.status, "error")
  eq(p.lastError.code, "TIMEOUT")
  eq(p.lastError.message, "Przetwarzanie obrazu trwało zbyt długo — wybierz mniejszy obraz")
end)

test("nieznany blad enkodu rungu pokazuje kanoniczny tekst kompresji normy", function()
  -- MP-05/5 D3: drabinka normy lapie kazdy inny blad enkodu na tekst
  -- COMPRESS_ERROR (iosLimitStatus daje null, fallback "Błąd kompresji obrazu").
  local p, io = manualFixture()
  assert(p:startFile(contact(2), "/tmp/enkod.png"))
  decodeSource(io)
  io.encodeRequests[1].callback(nil, { code = "KODEK", message = "awaria" })
  eq(p.status, "error")
  eq(p.lastError.code, "KODEK")
  eq(p.lastError.message, "Błąd kompresji obrazu")
end)

test("nieznany blad dekodu pokazuje tekst nieobslugiwanego formatu normy", function()
  -- MP-05/5 D3: dekod normy lapie kazdy inny blad na DECODE_UNSUPPORTED
  -- (iosLimitStatus daje null, fallback formatu); kod zachowany.
  local p, io = manualFixture()
  assert(p:startFile(contact(2), "/tmp/obcy.png"))
  io.decodeRequests[1].callback(nil, { code = "DECODE_FAILED",
    message = "animacja niedozwolona" })
  eq(p.status, "error")
  eq(p.lastError.code, "DECODE_FAILED")
  eq(p.lastError.message, "Format nieobsługiwany — nie da się zdekodować obrazu")
end)

test("odmowy wejscia adaptera mapuja kody limitow i brak kodeka", function()
  -- MP-05/5 D1: synchroniczne odmowy io:decode (walidacja wejscia,
  -- brak wsparcia kodeka) dostaja kanoniczne teksty uzytkownika normy;
  -- inne odmowy przechodza bez zmiany tresci.
  local p1, io1 = manualFixture()
  io1.decodeOk = false
  io1.decodeError = { code = "IOS_INPUT_EMPTY", message = "wejscie puste" }
  local ok, err = p1:startFile(contact(2), "/tmp/pusty.png")
  eq(ok, nil); eq(err.code, "IOS_INPUT_EMPTY")
  eq(err.message, "Plik obrazu jest pusty")
  local p2, io2 = manualFixture()
  io2.decodeOk = false
  io2.decodeError = { code = "IOS_INPUT_TOO_LARGE", message = "za duzy" }
  ok, err = p2:startFile(contact(2), "/tmp/duzy.png")
  eq(ok, nil); eq(err.code, "IOS_INPUT_TOO_LARGE")
  eq(err.message, "Obraz jest za duży — maksymalny rozmiar pliku to 32 MiB")
  local p3, io3 = manualFixture()
  io3.decodeOk = false
  io3.decodeError = { code = "DECODE_UNAVAILABLE", message = "brak kodeka" }
  ok, err = p3:startFile(contact(2), "/tmp/bez-kodeka.png")
  eq(ok, nil); eq(err.code, "DECODE_UNAVAILABLE")
  eq(err.message, "Obrazy niedostępne — brak adaptera obrazowego")
  local p4, io4 = manualFixture()
  io4.decodeOk = false
  io4.decodeError = { code = "DECODE_START", message = "start odmowny" }
  ok, err = p4:startFile(contact(2), "/tmp/odmowa.png")
  eq(ok, nil); eq(err.code, "DECODE_START")
  eq(err.message, "start odmowny", "nieznany kod przechodzi bez mapowania")
end)

test("timeout miniaturki finalu mapuje na kanoniczny tekst limitu czasu", function()
  -- MP-05/5 D3: drugi decode (podglad po kompresji) tez mapuje kody
  -- limitow; nieznane bledy zachowuja swoja tresc.
  local p, io = manualFixture()
  assert(p:startFile(contact(2), "/tmp/thumb.png"))
  decodeSource(io)
  io.encodeRequests[1].callback(wire("/tmp/thumb-wire", 1000, 640, 480))
  io.decodeRequests[2].callback(nil, { code = "TIMEOUT",
    message = "Przekroczono limit czasu helpera" })
  eq(p.status, "error")
  eq(p.lastError.code, "TIMEOUT")
  eq(p.lastError.message, "Przetwarzanie obrazu trwało zbyt długo — wybierz mniejszy obraz")
  local p2, io2 = manualFixture()
  assert(p2:startFile(contact(2), "/tmp/thumb2.png"))
  decodeSource(io2)
  io2.encodeRequests[1].callback(wire("/tmp/thumb2-wire", 1000, 640, 480))
  io2.decodeRequests[2].callback(nil, { code = "NO_PREVIEW", message = "brak" })
  eq(p2.status, "error")
  eq(p2.lastError.code, "NO_PREVIEW")
  eq(p2.lastError.message, "brak", "nieznany kod miniaturki zachowuje tresc")
end)

test("kody wymiarow z drabinki i miniaturki mapuja na wspolny tekst limitu", function()
  -- MP-05/5 D3: iosLimitStatus normy mapuje IOS_DIMENSIONS_TOO_LARGE
  -- i IOS_PIXELS_TOO_LARGE na jeden kanoniczny tekst 16 Mpx; mapper
  -- dostaje te kody z helpera, wiec podglad rozpoznaje je w kazdym
  -- punkcie bledu (drabinka enkodu i miniaturka po kompresji).
  local p, io = manualFixture()
  assert(p:startFile(contact(2), "/tmp/dim.png"))
  decodeSource(io)
  io.encodeRequests[1].callback(nil, { code = "IOS_DIMENSIONS_TOO_LARGE",
    message = "za duzy wymiar" })
  eq(p.status, "error")
  eq(p.lastError.code, "IOS_DIMENSIONS_TOO_LARGE")
  eq(p.lastError.message, previewModule.IOS_TEXTS.LIMIT_DIMENSIONS)
  local p2, io2 = manualFixture()
  assert(p2:startFile(contact(2), "/tmp/pix.png"))
  decodeSource(io2)
  io2.encodeRequests[1].callback(wire("/tmp/pix-wire", 1000, 640, 480))
  io2.decodeRequests[2].callback(nil, { code = "IOS_PIXELS_TOO_LARGE",
    message = "za duzo pikseli" })
  eq(p2.status, "error")
  eq(p2.lastError.code, "IOS_PIXELS_TOO_LARGE")
  eq(p2.lastError.message, previewModule.IOS_TEXTS.LIMIT_DIMENSIONS)
end)

test("niewazne wymiary zrodla odrzuca kanonicznym fallbackiem formatu", function()
  -- MP-05/5 D2: validateDecodedImage normy (ios.js): wymiar spoza
  -- liczby calkowitej daje ten sam kod i tekst co brak wymiarow.
  local p, io = manualFixture()
  assert(p:startFile(contact(2), "/tmp/nan.png"))
  io.decodeRequests[1].callback({ output = "/tmp/nan-src.png", width = "abc", height = 10 })
  eq(p.status, "error")
  eq(p.lastError.code, "IOS_DIMENSIONS_INVALID")
  eq(p.lastError.message, previewModule.IOS_TEXTS.DECODE_UNSUPPORTED)
  local p2, io2 = manualFixture()
  assert(p2:startFile(contact(2), "/tmp/nan2.png"))
  io2.decodeRequests[1].callback({ output = "/tmp/nan2-src.png", width = 640, height = "x" })
  eq(p2.status, "error")
  eq(p2.lastError.code, "IOS_DIMENSIONS_INVALID")
end)

test("synchroniczna odmowa dekodu bez obiektu bledu przechodzi surowo", function()
  -- MP-05/5: wejscie odrzucone synchronicznie z err=nil (1:1 ze
  -- starym kontraktem portu): finishError ustawia status, lastError
  -- zostaje nil; brak podgladu = zadne odpychanie RETRY.
  local p, io = manualFixture()
  io.decodeOk = false; io.decodeError = nil
  local ok, err = p:startFile(contact(2), "/tmp/refused.png")
  eq(ok, nil); eq(err, nil)
  eq(p.status, "error")
  eq(p.lastError, nil)
  eq(#io.decodeRequests, 1)

  -- MP-05/5: blad asynchroniczny bez kodu tez przechodzi surowo (stary
  -- kontrakt portu): finishError dostaje pusty obiekt, wiec lastError
  -- nie dostaje sztucznego kodu DECODE_FAILED.
  local p2, io2 = manualFixture()
  assert(p2:startFile(contact(2), "/tmp/raw-err.png"))
  io2.decodeRequests[1].callback(nil, {})
  eq(p2.status, "error")
  eq(type(p2.lastError), "table")
  eq(p2.lastError.code, nil, "surowy blad bez kodu nie jest opakowywany")
end)

return function()
  for _, t in ipairs(tests) do t.fn(); print("PASS ios-preview/" .. t.name) end
  print("IOS PREVIEW OK: " .. #tests .. " grup")
end
