-- ArkSzept Mudlet — wybor helpera per OS/arch i walidacja probe (F4A).
-- Modul nie wykonuje powloki ani nie zgaduje architektury po sciezce.
-- Runner jest wstrzykiwany przez adapter procesow; kazdy kandydat i kazda
-- sciezka sa probowane najwyzej raz, wylacznie po bledzie uruchomienia.

local M = {}

local function canonicalOs(osName)
  local value = string.lower(tostring(osName or ""))
  if value == "mac" or value == "darwin" or value == "osx" then return "macos" end
  return value
end

local function canonicalArch(arch)
  local value = string.lower(tostring(arch or ""))
  if value == "amd64" or value == "x64" then return "x86_64" end
  if value == "aarch64" then return "arm64" end
  return value
end

function M.artifactFor(osName, arch)
  local os = canonicalOs(osName)
  local cpu = canonicalArch(arch)
  if os == "windows" and cpu == "x86_64" then return "windows-x86_64" end
  if os == "linux" and cpu == "x86_64" then return "linux-x86_64" end
  if os == "macos" and cpu == "x86_64" then return "macos-x86_64" end
  if os == "macos" and cpu == "arm64" then return "macos-arm64" end
  return nil
end

local function candidate(osName, arch)
  local os = canonicalOs(osName)
  local cpu = canonicalArch(arch)
  local id = M.artifactFor(os, cpu)
  if not id then return nil end
  return {
    id = id, os = os, arch = cpu,
    executable = os == "windows" and "arkszept-audio.exe" or "arkszept-audio",
  }
end

function M.candidates(osName)
  local os = canonicalOs(osName)
  if os == "macos" then
    return { candidate(os, "arm64"), candidate(os, "x86_64") }
  end
  local one = candidate(os, "x86_64")
  return one and { one } or {}
end

function M.paths(home, selected)
  assert(type(selected) == "table" and selected.id and selected.executable,
    "niepoprawny kandydat helpera")
  local base = tostring(home or "."):gsub("/+$", "")
  local relative = "/helper/" .. selected.id .. "/" .. selected.executable
  -- Kolejnosc: drop-in w katalogu profilu wygrywa z bundlowanym helperem
  -- paczki. Bundlowany binaria przychodzi z zipa bez bitow wykonywalnych
  -- (0644); naprawa chmod w probe (fixPermissions) podnioslaby go do 0755
  -- i retry tej samej sciezki zaciemnilby nowszy helper wrzucony recznie
  -- do profilu. Drop-in traktujemy jak jawny nadpisujacy wybor usera.
  return {
    base .. relative,
    base .. "/arkadia_mudlet_arkszept" .. relative,
  }
end

local function failure(code, message)
  return { code = code, message = message, retryable = false }
end

local function isPermissionError(err)
  if type(err) ~= "table" or err.code ~= "SPAWN" then return false end
  local message = string.lower(tostring(err.message or ""))
  return message:find("permission", 1, true) ~= nil
    or message:find("eacces", 1, true) ~= nil
    or message:find("access denied", 1, true) ~= nil
    or message:find("access is denied", 1, true) ~= nil
    or message:find("odmowa dost", 1, true) ~= nil
end

function M.validate(selected, result)
  if type(result) ~= "table" or result.ok ~= true
      or result.protocol ~= 1 or result.operation ~= "probe"
      or type(result.data) ~= "table" then
    return nil, failure("BAD_DATA", "Helper zwrocil niepoprawny wynik probe")
  end
  local data = result.data
  if data.os ~= selected.os or data.arch ~= selected.arch
      or type(data.helper) ~= "string" or data.helper == ""
      or type(data.capabilities) ~= "table" then
    return nil, failure("BAD_DATA", "Probe helpera jest niezgodny z OS/architektura")
  end
  return {
    id = selected.id, os = selected.os, arch = selected.arch,
    version = data.helper, dependencies = data.dependencies or {},
    capabilities = data.capabilities,
  }
end

