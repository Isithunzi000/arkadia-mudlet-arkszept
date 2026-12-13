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
  eq(paths[1], "/profil ze spacjami/helper/macos-arm64/arkszept-audio")
  eq(paths[2], "/profil ze spacjami/arkadia_mudlet_arkszept/helper/macos-arm64/arkszept-audio")
  local win = loader.candidates("windows")[1]
  assert(loader.paths("C:/profil", win)[1]:match("arkszept%-audio%.exe$"))
end)

test("drop-in helper w profilu ma pierwszenstwo przed bundlowanym", function()
  local selected = loader.candidates("linux")[1]
  local paths = loader.paths("/profil", selected)
  eq(paths[1], "/profil/helper/linux-x86_64/arkszept-audio")
  eq(paths[2], "/profil/arkadia_mudlet_arkszept/helper/linux-x86_64/arkszept-audio")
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

test("naprawa uprawnien po odmowie umozliwia ponowny spawn na tej samej sciezce", function()
  local runs = 0; local chmodCalls = 0; local seenPaths = {}
  local info, failure
  loader.probe({
    os = "linux", home = "/p",
    run = function(candidate, path, done)
      runs = runs + 1
      seenPaths[runs] = path
      if runs == 1 then
        return done(nil, { code = "SPAWN", message = "EACCES: permission denied" })
      end
      done(probeResult("linux", "x86_64"))
    end,
    fixPermissions = function(path, callback)
      chmodCalls = chmodCalls + 1
      eq(path, seenPaths[1])
      callback(true)
      callback(true) -- drugie wywolanie callbacku jest ignorowane
    end,
  }, function(result, err)
    info, failure = result, err
  end)
  assert(info, tostring(failure))
  eq(info.id, "linux-x86_64")
  eq(info.path, seenPaths[1])
  eq(chmodCalls, 1); eq(runs, 2)
end)

test("pozny callback naprawy po zakonczonym probe jest ignorowany", function()
  local fixCallback; local runs = 0
  local info, failure
  loader.probe({
    os = "linux", home = "/p",
    run = function(candidate, path, done)
      runs = runs + 1
      if runs == 1 then
        return done(nil, { code = "SPAWN", message = "EACCES" })
      end
      done(probeResult("linux", "x86_64"))
    end,
    fixPermissions = function(path, callback)
      fixCallback = callback
      callback(true)
    end,
  }, function(result, err)
    info, failure = result, err
  end)
  assert(info, tostring(failure))
  eq(runs, 2)
  fixCallback(true) -- probe juz zakonczony: retry nie moze ruszyc
  eq(runs, 2)
end)

test("naprawa jest probowana co najwyzej raz na sciezke", function()
  local runs = 0; local chmodPaths = {}
  local info, failure
  loader.probe({
    os = "linux", home = "/p",
    run = function(candidate, path, done)
      runs = runs + 1
      done(nil, { code = "SPAWN", message = "EACCES" })
    end,
    fixPermissions = function(path, callback)
      chmodPaths[#chmodPaths + 1] = path
      callback(true)
    end,
  }, function(result, err)
    info, failure = result, err
  end)
  eq(info, nil); eq(failure.code, "HELPER_PERMISSION")
  eq(runs, 4) -- dwie sciezki, kazda ze spawnem i jednym retry
  eq(#chmodPaths, 2)
  assert(chmodPaths[1] ~= chmodPaths[2], "kazda sciezka ma wlasna naprawe")
end)

test("nieudana naprawa uprawnien przechodzi do kolejnej sciezki bez retry", function()
  local runs = 0; local chmodCalls = 0
  local info, failure
  loader.probe({
    os = "linux", home = "/p",
    run = function(candidate, path, done)
      runs = runs + 1
      done(nil, { code = "SPAWN", message = "EACCES" })
    end,
    fixPermissions = function(path, callback)
      chmodCalls = chmodCalls + 1
      callback(false)
    end,
  }, function(result, err)
    info, failure = result, err
  end)
  eq(info, nil); eq(failure.code, "HELPER_PERMISSION")
  eq(runs, 2); eq(chmodCalls, 2)
end)

test("blad adaptera naprawy nie zawiesza probe", function()
  local runs = 0
  local info, failure
  loader.probe({
    os = "linux", home = "/p",
    run = function(candidate, path, done)
      runs = runs + 1
      done(nil, { code = "SPAWN", message = "EACCES" })
    end,
    fixPermissions = function() error("adapter naprawy nie dziala") end,
  }, function(result, err)
    info, failure = result, err
  end)
  eq(info, nil); eq(failure.code, "HELPER_PERMISSION")
  eq(runs, 2)
end)

test("naprawa nie jest wywolywana gdy plik nie istnieje", function()
  local chmodCalls = 0
  local info, failure
  loader.probe({
    os = "linux", home = "/p",
    run = function(candidate, path, done)
      done(nil, { code = "SPAWN", message = "No such file or directory" })
    end,
    fixPermissions = function() chmodCalls = chmodCalls + 1 end,
  }, function(result, err)
    info, failure = result, err
  end)
  eq(info, nil); eq(failure.code, "MISSING_HELPER")
  eq(chmodCalls, 0)
end)

test("timeout procesu wywoluje naprawe i ponawia spawn", function()
  local runs = 0; local chmodCalls = 0
  local info, failure
  loader.probe({
    os = "linux", home = "/p",
    run = function(candidate, path, done)
      runs = runs + 1
      if runs == 1 then
        return done(nil, { code = "TIMEOUT", message = "Przekroczono limit czasu helpera" })
      end
      done(probeResult("linux", "x86_64"))
    end,
    fixPermissions = function(path, callback)
      chmodCalls = chmodCalls + 1
      callback(true)
    end,
  }, function(result, err)
    info, failure = result, err
  end)
  assert(info, tostring(failure))
  eq(chmodCalls, 1); eq(runs, 2)
end)

test("zakonczenie procesu bez wyniku wywoluje naprawe i ponawia spawn", function()
  local runs = 0; local chmodCalls = 0
  local info, failure
  loader.probe({
    os = "linux", home = "/p",
    run = function(candidate, path, done)
      runs = runs + 1
      if runs == 1 then
        return done(nil, { code = "PROCESS_EXIT", message = "Helper zakonczyl sie bez wyniku" })
      end
      done(probeResult("linux", "x86_64"))
    end,
    fixPermissions = function(path, callback)
      chmodCalls = chmodCalls + 1
      callback(true)
    end,
  }, function(result, err)
    info, failure = result, err
  end)
  assert(info, tostring(failure))
  eq(chmodCalls, 1); eq(runs, 2)
end)

test("ponowny timeout po naprawie nie zapetla probe", function()
  local runs = 0; local chmodCalls = 0
  local info, failure
  loader.probe({
    os = "linux", home = "/p",
    run = function(candidate, path, done)
      runs = runs + 1
      done(nil, { code = "TIMEOUT", message = "Przekroczono limit czasu helpera" })
    end,
    fixPermissions = function(path, callback)
      chmodCalls = chmodCalls + 1
      callback(true)
    end,
  }, function(result, err)
    info, failure = result, err
  end)
  eq(info, nil)
  eq(failure.code, "HELPER_PERMISSION", "naprawa probana: kod odmowy")
  eq(runs, 4) -- dwie sciezki, kazda ze spawnem i jednym retry
  eq(chmodCalls, 2)
end)

test("timeout bez adaptera naprawy przechodzi do kolejnej sciezki", function()
  local runs = 0
  local info, failure
  loader.probe({
    os = "linux", home = "/p",
    run = function(candidate, path, done)
      runs = runs + 1
      done(nil, { code = "TIMEOUT", message = "Przekroczono limit czasu helpera" })
    end,
  }, function(result, err)
    info, failure = result, err
  end)
  eq(info, nil); eq(failure.code, "MISSING_HELPER")
  eq(runs, 2)
  assert(failure.message:find("Przekroczono limit czasu helpera", 1, true))
end)

local function upvalue(fn, wanted)
  for index = 1, 100 do
    local name, value = debug.getupvalue(fn, index)
    if not name then break end
    if name == wanted then return value, index end
  end
  error("brak upvalue " .. wanted)
end

test("domyslne argumenty i asercje sciezek", function()
  eq(loader.artifactFor(nil, nil), nil)
  local selected = loader.candidates("linux")[1]
  assert(loader.paths(nil, selected)[1]:match("^%./helper/"))
  assert(loader.paths(nil, selected)[2]:match("^%./arkadia_mudlet_arkszept/"))
  eq(pcall(loader.paths, ".", nil), false)
  eq(pcall(loader.paths, ".", {}), false)
end)

test("validate odrzuca brak tabeli wyniku i niezgodny system", function()
  local selected = loader.candidates("linux")[1]
  local info, err = loader.validate(selected, nil)
  eq(info, nil); eq(err.code, "BAD_DATA")
  info, err = loader.validate(selected, {})
  eq(info, nil); eq(err.code, "BAD_DATA")
  local result = probeResult("windows", "x86_64")
  info, err = loader.validate(selected, result)
  eq(info, nil); eq(err.code, "BAD_DATA")
end)

test("niepoprawne opcje i pusta lista sciezek koncza probe bezpiecznie", function()
  eq(pcall(loader.probe, nil, function() end), false)
  eq(pcall(loader.probe, {}, function() end), false)
  local original = loader.paths
  loader.paths = function() return {} end
  local ok, failure = pcall(loader.probe, { os = "linux", run = function()
    error("runner nie moze zostac wywolany")
  end }, function(info, err)
    eq(info, nil); eq(err.code, "UNSUPPORTED")
  end)
  loader.paths = original
  eq(ok, true, tostring(failure))
end)

test("niezgodny wynik runnera przechodzi przez walidacje i konczy probe", function()
  local calls = 0; local info, failure
  loader.probe({ os = "linux", home = "/p", run = function(candidate, path, done)
    calls = calls + 1
    done(probeResult("linux", "arm64"))
  end }, function(result, err)
    info, failure = result, err
  end)
  eq(info, nil); eq(failure.code, "BAD_DATA")
  eq(calls, 1)
end)

test("brak komunikatu spawnu zachowuje stabilny opis", function()
  local info, failure
  loader.probe({ os = "linux", home = "/p", run = function(candidate, path, done)
    done(nil, { code = "SPAWN" })
  end }, function(result, err)
    info, failure = result, err
  end)
  eq(info, nil); eq(failure.code, "MISSING_HELPER")
  assert(failure.message:find("nieznany blad", 1, true))
end)

test("wewnetrzne granice uprawnien i zakonczonej kolejki", function()
  local captured; local callbacks = 0; local runs = 0
  loader.probe({ os = "linux", home = "/p", run = function(candidate, path, done)
    runs = runs + 1
    captured = done
  end }, function() callbacks = callbacks + 1 end)
  local permission = upvalue(captured, "isPermissionError")
  eq(permission(nil), false)
  eq(permission({ code = "OTHER" }), false)
  eq(permission({ code = "SPAWN", message = "EACCES" }), true)
  local nextAttempt = upvalue(captured, "nextAttempt")
  local attemptRun = upvalue(captured, "attemptRun")
  local attempts = upvalue(nextAttempt, "attempts")
  captured(probeResult("linux", "x86_64"))
  eq(callbacks, 1); eq(runs, 1)
  nextAttempt()
  eq(callbacks, 1); eq(runs, 1)
  attemptRun(attempts[1]) -- probe zakonczony: ponowny run nie rusza
  eq(callbacks, 1); eq(runs, 1)
end)

test("wyczerpanie prob bez szczegolow uzywa domyslnego opisu", function()
  local captured, failure
  loader.probe({ os = "linux", home = "/p", run = function(candidate, path, done)
    captured = done
  end }, function(info, err)
    eq(info, nil); failure = err
  end)
  local nextAttempt = upvalue(captured, "nextAttempt")
  local attempts = upvalue(nextAttempt, "attempts")
  local _, index = upvalue(nextAttempt, "index")
  debug.setupvalue(nextAttempt, index, #attempts)
  nextAttempt()
  eq(failure.code, "MISSING_HELPER")
  assert(failure.message:find("brak szczegolow", 1, true))
end)

test("validate zachowuje jawnie zgloszone zaleznosci helpera", function()
  local selected = loader.candidates("linux")[1]
  local result = probeResult("linux", "x86_64")
  result.data.dependencies = { "codec2", "opus" }
  local info, err = loader.validate(selected, result)
  assert(info, tostring(err))
  eq(info.dependencies, result.data.dependencies)
  eq(info.dependencies[1], "codec2"); eq(info.dependencies[2], "opus")
end)

return function()
  for _, t in ipairs(tests) do t.fn(); print("PASS audio-loader/" .. t.name) end
  print("AUDIO LOADER OK: " .. #tests .. " grup")
end
