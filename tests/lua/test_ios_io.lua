-- F7: produkcyjny adapter IoS nad runtime:run, bez bezposredniego spawnu.
package.path = "./src/?.lua;./src/?/init.lua;" .. package.path
local okModule, iosIo = pcall(require, "arkszept.ios_io")
assert(okModule, "brak produkcyjnego adaptera src/arkszept/ios_io.lua")

local tests = {}
local function test(name, fn) tests[#tests + 1] = { name = name, fn = fn } end
local function eq(a, b, msg)
  assert(a == b, (msg or "rownosc") .. ": " .. tostring(a) .. " ~= " .. tostring(b))
end
local function joined(a) return table.concat(a, "|") end

local function getUpvalue(fn, name)
  local index = 1
  while true do
    local current, value = debug.getupvalue(fn, index)
    if not current then error("brak zaleznosci " .. name) end
    if current == name then return value end
    index = index + 1
  end
end

local function withOpen(open, action)
  local old = io.open
  io.open = open
  local ok, err = pcall(action)
  io.open = old
  if not ok then error(err) end
end

local function fixture(capabilities, extra)
  local f = { calls = {}, removed = {}, writes = {}, capabilities = capabilities or {
    webp = true, avif = true, clipboard = true,
  } }
  f.runtime = { capabilities = f.capabilities }
  function f.runtime:supports(name) return self.capabilities[name] == true end
  function f.runtime:run(args, options, callback)
    local handle = { cancelled = false, args = args, options = options, callback = callback }
    function handle:cancel(reason) self.cancelled = reason or true end
    f.calls[#f.calls + 1] = handle
    return handle
  end
  local deps = {
    runtime = f.runtime,
    directory = "/profil/arkszept/ios",
    nextSession = (function() local n = 0; return function()
      n = n + 1; return "ios-" .. n
    end end)(),
    writeFile = function(path, bytes)
      f.writes[#f.writes + 1] = { path = path, bytes = bytes }; return true
    end,
    removeFile = function(path) f.removed[#f.removed + 1] = path; return true end,
  }
  for k, v in pairs(extra or {}) do deps[k] = v end
  f.io = iosIo.new(deps)
  return f
end

test("decode pliku uzywa kanonicznego PNG i wlasciwego runtime", function()
  local f = fixture()
  local got = {}
  assert(f.io:decode({ input = "/wejscie/zdjecie.jpg" }, function(data, err)
    got.data, got.err = data, err
  end))
  eq(f.io.state, "processing")
  eq(joined(f.calls[1].args), "image|decode|--input|/wejscie/zdjecie.jpg|--output|/profil/arkszept/ios/ios-1-decoded.png")
  eq(f.calls[1].options.operation, "image.decode")
  eq(f.calls[1].options.timeout, 45)
  f.calls[1].callback({ ok = true, data = {
    output = "/profil/arkszept/ios/ios-1-decoded.png", width = 1200, height = 800,
  } })
  eq(f.io.state, "idle"); eq(got.err, nil)
  eq(got.data.width, 1200); eq(got.data.output, "/profil/arkszept/ios/ios-1-decoded.png")
end)

test("decode bajtow zapisuje wejscie tymczasowe i sprzata je po wyniku", function()
  local f = fixture()
  assert(f.io:decode({ bytes = { 137, 80, 78, 71 } }, function() end))
  eq(f.writes[1].path, "/profil/arkszept/ios/ios-1-input.bin")
  eq(joined(f.calls[1].args), "image|decode|--input|/profil/arkszept/ios/ios-1-input.bin|--output|/profil/arkszept/ios/ios-1-decoded.png")
  f.calls[1].callback({ ok = true, data = { output = "/profil/arkszept/ios/ios-1-decoded.png" } })
  eq(f.removed[1], "/profil/arkszept/ios/ios-1-input.bin")
end)

test("encode AVIF i WebP zawsze wskazuje oryginalny decode", function()
  local f = fixture()
  assert(f.io:encode({ input = "/tmp/decoded.png", format = 3,
    maxDim = 1024, quality = 40, gray = false }, function() end))
  eq(joined(f.calls[1].args), "image|encode|--input|/tmp/decoded.png|--format|avif|--max-dim|1024|--quality|40|--gray|false|--output|/profil/arkszept/ios/ios-1.avif")
  eq(f.calls[1].options.operation, "image.encode")
  eq(f.calls[1].options.timeout, 90)
  f.calls[1].callback({ ok = true, data = { output = "/profil/arkszept/ios/ios-1.avif" } })
  assert(f.io:encode({ input = "/tmp/decoded.png", format = 0,
    maxDim = 640, quality = 30, gray = true }, function() end))
  eq(joined(f.calls[2].args), "image|encode|--input|/tmp/decoded.png|--format|webp|--max-dim|640|--quality|30|--gray|true|--output|/profil/arkszept/ios/ios-2.webp")
end)

test("brak capabilities i BUSY nie uruchamiaja kolejnego procesu", function()
  local f = fixture({ webp = true })
  local ok, err = f.io:encode({ input = "/tmp/d.png", format = 3 }, function() end)
  eq(ok, nil); eq(err.code, "CODEC_UNAVAILABLE"); eq(#f.calls, 0)
  f = fixture()
  assert(f.io:decode({ input = "/tmp/a.png" }, function() end))
  local second; second, err = f.io:decode({ input = "/tmp/b.png" }, function() end)
  eq(second, nil); eq(err.code, "BUSY"); eq(#f.calls, 1)
end)

test("blad kodowania wraca do idle i pozwala ponowic", function()
  local f = fixture()
  local got = {}
  assert(f.io:encode({ input = "/tmp/d.png", format = 0 }, function(data, err)
    got.data, got.err = data, err
  end))
  f.calls[1].callback(nil, { code = "ENCODE_FAILED", message = "za duzy obraz" })
  eq(f.io.state, "idle"); eq(got.data, nil); eq(got.err.code, "ENCODE_FAILED")
  assert(f.io:encode({ input = "/tmp/d.png", format = 0 }, function() end))
  eq(#f.calls, 2)
end)

test("schowek korzysta z tego samego kanonicznego decode", function()
  local f = fixture()
  assert(f.io:clipboard(function() end))
  eq(joined(f.calls[1].args), "clipboard|read|--kind|image|--output|/profil/arkszept/ios/ios-1-clipboard.png")
  eq(f.calls[1].options.operation, "clipboard.read")
  eq(f.calls[1].options.timeout, 20)
  f.calls[1].callback({ ok = true, data = { output = "/profil/arkszept/ios/ios-1-clipboard.png" } })
  eq(f.io.state, "idle")
end)

test("anulowanie zabija aktywny proces, uniewaznia callback i zwalnia pliki", function()
  local f = fixture()
  local callbacks = 0
  assert(f.io:decode({ bytes = { 1, 2, 3 } }, function() callbacks = callbacks + 1 end))
  local stale = f.calls[1]
  eq(f.io:cancel("preview-cancel"), true)
  eq(stale.cancelled, "preview-cancel"); eq(f.io.state, "idle")
  stale.callback({ ok = true, data = { output = "/tmp/za-pozno.png" } })
  eq(callbacks, 0, "pozny callback nie wskrzesza operacji")
  assert(#f.removed >= 2, "wejscie i wyjscie tymczasowe posprzatane")
  assert(f.io:decode({ input = "/tmp/nowy.png" }, function() end))
  eq(#f.calls, 2)
end)

test("domyslny zapis obsluguje bajty, pusty wynik i bledy pliku", function()
  local writeFile = getUpvalue(iosIo.new, "defaultWrite")
  local data, err = writeFile("/nie/istnieje/katalog/plik", "x")
  eq(data, nil); eq(err, "nie mozna zapisac pliku")
  local written, closes = {}, 0
  local function open()
    return {
      write = function(self, bytes) written[#written + 1] = bytes end,
      close = function() closes = closes + 1 end,
    }
  end
  withOpen(open, function()
    assert(writeFile("/kontrolny", "A\0B")); eq(written[#written], "A\0B")
    assert(writeFile("/kontrolny", nil)); eq(written[#written], "")
    assert(writeFile("/kontrolny", {})); eq(written[#written], "")
    assert(writeFile("/kontrolny", { 65, 0, 66 })); eq(written[#written], "A\0B")
  end)
  eq(closes, 4)
  withOpen(function()
    return {
      write = function() error("zapis odrzucony") end,
      close = function() error("zamkniecie odrzucone") end,
    }
  end, function()
    local ok, writeErr = writeFile("/kontrolny", "x")
    eq(ok, nil); assert(tostring(writeErr):match("zapis odrzucony"))
  end)
end)

test("publiczne decode uzywa domyslnego zapisu", function()
  local written = {}
  local runtime = { supports = function() return true end }
  function runtime:run(args, options, callback)
    return { args = args, options = options, callback = callback }
  end
  local adapter = iosIo.new({ runtime = runtime, directory = "/kontrolny" })
  withOpen(function()
    return {
      write = function(self, bytes) written[#written + 1] = bytes end,
      close = function() end,
    }
  end, function()
    assert(adapter:decode({ bytes = { 65, 0, 66 } }))
  end)
  eq(joined(written), "A\0B")
  adapter._active.handle.callback({ data = { output = "/kontrolny/ios-1-decoded.png" } })
  eq(adapter.state, "idle")
end)

test("domyslny odczyt zwraca bajty i odrzuca bledne wyniki", function()
  local readFile = getUpvalue(iosIo.new, "defaultRead")
  eq(readFile("/nie/istnieje/katalog/plik"), nil)
  withOpen(function()
    return { read = function() error("odczyt odrzucony") end, close = function() end }
  end, function() eq(readFile("/kontrolny"), nil) end)
  withOpen(function()
    return { read = function() return 42 end, close = function() error("ignorowane") end }
  end, function() eq(readFile("/kontrolny"), nil) end)
  withOpen(function()
    return { read = function() return "" end, close = function() end }
  end, function() eq(#readFile("/kontrolny"), 0) end)
  withOpen(function()
    return { read = function() return "A\0B" end, close = function() end }
  end, function() eq(joined(readFile("/kontrolny")), "65|0|66") end)
end)

test("zaleznosci domyslne i pomocnicze puste sciezki", function()
  local ok, err = pcall(iosIo.new)
  eq(ok, false); assert(tostring(err):match("runtime wymagany"))
  ok, err = pcall(iosIo.new, "niepoprawne")
  eq(ok, false); assert(tostring(err):match("runtime wymagany"))
  local runtime = { supports = function() return true end }
  function runtime:run(args, options, callback)
    return { args = args, options = options, callback = callback }
  end
  local io = iosIo.new({ runtime = runtime, directory = "/profil/ios///" })
  assert(io:clipboard(function() end))
  eq(io.session, "ios-1")
  local handle = io._active.handle
  eq(handle.options.session, "ios-1")
  eq(handle.args[#handle.args], "/profil/ios/ios-1-clipboard.png")
  handle.callback({ data = { output = handle.args[#handle.args] } })
  eq(io.state, "idle")
  local remove = getUpvalue(io.cleanup, "remove")
  local removeFile = getUpvalue(remove, "removeFile")
  eq(removeFile(nil), true)
  eq(removeFile("/nie/istnieje/kontrolny"), true)
  remove(nil)
  local begin = getUpvalue(io.decode, "begin")
  local own = getUpvalue(begin, "own")
  eq(own(nil), nil); eq(own("/kontrolny"), "/kontrolny")
  remove("/kontrolny")
end)

test("cleanup usuwa wlasne sciezki w stalej kolejnosci", function()
  local f = fixture()
  local begin = getUpvalue(f.io.decode, "begin")
  local own = getUpvalue(begin, "own")
  own("/z"); own("/a"); own("/m")
  eq(f.io:cleanup(), true)
  eq(joined(f.removed), "/a|/m|/z")
  eq(next(f.io._owned), nil)
end)

test("begin rozwiaza stale i funkcje oraz obsluguje puste listy", function()
  local f = fixture()
  local begin = getUpvalue(f.io.decode, "begin")
  assert(begin({}, {}, {
    "/staly-wynik", function(session) return "/" .. session .. "-funkcyjny-wynik" end,
  }, {
    "/staly-tymczasowy", function(session) return "/" .. session .. "-funkcyjny-tymczasowy" end,
  }))
  local handle = f.calls[1]
  eq(handle.options.session, "ios-1")
  eq(handle.options.operation, nil)
  handle.callback({ data = { output = "/staly-wynik" } })
  eq(f.io.state, "idle")
  assert(begin({}, {}, {}, {}))
  eq(f.calls[2].options.session, "ios-2")
  f.calls[2].callback(nil, nil)
  eq(f.io.error.code, "IOS_FAILED")
  eq(f.io.state, "idle")
end)

test("finish odrzuca powtorki i obca aktywna operacje", function()
  local f = fixture()
  local callbacks = 0
  assert(f.io:decode({ input = "/wejscie" }, function() callbacks = callbacks + 1 end))
  local handle = f.calls[1]
  local active = f.io._active
  handle.callback({ data = { ok = true } })
  f.io._active = active
  handle.callback({ data = { ok = true } })
  f.io._active = nil
  eq(callbacks, 1)
  assert(f.io:decode({ input = "/drugie" }, function() callbacks = callbacks + 1 end))
  handle = f.calls[2]
  active = f.io._active
  f.io._active = {}
  handle.callback({ data = { ok = true } })
  eq(callbacks, 1)
  f.io._active = active
  f.io:cancel("koniec")
  handle.callback({ data = { ok = true } })
  eq(callbacks, 1)
end)

test("begin bez callbacku konczy sukces i blad", function()
  local f = fixture()
  local begin = getUpvalue(f.io.decode, "begin")
  assert(begin({ "x" }, {}, {}, {}))
  f.calls[1].callback({ data = { value = 1 } })
  eq(f.io.error, nil)
  assert(begin({ "x" }, {}, {}, {}))
  f.calls[2].callback(nil, nil)
  eq(f.io.error.code, "IOS_FAILED")
  assert(begin({ "x" }, {}, {}, {}))
  f.calls[3].callback(nil, { code = "KONTROLNY", message = "blad" })
  eq(f.io.error.code, "KONTROLNY")
end)

test("blad wyniku decode usuwa wejscie i wyjscie", function()
  local f = fixture()
  local got = {}
  assert(f.io:decode({ bytes = { 1, 2 } }, function(data, err)
    got.data, got.err = data, err
  end))
  f.calls[1].callback(nil, { code = "DECODE_FAILED", message = "odrzucony" })
  eq(got.data, nil); eq(got.err.code, "DECODE_FAILED")
  eq(joined(f.removed), "/profil/arkszept/ios/ios-1-input.bin|/profil/arkszept/ios/ios-1-decoded.png")
  eq(next(f.io._owned), nil)
end)

test("brak procesu zachowuje blad runtime i domyslny SPAWN", function()
  for _, mode in ipairs({ "runtime", "spawn", "synchroniczny" }) do
    local callbacks = 0
    local runtime = { supports = function() return true end }
    function runtime:run(args, options, callback)
      if mode == "runtime" then return nil, { code = "RUNTIME", message = "odrzucony" } end
      if mode == "spawn" then return nil, nil end
      callback({ data = { output = options.session } })
      return nil
    end
    local io = iosIo.new({ runtime = runtime, directory = "/kontrolny" })
    local ok, err = io:clipboard(function(data, failure)
      callbacks = callbacks + 1
      if failure then eq(failure.code, mode == "runtime" and "RUNTIME" or "SPAWN") end
    end)
    if mode == "synchroniczny" then
      eq(ok, true); eq(err, nil); eq(callbacks, 1)
    else
      eq(ok, nil); eq(err.code, mode == "runtime" and "RUNTIME" or "SPAWN")
      eq(callbacks, 1)
    end
    eq(io.state, "idle"); eq(io._active, nil)
  end
end)

test("decode sprawdza opcje, capabilities i typ wejscia", function()
  local f = fixture({ webp = false, avif = false })
  local ok, err = f.io:decode({ input = "/x" })
  eq(ok, nil); eq(err.code, "DECODE_UNAVAILABLE")
  f = fixture({ webp = false, avif = true })
  ok, err = f.io:decode(nil)
  eq(ok, nil); eq(err.code, "INVALID_DATA")
  ok, err = f.io:decode("niepoprawne")
  eq(ok, nil); eq(err.code, "INVALID_DATA")
  ok, err = f.io:decode({ bytes = "nie-tablica" })
  eq(ok, nil); eq(err.code, "INVALID_DATA")
  ok, err = f.io:decode({ input = 42, bytes = { 1, 2 } })
  eq(ok, nil); eq(err.code, "INVALID_DATA")
  assert(f.io:decode({ input = "/jawnie", bytes = { 1, 2 } }))
  eq(#f.writes, 0)
end)

test("decode opakowuje blad zapisu z powodem i bez powodu", function()
  for _, withReason in ipairs({ true, false }) do
    local f = fixture(nil, { writeFile = function()
      if withReason then return nil, "kontrolny zapis" end
      return nil, nil
    end })
    local got = {}
    local ok, err = f.io:decode({ bytes = { 1, 2 } }, function(data, failure)
      got.data, got.err = data, failure
    end)
    eq(ok, nil); eq(err.code, "WRITE_FAILED")
    if withReason then assert(err.message:match("kontrolny zapis"))
    else assert(err.message:match("nie mozna zapisac wejscia IoS")) end
    eq(got.data, nil); eq(got.err, err)
    eq(f.io.state, "idle"); eq(f.io._active, nil); eq(f.io.session, nil)
    eq(#f.calls, 0); eq(#f.removed, 0)
  end
  local f = fixture(nil, { writeFile = function() return nil, "bez callbacku" end })
  local ok, err = f.io:decode({ bytes = { 1 } })
  eq(ok, nil); eq(err.code, "WRITE_FAILED")
  f = fixture()
  f.runtime.run = function() error("runtime odrzucony") end
  local callbackError
  ok, err = f.io:decode({ input = "/wejscie" }, function(data, failure)
    callbackError = failure
  end)
  eq(ok, nil); eq(err.code, "WRITE_FAILED")
  assert(err.message:match("runtime odrzucony")); eq(callbackError, err)
  eq(f.io.state, "idle"); eq(f.io._active, nil); eq(f.io.session, nil)
  eq(joined(f.removed), "/profil/arkszept/ios/ios-1-decoded.png")
end)

test("encode odrzuca nieznany format, brak codeca i niepoprawny PNG", function()
  local f = fixture()
  for _, format in ipairs({ "nieznany", 99 }) do
    local ok, err = f.io:encode({ input = "/x.png", format = format })
    eq(ok, nil); eq(err.code, "CODEC_UNAVAILABLE")
  end
  local ok, err = f.io:encode({ input = "/x.png" })
  eq(ok, nil); eq(err.code, "CODEC_UNAVAILABLE")
  f = fixture({ avif = false })
  ok, err = f.io:encode({ input = "/x.png", format = 3 })
  eq(ok, nil); eq(err.code, "CODEC_UNAVAILABLE")
  f = fixture()
  ok, err = f.io:encode(nil)
  eq(ok, nil); eq(err.code, "CODEC_UNAVAILABLE")
  for _, options in ipairs({ "niepoprawne", { format = 0 }, { format = 0, input = 42 }, { format = 0, input = "" } }) do
    ok, err = f.io:encode(options)
    eq(ok, nil); eq(err.code, type(options) == "table" and "INVALID_DATA" or "CODEC_UNAVAILABLE")
  end
end)

test("encode stosuje domyslne parametry i wynik odczytu bajtow", function()
  local ios = require("arkszept.ios")
  local reads = 0
  local f = fixture(nil, { readFile = function(path)
    reads = reads + 1; eq(path, "/profil/arkszept/ios/ios-1.webp"); return { 0, 1, 255 }
  end })
  local got = {}
  assert(f.io:encode({ input = "/x.png", format = "0" }, function(data, err)
    got.data, got.err = data, err
  end))
  local args = f.calls[1].args
  eq(args[8], tostring(ios.IMAGE_MAX_DIM)); eq(args[10], "30"); eq(args[12], "false")
  f.calls[1].callback({ data = { output = "/profil/arkszept/ios/ios-1.webp" } })
  eq(reads, 1); eq(joined(got.data.bytes), "0|1|255"); eq(got.err, nil)
  f = fixture(nil, { readFile = function() return "nie-tablica" end })
  assert(f.io:encode({ input = "/x.png", format = 0 }, function(data, err)
    got.data, got.err = data, err
  end))
  f.calls[1].callback({ data = { output = "/profil/arkszept/ios/ios-2.webp" } })
  eq(got.data, nil); eq(got.err.code, "READ_FAILED")
  assert(f.io:encode({ input = "/x.png", format = 0 }))
  f.calls[2].callback({ data = { width = 10 } })
  eq(f.io.state, "idle")
end)

test("clipboard i cancel maja sciezki bez obslugi i bez procesu", function()
  local f = fixture({ clipboard = false })
  local ok, err = f.io:clipboard()
  eq(ok, nil); eq(err.code, "CLIPBOARD_UNAVAILABLE")
  eq(f.io:cancel(), true)
  f.capabilities.clipboard = true
  local reason
  f.runtime.run = function()
    return { cancel = function(self, value) reason = value; error("anulowanie odrzucone") end }
  end
  assert(f.io:clipboard())
  eq(f.io:cancel(), true); eq(reason, "cancel")
  f.runtime.run = function() return { cancel = true } end
  assert(f.io:clipboard())
  eq(f.io:cancel("reczne"), true)
  f.runtime.run = function() return nil, { code = "STOP", message = "stop" } end
  ok, err = f.io:clipboard()
  eq(ok, nil); eq(err.code, "STOP")
  eq(f.io:cancel(), true)
end)

test("decode odrzuca pusty plik wejsciowy kanonicznym kodem normy", function()
  -- MP-05/5 D1: walidacja wejscia 1:1 z norma (ios.js
  -- validateImageInputBytes) — pusty plik nie startuje procesu helpera.
  local f = fixture(nil, { fileSize = function() return 0 end })
  local fired = false
  local ok, err = f.io:decode({ input = "/pusty.png" }, function()
    fired = true
  end)
  eq(ok, nil); eq(err.code, "IOS_INPUT_EMPTY")
  eq(fired, false, "callback nie jest wywolywany przy odmowie wejscia")
  eq(#f.calls, 0, "pusty plik nie uruchamia helpera")
end)

test("decode odrzuca plik ponad 32 MiB kanonicznym kodem normy", function()
  -- MP-05/5 D1: przekroczenie 32 MiB (IMAGE_INPUT_MAX_BYTES) odmawia
  -- przed uruchomieniem procesu; granica 32 MiB dokladnie przechodzi.
  local f = fixture(nil, { fileSize = function() return 33554433 end })
  local ok, err = f.io:decode({ input = "/duzy.png" })
  eq(ok, nil); eq(err.code, "IOS_INPUT_TOO_LARGE")
  eq(#f.calls, 0)
  local edge = fixture(nil, { fileSize = function() return 33554432 end })
  assert(edge.io:decode({ input = "/granica.png" }))
  eq(#edge.calls, 1, "dokladnie 32 MiB przechodzi do dekodowania")
  local small = fixture(nil, { fileSize = function() return 1 end })
  assert(small.io:decode({ input = "/minimalny.png" }))
  eq(#small.calls, 1)
end)

test("decode bez mozliwosci stat pomija walidacje rozmiaru", function()
  -- MP-05/5 D1: stat niemozliwy (fileSize zwraca nil) = brak wiedzy
  -- o rozmiarze; fail-open, dekoder rozstrzyga sam (guard realny).
  local f = fixture(nil, { fileSize = function() return nil end })
  assert(f.io:decode({ input = "/nieznany.png" }))
  eq(#f.calls, 1)
  local noDep = fixture()
  assert(noDep.io:decode({ input = "/bez-dep.png" }))
  eq(#noDep.calls, 1)
end)

test("decode z pustymi bajtami odrzuca bez zapisu pliku tymczasowego", function()
  -- MP-05/5 D1: sciezka bajtowa (schowek/zrodlo RAM) waliduje dlugosc
  -- znana z tabeli, bez materializacji pliku wejsciowego.
  local f = fixture()
  local ok, err = f.io:decode({ bytes = {} })
  eq(ok, nil); eq(err.code, "IOS_INPUT_EMPTY")
  eq(#f.writes, 0, "puste wejscie nie zapisuje pliku tymczasowego")
end)

test("decode z domyslnym pomiarem rozmiaru uzywa seek na pliku", function()
  -- MP-05/5 D1: bez dep fileSize adapter sam mierzy seek("end");
  -- prawdziwy plik tymczasowy = sciezka istnieje, wiec pomiar wraca
  -- liczbe, a 0 bajtow odmawia kanonicznym kodem przed startem helpera.
  local tmp = os.tmpname()
  local handle = assert(io.open(tmp, "wb")); handle:write("123456"); handle:close()
  local f = fixture()
  assert(f.io:decode({ input = tmp }))
  eq(#f.calls, 1, "znany rozmiar przechodzi do dekodowania")
  local empty = os.tmpname()
  local h2 = assert(io.open(empty, "wb")); h2:close()
  local f2 = fixture()
  local ok, err = f2.io:decode({ input = empty })
  eq(ok, nil); eq(err.code, "IOS_INPUT_EMPTY")
  eq(#f2.calls, 0, "pusty plik na dysku nie uruchamia helpera")
  os.remove(tmp); os.remove(empty)
end)

test("decode ze stat rzucajacym wyjatkiem pomija walidacje rozmiaru", function()
  -- MP-05/5 D1: pcall(fileSize) = false (np. uprawnienia katalogu)
  -- traktujemy jak brak wiedzy: fail-open, helper rozstrzyga sam.
  local f = fixture(nil, { fileSize = function() error("stat niedostepny") end })
  assert(f.io:decode({ input = "/niedostepny.png" }))
  eq(#f.calls, 1, "wyjatek stat nie blokuje dekodowania")
end)

return function()
  for _, t in ipairs(tests) do t.fn(); print("PASS ios-io/" .. t.name) end
  print("IOS IO OK: " .. #tests .. " grup")
end
