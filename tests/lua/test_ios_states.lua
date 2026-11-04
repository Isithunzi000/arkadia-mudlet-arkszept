-- Fala 3: maszyna stanow IoS + rung-0 (prowizorka WebP 480/q30) 1:1 z norma
-- (dg 4.0.25 ios_state.js + index.ts:7401-7430, 7479-7485, 7528-7541,
-- 7644-7650, 7726-7743). RED udowodniony lokalnie: stary kod nie ma
-- statusu "provisional", zdrowego snapshot(), semantyki grayRecalc.
local okModule, previewModule = pcall(require, "arkszept.ios_preview")
local tests = {}
local function test(name, fn) tests[#tests + 1] = { name = name, fn = fn } end
local function eq(a, b, msg)
  if a ~= b then error((msg or "eq") .. ": oczekiwano " .. tostring(b)
    .. ", jest " .. tostring(a), 2) end
end

local TEXTS = previewModule.IOS_TEXTS
local AVIF_CAPS = 6   -- bit2 = 1 -> format AVIF (finalny)
local WEBP_CAPS = 2   -- bit2 = 0 -> format WebP

local function contact(caps, channel)
  return { name = "Peer", machine = { peerCaps = caps,
    session = { active = true } }, channel = channel or "szept",
    dative = "peerowi", genitive = "peera", history = {} }
end

-- io z odlozonymi odpowiedziami encode: test steruje kolejnoscia.
local function deferredIo()
  local io = { calls = {}, decodes = 0, sourceDecodes = 0, encodes = 0,
               pending = {}, lastWire = nil }
  function io:decode(options, callback)
    self.decodes = self.decodes + 1
    self.calls[#self.calls + 1] = { kind = "decode", options = options }
    if options.input and string.find(options.input, "/tmp/ios-wire-", 1, true) then
      local wire = self.lastWire
      callback({ output = options.input .. "-preview.png",
        width = wire.width, height = wire.height })
    else
      self.sourceDecodes = self.sourceDecodes + 1
      callback({ output = "/tmp/ios-original-decoded.png",
        width = 1200, height = 800 })
    end
    return true
  end
  function io:encode(options, callback)
    self.encodes = self.encodes + 1
    self.calls[#self.calls + 1] = { kind = "encode", options = options }
    self.pending[#self.pending + 1] = { options = options, callback = callback }
    return true
  end
  function io:cancel(reason) self.cancelled = reason or true; return true end
  function io:cleanup() self.cleaned = (self.cleaned or 0) + 1; return true end
  -- Odpowiedz na pierwszy oczekujacy encode: size bajtow albo blad.
  function io:answer(size, err)
    local item = table.remove(self.pending, 1)
    if not item then error("brak oczekujacego encode", 2) end
    if err then item.callback(nil, err); return end
    local index = self.encodes - #self.pending
    local bytes = {}
    for i = 1, size do bytes[i] = (index + i) % 256 end
    self.lastWire = { output = "/tmp/ios-wire-" .. index, bytes = bytes,
      width = math.min(1200, item.options.maxDim),
      height = math.min(800, item.options.maxDim),
      quality = item.options.quality, maxDim = item.options.maxDim }
    item.callback(self.lastWire)
  end
  return io
end

local function fixture(io, extra)
  local previews = {}
  local deps = { io = io,
    send = function(c, image)
      return { ok = true, entry = { image = image }, contact = c }
    end,
  }
  for k, v in pairs(extra or {}) do deps[k] = v end
  local controller = previewModule.new(deps)
  local onDone = function(preview, err)
    previews[#previews + 1] = { preview = preview, err = err }
  end
  return controller, previews, onDone
end

test("rung-0: AVIF publikuje prowizorke WebP 480/q30, final ja zastepuje", function()
  local io = deferredIo()
  local p, previews, onDone = fixture(io)
  assert(p:startFile(contact(AVIF_CAPS), "/tmp/zdjecie.png", onDone))
  eq(p.status, "processing")
  eq(io.pending[1].options.format, 0, "rung-0 = WebP")
  eq(io.pending[1].options.maxDim, 480); eq(io.pending[1].options.quality, 30)
  eq(io.pending[1].options.input, "/tmp/ios-original-decoded.png")
  io:answer(500)
  eq(p.status, "provisional", "publikacja prowizorki przed drabinka finalna")
  local prov = p.preview
  eq(prov.provisional, true)
  eq(prov.format, 0); eq(prov.maxDim, 480); eq(prov.quality, 30)
  eq(prov.width, 480); eq(prov.height, 320, "skala 480/1200 = 0.4")
  eq(#prov.bytes, 500)
  eq(previews[1].preview, prov, "onDone z prowizorka dla UI")
  eq(io.pending[1].options.format, 3, "drabinka finalna = AVIF")
  eq(io.pending[1].options.maxDim, 1024)
  io:answer(1000)
  eq(p.status, "ready")
  eq(p.preview.provisional, nil, "final nigdy nie jest prowizorka")
  eq(p.preview.format, 3); eq(p.preview.maxDim, 1024); eq(p.preview.quality, 40)
  eq(p.preview.width, 1024); eq(p.preview.height, 800)
  eq(previews[2].preview, p.preview, "onDone z finalem")
end)

test("WebP finalny: bez prowizorki, prosto do ready (1:1 z norma)", function()
  local io = deferredIo()
  local p, previews, onDone = fixture(io)
  assert(p:startFile(contact(WEBP_CAPS), "/tmp/zdjecie.jpg", onDone))
  eq(io.pending[1].options.format, 0)
  eq(io.pending[1].options.maxDim, 640, "pierwszy preset WebP, nie rung-0")
  io:answer(1000)
  eq(p.status, "ready")
  eq(p.preview.format, 0); eq(p.preview.maxDim, 640)
  for _, entry in ipairs(previews) do
    eq(entry.preview.provisional, nil, "zaden onDone nie byl prowizorka")
  end
end)

test("sierota prowizorki: nowy pick uniewaznia publikacje starego rung-0", function()
  local io = deferredIo()
  local p = fixture(io)
  assert(p:startFile(contact(AVIF_CAPS), "/tmp/pierwszy.png"))
  assert(p:startFile(contact(AVIF_CAPS), "/tmp/drugi.png"))
  io:answer(500) -- stary rung-0 (obca generacja): w koszu
  eq(p.preview, nil, "sierota nie opublikuje prowizorki")
  io:answer(600) -- nowy rung-0: publikuje
  eq(p.status, "provisional")
  eq(#p.preview.bytes, 600)
end)

test("prowizorka best-effort: awaria encode nie blokuje drabinki", function()
  local io = deferredIo()
  local p = fixture(io)
  assert(p:startFile(contact(AVIF_CAPS), "/tmp/zdjecie.png"))
  io:answer(nil, { code = "ENCODE_FAILED", message = "brak pamieci" })
  eq(p.status, "processing", "drabinka jedzie dalej")
  eq(io.pending[1].options.format, 3)
  io:answer(1000)
  eq(p.status, "ready"); eq(p.preview.format, 3)
end)

test("caption na prowizorce jest dozwolony i final go przejmuje (B6)", function()
  local io = deferredIo()
  local p = fixture(io)
  assert(p:startFile(contact(AVIF_CAPS), "/tmp/zdjecie.png"))
  io:answer(500)
  eq(p.status, "provisional")
  assert(p:setCaption("gory"))
  eq(p.preview.caption, "gory")
  eq(p.preview.captionBytes, 4)
  io:answer(1000)
  eq(p.status, "ready")
  eq(p.preview.caption, "gory", "final przejmuje podpis z prowizorki")
  eq(p.preview.captionBytes, 4)
end)

test("wysylka z prowizorki twarde zablokowana notka kontraktowa; snapshot zamrozony", function()
  local io = deferredIo()
  local sent = {}
  local p = fixture(io, { send = function(c, image)
    sent[#sent + 1] = image
    return { ok = true }
  end })
  assert(p:startFile(contact(AVIF_CAPS), "/tmp/zdjecie.png"))
  io:answer(500)
  eq(p.status, "provisional")
  local ok, err = p:send()
  eq(ok, nil); eq(#sent, 0)
  eq(err.message, TEXTS.FULL_PENDING, "kontrakt: Poczekaj na obraz pelnej jakosci")
  eq(p:snapshot(), nil, "migawka tylko z GOTOWY")
  io:answer(1000)
  eq(p.status, "ready")
  local snap = p:snapshot()
  assert(snap)
  snap.bytes[1] = 0; snap.caption = "zmiana"
  eq(p.preview.caption, "", "mutacja migawki nie rusza stanu kontrolera")
  assert(p:send()); eq(#sent, 1)
end)

test("re-enkod szarosci: stary final zostaje, no-op tego samego celu, publikacja podmienia", function()
  local io = deferredIo()
  local saved = nil
  local p = fixture(io, { saveGray = function(v) saved = v end })
  assert(p:startFile(contact(AVIF_CAPS), "/tmp/zdjecie.png"))
  io:answer(500); io:answer(1000)
  eq(p.status, "ready")
  assert(p:setCaption("tatry"))
  local oldFinal = p.preview
  local encodesBefore = io.encodes
  assert(p:setGray(true))
  eq(p.status, "ready", "stary final zostaje na ekranie (stan GOTOWY z encoding)")
  eq(p.encoding, true, "wysylka zablokowana flaga encoding jak w normie")
  eq(p.grayRecalc, true)
  eq(p.preview, oldFinal, "stary final zostaje na ekranie")
  eq(p.preview.gray, false)
  eq(p.preview.caption, "tatry", "podpis zachowany w trakcie przeliczania")
  eq(saved, nil, "persist szarosci dopiero po sukcesie (lustro normy)")
  eq(io.encodes, encodesBefore + 1, "jedna drabinka w toku")
  local again = p:setGray(true)
  eq(again, true)
  eq(io.encodes, encodesBefore + 1, "ten sam cel = no-op maszyny (B5)")
  eq(io.pending[1].options.gray, true)
  eq(io.pending[1].options.format, 3)
  io:answer(1000)
  eq(p.status, "ready")
  eq(p.grayRecalc, false)
  eq(p.preview.gray, true)
  eq(p.preview.caption, "tatry")
  eq(saved, true)
  assert(p.preview ~= oldFinal, "nowy final zastapil stary")
end)

test("porazka re-enkodu: stary final zachowany, RETRY_KEEP_LAST, cel przywrocony", function()
  local io = deferredIo()
  local p = fixture(io)
  assert(p:startFile(contact(AVIF_CAPS), "/tmp/zdjecie.png"))
  io:answer(500); io:answer(1000)
  local oldFinal = p.preview
  assert(p:setGray(true))
  while io.pending[1] do io:answer(20000) end
  eq(p.status, "ready", "powrot do spokojnego GOTOWY ze starym finalem")
  eq(p.preview, oldFinal)
  eq(p.grayRecalc, false)
  eq(p.lastError.message, TEXTS.RETRY_KEEP_LAST)
  local encodesBefore = io.encodes
  assert(p:setGray(true))
  eq(io.encodes, encodesBefore + 1, "ponowna proba startuje nowa drabine")
end)

test("porazka pierwszej drabinki z prowizorka: drop do pustki, RETRY_DROP", function()
  local io = deferredIo()
  local p = fixture(io)
  assert(p:startFile(contact(AVIF_CAPS), "/tmp/zdjecie.png"))
  io:answer(500)
  eq(p.status, "provisional")
  while io.pending[1] do io:answer(20000) end
  eq(p.status, "error")
  eq(p.preview, nil, "prowizorka odrzucona bez finalu (1:1 z fail() normy)")
  eq(p.lastError.message, TEXTS.RETRY_DROP)
end)

return function()
  for _, t in ipairs(tests) do t.fn(); print("PASS ios-states/" .. t.name) end
  print("IOS STATES OK: " .. #tests .. " grup")
end
