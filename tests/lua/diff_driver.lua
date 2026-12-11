-- MP-07/2 — uniwersalny driver procesowy portu Lua dla testów
-- różnicowych (złoty test MP-07/2, fuzzing MP-07/6). Uruchamiany PRZEZ
-- node (tests/node/diff_driver.test.mjs + lib/diff_golden_harness.mjs):
--   lua5.1 tests/lua/diff_driver.lua
-- Jeden proces = jedna strona jednego scenariusza (zero współdzielonego
-- stanu). Ładuje PRAWDZIWE moduły produktu pod mudlet_stub (ten sam idiom
-- co test_pair_offer.lua: crypto -> package.preload arkszept.* -> require).
--
-- Protokół linii stdin/stdout (deterministyczny; zero czasu ściennego
-- w transkrypcie — zegar i entropia sterowane z zewnątrz):
--   -> PING             OUT: PONG 1
--   -> RESET <S> <N>    OUT: READY <S>   (math.randomseed(N), gmcp postaci,
--                       bootstrap produktu; nagrywanie transkryptu od
--                       tego momentu — warstwa startowa hosta audio/
--                       update/sweep poza granicą porównania)
--   -> EPOCH <sek>      OUT: EPOCH OK    (zegar stubu, sekundy ulamkowe)
--   -> OP <komenda>     OUT: <linie transkryptu> [STATE ...] [HISTORY ...]
--                       OUT: OK <komenda>   (bariera — flush chronologiczny)
--       OP add <nazwa> <dopelniacz> <celownik>
--       OP pair|accept|reject <nazwa>   (karmienie puli entropii + klik)
--       OP text <nazwa> <tekst...>      (logic.sendText)
--       OP line <pelna linia gry>       (stub.feedLine: echo/szept/telepatia)
--       OP bearer <nazwa> <szept|telepatia>  (nosnik kontaktu, RAM-only)
--       OP mc <host> <c1,c2,...> <tekst>     (logic.sendMulticast)
--       OP react <nazwa> <emojiIdx>          (ostatni wpis in z licznikiem)
--       OP clock <ms>                   (przesuniecie zegara stubu o ms)
--       OP ttl <nazwa> <sec>            (storage.saveTtlSec; 0 = wylaczone)
--       OP reveal <nazwa>               (revealTimed ostatniego wpisu TTL in)
--       OP sweep                        (logic.sweepExpired; OUT: SWEEP <n>)
--       OP unpair <nazwa>               (doUnpairClick — ramka UNPAIR)
--       OP reactx <nazwa> <counter> <emojiIdx>  (sendReaction do wpisu
--                                       o zadanym liczniku — np. starej epoki)
--       OP restart                      (wiring.bootstrap — revival z persistu)
--       OP state <nazwa>  -> STATE <stan> <fp8 hex|-> <SAS|->
--       OP history <nazwa> -> HISTORY <json wpisow (ts/payload bez ts)>
--       OP image <nazwa> <podpis>   (startFile FAKEIMG 1280x960 ->
--                             setCaption -> send -> finishSend; MP-07/5)
--       OP voice <nazwa> <podpis>   (podglad 3000 ms + sendVosPreview;
--                             MP-07/5)
--   -> QUIT             proces konczy sie kodem 0
--   nieznana komenda    OUT: ERR <linia>, proces konczy sie kodem 1
-- Na starcie driver emituje LOADED <n> z liczbą załadowanych modułów.
--
-- Nagrywanie transkryptu: jeden chronologiczny bufor na opakowanych
-- powierzchniach (send/hecho/echo/tempTimer/killTimer/storage). Linie:
--   SEND <komenda>            (ramka w komendzie maskowana po stronie node)
--   PRINT <tekst notki>       (bez pomaranczowego prefiksu #e08a3c)
--   TIMER set <ms> / TIMER clr
--   STORE set <klucz> <miara> / STORE del <klucz>
-- RNG/CLOCK NIE sa nagrywane po stronie Lua: klucze portu biora entropie
-- z /dev/urandom + puli zdarzen (inna architektura niz CSPRNG 32 B/klucz
-- normy — ta roznica jest jawna i odnotowana w docs/WERYFIKACJE.md), a
-- linie RNG/CLOCK normy i tak odpadaja z porownania (stripVolatile).

-- --- instalacja modulow jak w wrap XML (idiom test_pair_offer.lua) ---
local stub = assert(loadfile("tests/lua/mudlet_stub.lua"))()
stub.install()
_G.arkszept = { crypto = {} }
os.execute('rm -rf "' .. stub.state().config.home .. '"')

local function loadCrypto(name)
  return assert(loadfile("src/arkszept/crypto_lua/" .. name))()
end
_G.arkszept.crypto.sha256 = loadCrypto("sha256.lua")
_G.SHA256_MODULE = setmetatable({}, { __index = function(_, k)
  return _G.arkszept.crypto.sha256[k] end })
_G.arkszept.crypto.hmac = loadCrypto("hmac.lua")
_G.HMAC_MODULE = setmetatable({}, { __index = function(_, k)
  return _G.arkszept.crypto.hmac[k] end })
_G.arkszept.crypto.hkdf = loadCrypto("hkdf.lua")
_G.arkszept.crypto.aes_gcm = loadCrypto("aes_gcm.lua")
_G.arkszept.crypto.x25519 = loadCrypto("x25519.lua")

-- --- MP-07/5: atrapa runnera helpera (deterministyczna, zero procesow) ---
-- Norma w teście różnicowym dostaje atrapę medialną przez deps (D.ios /
-- D.audio); port łączy się z helperem WYŁĄCZNIE przez require
-- "arkszept.audio.runtime", więc driver podmienia package.preload ZANIM
-- wiring wykona require. Wspólny nagłówek FAKEIMG ("FKIM" + w 2B BE +
-- h 2B BE) i te same formuły rozmiarów co atrapa po stronie node — oba
-- produkty dostają bajty identyczne co do bajta, więc decyzje drabinek
-- i kodeków są determinystyczne i porównywalne (audyt rozmiarów: §188).
local function fakeImgBytes(w, h, size)
  local t = {}
  t[1], t[2], t[3], t[4] = 70, 75, 73, 77 -- "FKIM"
  t[5] = math.floor(w / 256); t[6] = w % 256
  t[7] = math.floor(h / 256); t[8] = h % 256
  for i = 9, size do t[i] = (i * 37) % 256 end
  return t
end

local function fakeImgDims(bytes)
  return bytes[5] * 256 + bytes[6], bytes[7] * 256 + bytes[8]
end

local function readAll(path)
  local f = assert(io.open(path, "rb"))
  local data = f:read("*a")
  f:close()
  return data
end

local function writeAll(path, data)
  local f = assert(io.open(path, "wb"))
  f:write(data)
  f:close()
  return true
end

local C2_FRAME = { ["c2-3200"] = { 20, 8 }, ["c2-2400"] = { 20, 6 },
  ["c2-1300"] = { 40, 7 } }

-- WAV PCM16 mono; fill = wartosc proby (przetrwa trimSilence obu produktow)
local function fakeWav(path, samples, fill, rate)
  local dataLen = samples * 2
  local function le16(n)
    return string.char(n % 256, math.floor(n / 256) % 256)
  end
  local function le32(n)
    return string.char(n % 256, math.floor(n / 256) % 256,
      math.floor(n / 65536) % 256, math.floor(n / 16777216) % 256)
  end
  local parts = {
    "RIFF", le32(36 + dataLen), "WAVE", "fmt ",
    le32(16), le16(1), le16(1), le32(rate), le32(rate * 2),
    le16(2), le16(16), "data", le32(dataLen),
  }
  local lo = fill % 256
  local hi = math.floor(fill / 256) % 256
  parts[#parts + 1] = string.rep(string.char(lo, hi), samples)
  return writeAll(path, table.concat(parts))
end

-- ms z chunka "data" (RIFF LE); miara identyczna z durationMs produktow
local function wavMs(path)
  local data = readAll(path)
  local p = data:find("data", 1, true)
  if not p then return 0 end
  local b1, b2, b3, b4 = data:byte(p + 4, p + 7)
  local bytes = b1 + b2 * 256 + b3 * 65536 + b4 * 16777216
  return math.floor(bytes / 2 * 1000 / 8000) -- 8000 Hz mono PCM16
end

local function fakeRuntimeNew()
  local SUPPORTED = { webp = true, avif = true, codec2 = true,
    audioDecode = true, playback = true, captureApi = true }
  local runtime = { state = "idle", info = { version = "fake-mp075" },
    error = nil }
  function runtime.supports(_, name) return SUPPORTED[name] == true end
  function runtime.start()
    runtime.state = "started"
    return true, runtime.info
  end
  function runtime.stopAll()
    runtime.state = "stopped"
    return true
  end
  local function flag(args, name)
    for i = 1, #args - 1 do
      if args[i] == name then return args[i + 1] end
    end
    return nil
  end
  -- Kontrakt: run(args, options, callback) -> handle {cancel=fn};
  -- sukces callback({data={...}}, nil), porazka (nil, err). Odpowiedz
  -- SYNCHRONICZNA dozwolona (ios_io/vos_io maja guardy).
  function runtime.run(_, args, _options, callback)
    local ok, err = pcall(function()
      local op = tostring(args[1] or "") .. "." .. tostring(args[2] or "")
      if op == "image.decode" then
        local input = readAll(flag(args, "--input"))
        assert(#input >= 8, "FAKEIMG: plik krotszy niz naglowek")
        local w, h = fakeImgDims({ string.byte(input, 1, 8) })
        local out = flag(args, "--output")
        writeAll(out, input)
        callback({ data = { output = out, width = w, height = h } }, nil)
      elseif op == "image.encode" then
        local input = readAll(flag(args, "--input"))
        local w, h = fakeImgDims({ string.byte(input, 1, 8) })
        local maxDim = tonumber(flag(args, "--max-dim")) or 1024
        local quality = tonumber(flag(args, "--quality")) or 30
        local gray = flag(args, "--gray") == "true"
        local scale = math.min(1, maxDim / math.max(w, h))
        local sw = math.max(1, math.floor(w * scale + 0.5))
        local sh = math.max(1, math.floor(h * scale + 0.5))
        -- formuła rozmiaru WSPÓLNA z atrapa node (S = maxDim + q*11
        -- + gray*5 + 100): identyczne bajty => identyczne decyzje rungow
        local size = maxDim + quality * 11 + (gray and 5 or 0) + 100
        local t = fakeImgBytes(sw, sh, size)
        local parts = {}
        for i = 1, #t do parts[i] = string.char(t[i]) end
        local out = flag(args, "--output")
        writeAll(out, table.concat(parts))
        callback({ data = { output = out, width = sw, height = sh } }, nil)
      elseif op == "audio.encode" then
        local spec = C2_FRAME[flag(args, "--codec")]
        if not spec then error("nieznany kodek " .. tostring(flag(args, "--codec"))) end
        -- rozmiar 1:1 z codec2Bytes obu produktow: ceil(ms/frame)*bpf
        local size = math.ceil(wavMs(flag(args, "--input")) / spec[1]) * spec[2]
        local parts = {}
        for i = 1, size do parts[i] = string.char((i * 37) % 256) end
        local out = flag(args, "--output")
        writeAll(out, table.concat(parts))
        callback({ data = { output = out } }, nil)
      elseif op == "audio.decode" then
        local out = flag(args, "--output")
        fakeWav(out, 24000, 9000, 8000)
        callback({ data = { output = out } }, nil)
      elseif op == "audio.play" or op == "audio.stop" then
        callback({ data = { ok = true } }, nil)
      else
        error("nieobslugiwana operacja " .. op)
      end
    end)
    if not ok then
      callback(nil, { code = "FAKE_RUNTIME", message = tostring(err) })
    end
    return { cancel = function() return true end }
  end
  return runtime
end
package.preload["arkszept.audio.runtime"] = function()
  return { new = function() return fakeRuntimeNew() end }
end

local MODULES = { "version", "base32", "utf8", "caps", "emoji",
  "gmcp_objects", "ios", "ios_io", "ios_preview", "ios_receiver",
  "storage", "timers", "wire", "vos", "webm",
  "transport", "wav", "vos_io", "vos_controller", "vos_receiver", "logic",
  "ui", "host", "updater", "wiring" }
for _, name in ipairs(MODULES) do package.loaded["arkszept." .. name] = nil end
for _, name in ipairs(MODULES) do
  package.preload["arkszept." .. name] = function()
    return assert(loadfile("src/arkszept/" .. name .. ".lua"))()
  end
end
local loaded = {}
for _, name in ipairs(MODULES) do
  local m = require("arkszept." .. name)
  assert(m ~= nil, "modul " .. name .. " zwrocil nil")
  if type(m) == "table" then assert(not m._error, name .. ": " .. tostring(m._error)) end
  loaded[name] = m
  _G.arkszept[name] = m
end

local wiring, logic, wire, storage =
  loaded.wiring, loaded.logic, loaded.wire, loaded.storage

-- --- protokol linii + nagrywanie transkryptu ---
local sideName = "?"
local recording = false
local buffer = {}

local function send(line)
  io.write(line .. "\n")
  io.flush()
end

local function record(line)
  if recording then buffer[#buffer + 1] = line end
end

local function fail(msg)
  send("ERR " .. msg)
  io.flush()
  os.exit(1)
end

-- deterministyczna miara rozmiaru snapshotu (dlugosc serializacji z
-- sortowanymi kluczami); liczba sama w sobie NIE jest porownywana
-- miedzy produktami (serializatory roznia sie z definicji) — maskowana
-- po stronie node; wazne jest SAMO zdarzenie zapisu i jego klucz.
local function serLen(v)
  local t = type(v)
  if t == "string" then return #v end
  if t == "number" or t == "boolean" then return #tostring(v) end
  if t == "table" then
    local keys = {}
    for k in pairs(v) do keys[#keys + 1] = k end
    table.sort(keys, function(a, b) return tostring(a) < tostring(b) end)
    local n = 2
    for _, k in ipairs(keys) do
      n = n + tostring(k):len() + 1 + serLen(v[k]) + 1
    end
    return n
  end
  return 4
end

-- --- opakowanie powierzchni (jeden bufor chronologiczny) ---
do
  local stubSend = _G.send
  _G.send = function(cmd, show)
    record("SEND " .. tostring(cmd))
    return stubSend(cmd, show)
  end

  -- notki glownej konsoli: hecho(ORANGE .. " " .. tekst .. "\n") albo
  -- echo(tekst .. "\n"); od zera: bez koloru, bez znaku konca linii
  local function stripNotice(s)
    s = tostring(s)
    s = s:gsub("^#e08a3c%s+", "")
    s = s:gsub("\n$", "")
    return s
  end
  local stubHecho = _G.hecho
  _G.hecho = function(a, b)
    if b == nil then record("PRINT " .. stripNotice(a)) end
    return stubHecho(a, b)
  end
  local stubEcho = _G.echo
  _G.echo = function(a, b)
    if b == nil then record("PRINT " .. stripNotice(a)) end
    return stubEcho(a, b)
  end

  -- tempTimer w Mudlet: sekundy -> transkrypt w ms (jak norma)
  local stubTempTimer = _G.tempTimer
  _G.tempTimer = function(delay, fn, rep)
    local ms = math.floor((tonumber(delay) or 0) * 1000 + 0.5)
    record("TIMER set " .. ms)
    return stubTempTimer(delay, fn, rep)
  end
  -- stub nie modeluje killTimer (cancel w produkcie: pcall-guard);
  -- driver dopelnia kontrakt Mudleta: clr widoczne w transkrypcie
  _G.killTimer = function()
    record("TIMER clr")
    return true
  end
end

-- --- opakowanie persistu (klucze kanoniczne jak w normie) ---
do
  local stubSaveContacts = storage.saveContacts
  storage.saveContacts = function(contacts)
    record("STORE set " .. sideName .. ":arkszept.contacts "
      .. tostring(#contacts))
    return stubSaveContacts(contacts)
  end
  local stubSaveMachine = storage.saveMachineSnapshot
  storage.saveMachineSnapshot = function(name, snap)
    local key = sideName .. ":arkszept.v2.machine."
      .. string.lower(tostring(name))
    if snap == nil then
      record("STORE del " .. key)
    else
      record("STORE set " .. key .. " " .. tostring(serLen(snap)))
    end
    return stubSaveMachine(name, snap)
  end
  local stubSaveEntropy = storage.saveEntropySnapshot
  storage.saveEntropySnapshot = function(snap)
    local key = sideName .. ":arkszept.v2.entropy"
    if snap == nil then
      record("STORE del " .. key)
    else
      record("STORE set " .. key .. " " .. tostring(serLen(snap)))
    end
    return stubSaveEntropy(snap)
  end
  -- MP-07/4: preset TTL (F9) — norma trzyma go w LS pod kluczem kanonicznym
  -- "<char>:arkszept.v2.machine.<nazwa>.disappearing"; port zapisuje plik
  -- ttl.lua (inna architektura persistu). Mapowanie klucza 1:1 jak wyżej,
  -- żeby zapis był widoczny w transkrypcie różnicowym.
  local stubSaveTtl = storage.saveTtlSec
  storage.saveTtlSec = function(contactName, sec)
    local key = sideName .. ":arkszept.v2.machine."
      .. string.lower(tostring(contactName)) .. ".disappearing"
    if sec == nil then
      record("STORE del " .. key)
    else
      record("STORE set " .. key .. " " .. tostring(tostring(sec):len()))
    end
    return stubSaveTtl(contactName, sec)
  end
  -- MP-07/5: cooldowny IoS/VoS (F-7/V6) w normie leca przez storage
  -- (LS) pod kluczami globalnymi; port przez savePrefs Mudleta. Stub
  -- nie modeluje prefs, wiec driver dopisuje powierzchnie 1:1: zapis
  -- nagrywany w transkrypcie jak STORE normy (klucz + miara), wynik
  -- zawsze true (norma: storageSetAsync zwraca sukces zapisu).
  _G.savePrefs = function(key, value)
    record("STORE set " .. tostring(key) .. " " .. tostring(#tostring(value)))
    return true
  end
end

-- --- pomocniki wyjscia ---
local function bytesToHex(bytes)
  local parts = {}
  for i = 1, #bytes do parts[i] = string.format("%02x", bytes[i]) end
  return table.concat(parts)
end

local function jsonStr(s)
  s = tostring(s)
  s = s:gsub("[%z\1-\31\"\\]", function(ch)
    if ch == "\"" then return "\\\"" end
    if ch == "\\" then return "\\\\" end
    return string.format("\\u%04x", string.byte(ch))
  end)
  return "\"" .. s .. "\""
end

local function reactionsJson(list)
  local rs = {}
  for _, r in ipairs(list or {}) do
    rs[#rs + 1] = "{\"emoji\":" .. tostring(r.emoji)
      .. ",\"from\":" .. jsonStr(r.from) .. "}"
  end
  return "[" .. table.concat(rs, ",") .. "]"
end

local function historyJson(c)
  local items = {}
  for _, e in ipairs(c.history or {}) do
    local f = {}
    f[#f + 1] = "\"kind\":" .. jsonStr(e.kind or "msg")
    f[#f + 1] = "\"dir\":" .. jsonStr(e.dir or "")
    if e.channel ~= nil then f[#f + 1] = "\"channel\":" .. jsonStr(e.channel) end
    if e.text ~= nil then f[#f + 1] = "\"text\":" .. jsonStr(e.text) end
    if e.counter ~= nil then f[#f + 1] = "\"counter\":" .. tostring(e.counter) end
    if e.bearer ~= nil then f[#f + 1] = "\"bearer\":" .. jsonStr(e.bearer) end
    if e.ttlSec ~= nil then f[#f + 1] = "\"ttlSec\":" .. tostring(e.ttlSec) end
    if e.revealed then f[#f + 1] = "\"revealed\":true" end
    if e.plain then f[#f + 1] = "\"plain\":true" end
    if e.status ~= nil then f[#f + 1] = "\"status\":" .. jsonStr(e.status) end
    -- MP-07/5: wpisy IoS/VoS — deskryptor bez bajtow (obrazy portu trzyma
    -- plik pod path; norma trzyma bytes) i bez path/previewPath (sciezki
    -- plikowe z natury produktu; mapowanie 1:1 jak po stronie node)
    if e.image ~= nil then
      local im = e.image
      f[#f + 1] = "\"image\":{\"format\":" .. tostring(im.format)
        .. ",\"width\":" .. tostring(im.width)
        .. ",\"height\":" .. tostring(im.height)
        .. ",\"caption\":" .. jsonStr(im.caption or "") .. "}"
    end
    if e.voice ~= nil then
      local vo = e.voice
      f[#f + 1] = "\"voice\":{\"codecId\":" .. tostring(vo.codecId)
        .. ",\"durationMs\":" .. tostring(vo.durationMs)
        .. ",\"caption\":" .. jsonStr(vo.caption or "") .. "}"
    end
    if e.reactions and #e.reactions > 0 then
      f[#f + 1] = "\"reactions\":" .. reactionsJson(e.reactions)
    end
    if e.recipients then
      local ls = {}
      for _, l in ipairs(e.recipients) do
        local lf = {}
        lf[#lf + 1] = "\"name\":" .. jsonStr(l.name)
        lf[#lf + 1] = "\"status\":" .. jsonStr(l.status or "pending")
        if l.reason ~= nil then
          lf[#lf + 1] = "\"reason\":" .. jsonStr(l.reason)
        end
        if l.counter ~= nil then
          lf[#lf + 1] = "\"counter\":" .. tostring(l.counter)
        end
        if l.reactions and #l.reactions > 0 then
          lf[#lf + 1] = "\"reactions\":" .. reactionsJson(l.reactions)
        end
        ls[#ls + 1] = "{" .. table.concat(lf, ",") .. "}"
      end
      f[#f + 1] = "\"recipients\":[" .. table.concat(ls, ",") .. "]"
    end
    items[#items + 1] = "{" .. table.concat(f, ",") .. "}"
  end
  return "[" .. table.concat(items, ",") .. "]"
end

-- --- operacje produktu ---
local function op(sub, args)
  if sub == "add" then
    local n, g, d = args:match("^(%S+) (%S+) (%S+)$")
    if not n then error("add: oczekiwano <nazwa> <dopelniacz> <celownik>") end
    wiring.addContact(n, g, d)
    return
  end
  if sub == "pair" or sub == "accept" or sub == "reject" then
    local n = args:match("^(%S+)$")
    local c = n and wiring.find(n) or nil
    if not c then error(sub .. ": brak kontaktu " .. tostring(n)) end
    -- karmienie puli entropii przed keygenem (jak seedEntropy w
    -- test_pair_offer.lua; prog puli: ENTROPY_MIN_EVENTS w wire)
    for i = 1, 100 do wiring.stirEntropy(sub .. "-" .. i) end
    if sub == "pair" then logic.doPairClick(c)
    elseif sub == "accept" then logic.doAcceptClick(c)
    else logic.doRejectClick(c) end
    return
  end
  if sub == "text" then
    local n, txt = args:match("^(%S+) (.+)$")
    if not n then error("text: oczekiwano <nazwa> <tekst>") end
    local c = wiring.find(n)
    if not c then error("text: brak kontaktu " .. n) end
    logic.sendText(c, txt)
    return
  end
  if sub == "line" then
    if args == "" then error("line: oczekiwano pelnej linii gry") end
    stub.feedLine(args)
    return
  end
  if sub == "bearer" then
    -- nosnik kontaktu: RAM-only jak w produkcie (nil = szept)
    local n, b = args:match("^(%S+) (%S+)$")
    local c = n and wiring.find(n) or nil
    if not c then error("bearer: brak kontaktu " .. tostring(n)) end
    if b ~= "szept" and b ~= "telepatia" then
      error("bearer: zly nosnik " .. tostring(b))
    end
    c.bearer = b == "telepatia" and "telepatia" or nil
    return
  end
  if sub == "mc" then
    local hostName, targets, txt = args:match("^(%S+) ([%S,]+) (.+)$")
    if not hostName then
      error("mc: oczekiwano <host> <cel1,cel2,...> <tekst>")
    end
    local host = wiring.find(hostName)
    if not host then error("mc: brak hosta " .. hostName) end
    local list = {}
    for t in string.gmatch(targets, "[^,]+") do
      list[#list + 1] = t
    end
    logic.sendMulticast(host, txt, list)
    return
  end
  if sub == "react" then
    local n, idx = args:match("^(%S+) (%d+)$")
    local c = n and wiring.find(n) or nil
    if not c then error("react: brak kontaktu " .. tostring(n)) end
    -- ta sama regula co w adapterze normy: ostatni wpis przychodzacy
    -- z licznikiem
    local e = nil
    for i = #c.history, 1, -1 do
      local h = c.history[i]
      if h.dir == "in" and h.counter ~= nil then e = h break end
    end
    if not e then error("react: brak wpisu przychodzacego z licznikiem") end
    logic.sendReaction(c, e, tonumber(idx))
    return
  end
  if sub == "clock" then
    local ms = args:match("^(%d+)$")
    if not ms then error("clock: oczekiwano ms") end
    stub.advanceClock(tonumber(ms) / 1000)
    send("CLOCK OK")
    return
  end
  if sub == "ttl" then
    local n, sec = args:match("^(%S+) (%d+)$")
    local c = n and wiring.find(n) or nil
    if not c then error("ttl: brak kontaktu " .. tostring(n)) end
    local s = tonumber(sec)
    loaded.storage.saveTtlSec(c.name, s == 0 and nil or s)
    return
  end
  if sub == "reveal" then
    local n = args:match("^(%S+)$")
    local c = n and wiring.find(n) or nil
    if not c then error("reveal: brak kontaktu " .. tostring(n)) end
    local e = nil
    for i = #c.history, 1, -1 do
      local h = c.history[i]
      if h.dir == "in" and h.ttlSec ~= nil then e = h break end
    end
    if not e then error("reveal: brak wpisu TTL przychodzacego") end
    logic.revealTimed(c, e)
    return
  end
  if sub == "sweep" then
    local removed = logic.sweepExpired()
    send("SWEEP " .. tostring(removed))
    return
  end
  if sub == "unpair" then
    local n = args:match("^(%S+)$")
    local c = n and wiring.find(n) or nil
    if not c then error("unpair: brak kontaktu " .. tostring(n)) end
    local f = logic.doUnpairClick(c)
    if not f then error("unpair: operacja nie powiodla sie") end
    return
  end
  if sub == "reactx" then
    local n, cnt, idx = args:match("^(%S+) (%d+) (%d+)$")
    local c = n and wiring.find(n) or nil
    if not c then error("reactx: brak kontaktu " .. tostring(n)) end
    local e = nil
    for _, h in ipairs(c.history) do
      if h.counter == tonumber(cnt) then e = h break end
    end
    if not e then error("reactx: brak wpisu o liczniku " .. cnt) end
    logic.sendReaction(c, e, tonumber(idx))
    return
  end
  if sub == "restart" then
    -- restart = ponowny bootstrap; nagrywanie wylaczone — warstwa
    -- startowa hosta poza granica porownania (jak w RESET)
    recording = false
    buffer = {}
    wiring.bootstrap()
    buffer = {}
    recording = true
    return
  end
  if sub == "state" then
    local n = args:match("^(%S+)$")
    local c = n and wiring.find(n) or nil
    if not c then error("state: brak kontaktu " .. tostring(n)) end
    local fp8 = c.machine.fp8
    if type(fp8) == "table" and #fp8 == 8 then
      send("STATE " .. tostring(c.machine.state) .. " "
        .. bytesToHex(fp8) .. " " .. wire.sasFromFp8(fp8))
    else
      send("STATE " .. tostring(c.machine.state) .. " - -")
    end
    return
  end
  if sub == "history" then
    local n = args:match("^(%S+)$")
    local c = n and wiring.find(n) or nil
    if not c then error("history: brak kontaktu " .. tostring(n)) end
    send("HISTORY " .. historyJson(c))
    return
  end
  if sub == "image" then
    -- MP-07/5: wysylka IoS — wejscie FAKEIMG 1280x960 do rungu 0 AVIF
    -- (peer ma bit2 w obu ukladach), podpis, wysylka ze spokojnego GOTOWY
    local n, cap = args:match("^(%S+) (.+)$")
    if not n then error("image: oczekiwano <nazwa> <podpis>") end
    local c = wiring.find(n)
    if not c then error("image: brak kontaktu " .. n) end
    local dir = stub.state().config.home .. "/arkszept"
    os.execute('mkdir -p "' .. dir .. '"')
    local path = dir .. "/gold-input.img"
    local t = fakeImgBytes(1280, 960, 64)
    local parts = {}
    for i = 1, #t do parts[i] = string.char(t[i]) end
    writeAll(path, table.concat(parts))
    local controller = wiring.iosPreview
    if not controller then error("image: brak kontrolera ios") end
    local started, startErr = controller:startFile(c, path, nil)
    if not started then
      error("image: startFile: "
        .. tostring(startErr and startErr.message or startErr))
    end
    if controller.status ~= "ready" then
      error("image: status " .. tostring(controller.status)
        .. " (oczekiwano ready)")
    end
    local captioned, capErr = controller:setCaption(cap, nil)
    if not captioned then
      error("image: setCaption: "
        .. tostring(capErr and capErr.message or capErr))
    end
    local sent = controller:send()
    if not sent or sent.ok ~= true then
      error("image: send: " .. tostring(sent and sent.reason or "brak wyniku"))
    end
    controller:finishSend()
    return
  end
  if sub == "voice" then
    -- MP-07/5: wysylka VoS — PCM 24000 probek @8000 fill 9000 (przetrwa
    -- trimSilence) = 3000 ms; podglad jak po finishRecording; kodek 0
    -- (drabinka bez diety — atrapie brak opus/diet)
    local n, cap = args:match("^(%S+) (.+)$")
    if not n then error("voice: oczekiwano <nazwa> <podpis>") end
    local c = wiring.find(n)
    if not c then error("voice: brak kontaktu " .. n) end
    local dir = stub.state().config.home .. "/arkszept"
    os.execute('mkdir -p "' .. dir .. '"')
    local pcmPath = dir .. "/gold-voice.wav"
    fakeWav(pcmPath, 24000, 9000, 8000)
    local controller = wiring.vosController
    if not controller then error("voice: brak kontrolera vos") end
    controller.preview = {
      pcmPath = pcmPath, durationMs = 3000, sampleRate = 8000,
      caption = "", sourceName = nil, cut = false, cutToMs = 8720,
    }
    local captioned, capErr = controller:setCaption(cap)
    if not captioned then
      error("voice: setCaption: "
        .. tostring(capErr and capErr.message or capErr))
    end
    local doneResult = nil
    logic.sendVosPreview(c, controller, { c.name },
      function(r) doneResult = r end)
    if not doneResult or doneResult.ok ~= true then
      error("voice: sendVosPreview: "
        .. tostring(doneResult and doneResult.reason or "brak wyniku"))
    end
    return
  end
  error("nieznana operacja: " .. tostring(sub))
end

send("LOADED " .. #MODULES)

while true do
  local line = io.read("*l")
  if not line then break end -- koniec strumienia: naturalny koniec
  local sp = string.find(line, " ", 1, true)
  local tag = sp and line:sub(1, sp - 1) or line
  local rest = sp and line:sub(sp + 1) or ""

  if tag == "PING" then
    send("PONG 1")
  elseif tag == "RESET" then
    local side, seed = rest:match("^(%S+) (%d+)$")
    if not side or not seed then fail("RESET: oczekiwano <strona> <seed>") end
    math.randomseed(tonumber(seed))
    sideName = side
    _G.gmcp = { Char = { Name = { name = side } } }
    -- bootstrap z nagrywaniem wylaczonym: warstwa startowa hosta
    -- (timery audio/update/sweep, powiadomienia startowe) nie ma
    -- odpowiednika w granicy normy (logic.init) i poza ta granica
    -- porownania zostaje — bufor czyszczony, nagrywanie od READY
    recording = false
    buffer = {}
    wiring.bootstrap()
    buffer = {}
    recording = true
    send("READY " .. side)
  elseif tag == "EPOCH" then
    local sec = tonumber(rest)
    if not sec then fail("EPOCH: oczekiwano liczby sekund") end
    stub.state().config.clock = sec
    send("EPOCH OK")
  elseif tag == "OP" then
    local sub = rest:match("^(%S+)") or ""
    local args = rest:sub(#sub + 2)
    local ok, err = pcall(op, sub, args)
    if not ok then fail("OP " .. sub .. ": " .. tostring(err)) end
    for _, l in ipairs(buffer) do send(l) end
    buffer = {}
    send("OK " .. sub)
  elseif tag == "QUIT" then
    os.exit(0)
  else
    fail("nieznana komenda: " .. line)
  end
end
os.exit(0)
