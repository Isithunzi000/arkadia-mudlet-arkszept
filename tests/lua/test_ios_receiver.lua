-- F7: odbior AVIF/WebP przez helper do kanonicznego PNG, niezaleznie od Qt.
package.path = "./src/?.lua;./src/?/init.lua;" .. package.path
local okModule, receiverModule = pcall(require, "arkszept.ios_receiver")
assert(okModule, "brak produkcyjnego odbiornika src/arkszept/ios_receiver.lua")

local tests = {}
local function test(name, fn) tests[#tests + 1] = { name = name, fn = fn } end
local function eq(a, b) assert(a == b, tostring(a) .. " ~= " .. tostring(b)) end

local function fixture(decodeFails)
  local f = { saved = {}, raw = {}, decodeOptions = nil }
  f.io = {}
  function f.io:decode(options, callback)
    f.decodeOptions = options
    if decodeFails then callback(nil, { code = "DECODE_FAILED", message = "blad" }) else
      callback({ output = "/tmp/odebrany-decoded.png", width = 640, height = 480 })
    end
    return true
  end
  function f.io:cancel(reason) f.cancelled = reason; return true end
  function f.io:cleanup() f.cleaned = (f.cleaned or 0) + 1; return true end
  f.storage = {}
  function f.storage.saveImagePreview(name, path)
    f.saved[#f.saved + 1] = { name = name, path = path }
    return "/profil/arkszept/img/Peer_1.png"
  end
  function f.storage.saveImageBytes(name, image)
    f.raw[#f.raw + 1] = { name = name, image = image }
    return "/profil/arkszept/img/Peer_1.avif"
  end
  f.receiver = receiverModule.new({ io = f.io, storage = f.storage })
  return f
end

local function entry()
  return { image = { format = 3, width = 1200, height = 800,
    caption = "", bytes = { 0, 1, 2, 255 } } }
end

test("AVIF jest dekodowany przez helper i w historii zostaje PNG", function()
  local f = fixture(false); local c = { name = "Peer" }; local e = entry()
  local wire = e.image.bytes
  local got = {}
  assert(f.receiver:accept(c, e, function(ok, err) got.ok, got.err = ok, err end))
  eq(f.decodeOptions.bytes, wire)
  eq(#f.saved, 1); eq(f.saved[1].path, "/tmp/odebrany-decoded.png")
  eq(e.image.path, "/profil/arkszept/img/Peer_1.png")
  eq(e.image.previewFormat, 1); eq(e.image.bytes, nil)
  eq(e.image.width, 640); eq(e.image.height, 480)
  eq(got.ok, true); eq(got.err, nil); eq(#f.raw, 0)
  eq(f.cleaned, 1, "roboczy decode znika po zapisaniu kopii w profilu")
end)

test("WebP korzysta z tej samej sciezki i nie wywoluje API Qt", function()
  local f = fixture(false); local e = entry(); e.image.format = 0
  assert(f.receiver:accept({ name = "Peer" }, e))
  eq(f.decodeOptions.bytes[4], 255); eq(e.image.previewFormat, 1)
end)

test("blad decode zachowuje oryginalny plik jako jawny fallback", function()
  local f = fixture(true); local e = entry(); local got = {}
  assert(f.receiver:accept({ name = "Peer" }, e, function(ok, err)
    got.ok, got.err = ok, err
  end))
  eq(got.ok, false); eq(got.err.code, "DECODE_FAILED")
  eq(#f.raw, 1); eq(e.image.path, "/profil/arkszept/img/Peer_1.avif")
  eq(e.image.previewFormat, nil); eq(e.image.bytes, nil)
  assert(e.image.decodeError ~= nil)
end)


test("kolejne obrazy czekaja na helper zamiast trafic do surowego fallbacku", function()
  local f = fixture(false)
  local callbacks = {}
  f.io.decode = function(self, options, callback)
    callbacks[#callbacks + 1] = callback
    return true
  end
  local first, second = entry(), entry()
  local results = {}
  assert(f.receiver:accept({ name = "Peer" }, first, function(ok) results[#results + 1] = ok end))
  assert(f.receiver:accept({ name = "Peer" }, second, function(ok) results[#results + 1] = ok end))
  eq(#callbacks, 1); eq(#f.raw, 0); eq(#results, 0)
  callbacks[1]({ output = "/tmp/pierwszy.png", width = 10, height = 20 })
  eq(#callbacks, 2); eq(first.image.previewFormat, 1); eq(second.image.bytes ~= nil, true)
  callbacks[2]({ output = "/tmp/drugi.png", width = 30, height = 40 })
  eq(second.image.previewFormat, 1); eq(second.image.width, 30)
  eq(#results, 2); eq(results[1], true); eq(results[2], true); eq(#f.raw, 0)
end)

return function()
  for _, t in ipairs(tests) do t.fn(); print("PASS ios-receiver/" .. t.name) end
  print("IOS RECEIVER OK: " .. #tests .. " grup")
end
