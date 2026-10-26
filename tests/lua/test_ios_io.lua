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

return function()
  for _, t in ipairs(tests) do t.fn(); print("PASS ios-io/" .. t.name) end
  print("IOS IO OK: " .. #tests .. " grup")
end
