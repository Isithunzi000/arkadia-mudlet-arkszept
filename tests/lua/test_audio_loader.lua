-- FALA 4A: loader helpera per OS/arch i walidacja rzeczywistego probe.
package.path = "./src/?.lua;./src/?/init.lua;" .. package.path
local okModule, loader = pcall(require, "arkszept.audio.loader")
assert(okModule, "brak produkcyjnego loadera src/arkszept/audio/loader.lua")

local tests = {}
local function test(name, fn) tests[#tests + 1] = { name = name, fn = fn } end
local function eq(a, b, msg)
  assert(a == b, (msg or "rownosc") .. ": " .. tostring(a) .. " ~= " .. tostring(b))
end
local function probeResult(osName, arch)
  return {
    ok = true, protocol = 1, operation = "probe",
    data = {
      os = osName, arch = arch, helper = "f4-test",
      capabilities = { codec2 = true, opus = true, avif = true, diet = true },
    },
  }
end

test("cztery identyfikatory i normalizacja architektury", function()
  eq(loader.artifactFor("windows", "x86_64"), "windows-x86_64")
  eq(loader.artifactFor("linux", "amd64"), "linux-x86_64")
  eq(loader.artifactFor("mac", "aarch64"), "macos-arm64")
  eq(loader.artifactFor("mac", "x64"), "macos-x86_64")
  eq(loader.artifactFor("linux", "arm64"), nil)
  eq(loader.artifactFor("freebsd", "x86_64"), nil)
end)

test("kandydaci macOS i bezpieczne sciezki paczki", function()
  local mac = loader.candidates("mac")
  eq(#mac, 2); eq(mac[1].id, "macos-arm64"); eq(mac[2].id, "macos-x86_64")
  local paths = loader.paths("/profil ze spacjami", mac[1])
  eq(paths[1], "/profil ze spacjami/arkadia_mudlet_arkszept/helper/macos-arm64/arkszept-audio")
  eq(paths[2], "/profil ze spacjami/helper/macos-arm64/arkszept-audio")
  local win = loader.candidates("windows")[1]
  assert(loader.paths("C:/profil", win)[1]:match("arkszept%-audio%.exe$"))
end)

test("validate wymaga zgodnego probe i rzeczywistych capabilities", function()
  local candidate = loader.candidates("linux")[1]
  local info, err = loader.validate(candidate, probeResult("linux", "x86_64"))
  assert(info, tostring(err)); eq(info.id, "linux-x86_64")
  eq(info.version, "f4-test"); eq(info.capabilities.avif, true)
  for _, mutate in ipairs({
    function(r) r.protocol = 2 end,
    function(r) r.operation = "record" end,
    function(r) r.data.arch = "arm64" end,
    function(r) r.data.capabilities = nil end,
    function(r) r.data.helper = "" end,
  }) do
    local result = probeResult("linux", "x86_64"); mutate(result)
    local good, bad = loader.validate(candidate, result)
    eq(good, nil); eq(bad.code, "BAD_DATA")
  end
end)

test("macOS przechodzi do drugiej architektury tylko po bledzie startu", function()
  local calls = 0
  loader.probe({ os = "mac", home = "/p", run = function(candidate, path, done)
    calls = calls + 1
    if calls == 1 then return done(nil, { code = "SPAWN", message = "exec format" }) end
    done(probeResult("macos", "x86_64"))
  end }, function(info, err)
    assert(info, tostring(err)); eq(info.id, "macos-x86_64")
  end)
  eq(calls, 2)
end)

test("zly wynik nie uruchamia drugiej proby ani innego binarium", function()
  local calls = 0
  loader.probe({ os = "mac", home = "/p", run = function(candidate, path, done)
    calls = calls + 1
    done(nil, { code = "BAD_DATA", message = "zly JSON" })
  end }, function(info, err)
    eq(info, nil); eq(err.code, "BAD_DATA")
  end)
  eq(calls, 1)
end)

test("brak helpera i nieznany OS maja stabilne kody", function()
  local missingInfo, missingError
  loader.probe({ os = "linux", home = "/p", run = function(candidate, path, done)
    done(nil, { code = "SPAWN", message = "execve: No such file or directory" })
  end }, function(info, err)
    missingInfo, missingError = info, err
  end)
  eq(missingInfo, nil); eq(missingError.code, "MISSING_HELPER")
  assert(missingError.message:find("execve: No such file or directory", 1, true),
    "loader musi zachowac rzeczywisty blad QProcess/spawn")
  loader.probe({ os = "plan9", home = "/p", run = function()
    error("runner nie moze zostac wywolany")
  end }, function(info, err)
    eq(info, nil); eq(err.code, "UNSUPPORTED")
  end)
end)

test("odmowa uprawnien nie jest zglaszana jako brak pliku", function()
  for _, message in ipairs({ "permission denied", "EACCES", "Access is denied",
      "Odmowa dostepu" }) do
    -- Asercje PO probe: loader chroni spawn przez pcall, wiec asercja
    -- wewnatrz callbacku run() bylaby pochlonieta jako blad runnera.
    local info, failure
    loader.probe({ os = "linux", home = "/p", run = function(candidate, path, done)
      done(nil, { code = "SPAWN", message = message })
    end }, function(result, err)
      info, failure = result, err
    end)
    eq(info, nil); eq(failure.code, "HELPER_PERMISSION", message)
    assert(failure.message:find("uprawnien", 1, true), message)
  end
end)

return function()
  for _, t in ipairs(tests) do t.fn(); print("PASS audio-loader/" .. t.name) end
  print("AUDIO LOADER OK: " .. #tests .. " grup")
end
