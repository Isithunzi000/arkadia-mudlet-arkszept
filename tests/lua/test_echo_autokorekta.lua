-- Testy MP-08/3a — tolerancja kropki autokorekty w korelacji wlasnego
-- echa ramki. Autokorekta gry (opcja postaci) konczy echo zdaniowa
-- kropka, ktorej armor base32 nigdy nie nosi; porownanie payloadu
-- dopuszcza dokladnie jedna koncowa kropke po stronie echa. Bez tego
-- wlasna ramka kontrolna spadala do sciezki obcego echa i szyfrogram
-- ladowal na ekranie, a kropkowane echo nie zamykaloby korelacji
-- bledow wysylki. Norma: wire.js v4.2.4 (EchoTracker + SendErrorTracker,
-- 2026-12-14). Runner: tests/lua/run.lua.

-- --- instalacja modulow jak w wrap XML (M2a) ---
local function loadCrypto(name)
  local chunk = assert(loadfile("src/arkszept/crypto_lua/" .. name))
  return chunk()
end
_G.arkszept = { crypto = {} }
_G.arkszept.crypto.sha256 = loadCrypto("sha256.lua")
_G.SHA256_MODULE = setmetatable({}, { __index = function(_, k)
  return _G.arkszept.crypto.sha256[k] end })
_G.arkszept.crypto.hmac = loadCrypto("hmac.lua")
_G.HMAC_MODULE = setmetatable({}, { __index = function(_, k)
  return _G.arkszept.crypto.hmac[k] end })
_G.arkszept.crypto.hkdf = loadCrypto("hkdf.lua")
_G.arkszept.crypto.aes_gcm = loadCrypto("aes_gcm.lua")
_G.arkszept.crypto.x25519 = loadCrypto("x25519.lua")
_G.arkszept.base32 = assert(loadfile("src/arkszept/base32.lua"))()
_G.arkszept.utf8 = assert(loadfile("src/arkszept/utf8.lua"))()

local W = assert(loadfile("src/arkszept/wire.lua"))()

local function run()
  -- --- EchoTracker: echo kontrolne z kropka autokorekty ---
  do
    local hits = 0
    local e = W.newEchoTracker{
      timeoutMs = 1000,
      setTimeoutFn = function() return 1 end,
      clearTimeoutFn = function() end,
      onMatch = function() hits = hits + 1 end,
      onTimeout = function() end,
    }
    e.register("k1", { payload = "AAAA", recipient = "Ktos", bearer = "szept" })
    assert(e.matchEcho("k1", { payload = "AAAA.", recipient = "Ktos", bearer = "szept" }),
      "echo kontrolne z kropka autokorekty koreluje")
    assert(hits == 1, "onMatch raz")
    assert(not e.has("k1"), "trafienie z kropka konsumuje wpis")

    e.register("k2", { payload = "BBBB", recipient = "Ktos", bearer = "szept" })
    assert(not e.matchEcho("k2", { payload = "BBBB..", recipient = "Ktos", bearer = "szept" }),
      "dwie kropki nie sa tolerowane")
    assert(e.matchEcho("k2", { payload = "BBBB", recipient = "Ktos", bearer = "szept" }),
      "wpis bez kropki nadal koreluje")

    e.register("k3", { payload = "CCCC", recipient = "Ktos", bearer = "szept" })
    assert(not e.matchEcho("k3", { payload = "CCCC.", recipient = "Inny", bearer = "szept" }),
      "kropka nie zastepuje zgodnosci adresata")
    assert(not e.matchEcho("k3", { payload = "CCCC.", recipient = "Ktos", bearer = "telepatia" }),
      "kropka nie zastepuje zgodnosci nosnika")

    e.register("k4", { payload = "DDDD", recipient = "Ktos", bearer = "szept" })
    assert(not e.matchEcho("k4", { payload = "DDDD.X", recipient = "Ktos", bearer = "szept" }),
      "kropka w srodku nie jest tolerowana")
  end

  -- --- SendErrorTracker: echo wysylki z kropka autokorekty ---
  do
    local now = 0
    local s = W.newSendErrorTracker{timeoutMs = 10, now = function() return now end}

    s.register("szept-kropka", { recipient = "Ktos", payload = "abc", bearer = "szept" })
    assert(s.matchEcho{recipient = "Ktos", payload = "abc.", bearer = "szept"},
      "echo szeptu z kropka autokorekty zamyka korelacje bledu")
    assert(not s.matchEcho{recipient = "Ktos", payload = "abc.", bearer = "szept"},
      "trafienie z kropka jest jednorazowe")

    s.register("szept-podwojna", { recipient = "Ktos", payload = "abc", bearer = "szept" })
    assert(not s.matchEcho{recipient = "Ktos", payload = "abc..", bearer = "szept"},
      "dwie kropki nie sa tolerowane")

    s.register("tele-podwojna", { recipient = "Ktos", payload = "mysl", bearer = "telepatia" })
    assert(not s.matchEcho{recipient = "Ktos", payload = "mysl..", bearer = "telepatia"},
      "telepatia: dwie kropki poza drabinka (jedna juz kontraktowo)")

    s.clear()
    s.register("tele-jedna", { recipient = "Ktos", payload = "mysl", bearer = "telepatia" })
    assert(s.matchEcho{recipient = "Ktos", payload = "mysl.", bearer = "telepatia"},
      "telepatia: istniejaca drabinka kropki bez zmian")

    s.clear()
    s.register("adresat", { recipient = "Ktos", payload = "abc", bearer = "szept" })
    assert(not s.matchEcho{recipient = "Inny", payload = "abc.", bearer = "szept"},
      "kropka nie zastepuje zgodnosci adresata w SendErrorTracker")
  end
end

return run