-- run(selected, path, done) wykonuje jedno `probe --result PLIK`.
-- done(result, err) oddaje wynik juz sparsowany. BAD_DATA/BUSY itd.
-- koncza od razu; SPAWN/PROCESS_EXIT/TIMEOUT przechodza do innej sciezki
-- lub architektury. Wyjatek: po odmowie uprawnien lub po cichej porazce
-- procesu (zakonczenie bez wyniku / brak wyniku w limicie) loader moze
-- sprobowac naprawy: opcjonalne fixPermissions(path, done), co najwyzej
-- raz na sciezke; done(true) powoduje jeden ponowny spawn na tej samej
-- sciezce, done(false) przechodzi do kolejnej sciezki. Wywolanie naprawy
-- ustawia kod odmowy dla wyczerpanych prob (naprawa chmod implikuje
-- podejrzenie braku bitu wykonywalnego). Adapter musi wywolac done
-- dokladnie raz (produkcja: synchroniczny chmod z os.execute).
function M.probe(options, callback)
  assert(type(options) == "table" and type(options.run) == "function",
    "loader wymaga runnera probe")
  assert(type(callback) == "function", "loader wymaga callbacku")
  local attempts = {}
  for _, selected in ipairs(M.candidates(options.os)) do
    for _, path in ipairs(M.paths(options.home, selected)) do
      attempts[#attempts + 1] = { selected = selected, path = path }
    end
  end
  if #attempts == 0 then
    callback(nil, failure("UNSUPPORTED", "Ten system nie ma wspieranego helpera"))
    return
  end
  local index = 0
  local finished = false
  local permissionDenied = false
  local lastSpawnError = nil
  local attemptRun
  local function nextAttempt()
    if finished then return end
    index = index + 1
    local attempt = attempts[index]
    if not attempt then
      finished = true
      if permissionDenied then
        callback(nil, failure("HELPER_PERMISSION",
          "System odmowil uruchomienia helpera; sprawdz uprawnienia pliku"))
      else
        callback(nil, failure("MISSING_HELPER",
          "Nie znaleziono dzialajacego helpera dla tego systemu; ostatni spawn: "
          .. tostring(lastSpawnError or "brak szczegolow")))
      end
      return
    end
    attemptRun(attempt)
  end
  attemptRun = function(attempt)
    if finished then return end
    local called = false
    local function done(result, err)
      if called or finished then return end
      called = true
      if err then
        local code = err.code
        if code == "SPAWN" or code == "PROCESS_EXIT" or code == "TIMEOUT" then
          lastSpawnError = tostring(err.message or "nieznany blad")
          if isPermissionError(err) then permissionDenied = true end
          -- Naprawa bitu wykonywalnego: po wyraznej odmowie (EACCES) albo
          -- po cichej porazce procesu. Mudlet przy instalacji paczki zrzuca
          -- bity POSIX z zipa (binaria jako 0644); zaleznie od wersji/OS
          -- spawn zglasza wowczas EACCES albo proces umiera bez wyniku.
          -- Dla ENOENT chmod nie ma sensu — plik nie istnieje.
          local fixable = (code == "SPAWN" and isPermissionError(err))
            or code == "PROCESS_EXIT" or code == "TIMEOUT"
          local fix = options.fixPermissions
          if fixable and type(fix) == "function" and not attempt.fixed then
            attempt.fixed = true
            permissionDenied = true
            local fixDone = false
            local okFix, fixError = pcall(fix, attempt.path, function(fixed)
              if fixDone then return end
              fixDone = true
              if fixed == true then
                attemptRun(attempt)
              else
                nextAttempt()
              end
            end)
            if not okFix then
              fixDone = true
              nextAttempt()
            end
            return
          end
          nextAttempt()
        else
          finished = true
          callback(nil, err)
        end
        return
      end
      local info, invalid = M.validate(attempt.selected, result)
      if not info then
        finished = true
        callback(nil, invalid)
        return
      end
      info.path = attempt.path
      finished = true
      callback(info)
    end
    local ok, runnerError = pcall(options.run, attempt.selected, attempt.path, done)
    if not ok then done(nil, failure("SPAWN", tostring(runnerError))) end
  end
  nextAttempt()
end

return M
