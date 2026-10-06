-- arkszept/timers.lua — opakowanie tempTimer/killTimer.
-- Powod: testowalnosc (stub w tests/lua) i jedno miejsce, w ktorym
-- logika zaklada interfejs timerow zamiast bezposrednio dzwonic
-- do API Mudleta. Grace period parowania (GRACE_MS z wire.lua) idzie
-- przez te interfejsy.

local M = {}

-- Aktywne handlery wg klucza (klucz = nazwa logiczna timera).
local active = {}

-- afterMs: opoznienie w ms; fn: funkcja. Zwraca klucz.
function M.after(key, afterMs, fn)
  M.cancel(key)
  local id = tempTimer(afterMs / 1000.0, fn)
  active[key] = id
  return id
end

-- Timer cykliczny (rp setInterval): seconds w sekundach, fn co tick.
-- Guard na brak tempTimer (testy czysto-Lua) — zwraca nil.
function M.every(key, seconds, fn)
  M.cancel(key)
  if type(tempTimer) ~= "function" then return nil end
  local id = tempTimer(seconds, fn, true) -- repeating
  active[key] = id
  return id
end

function M.cancel(key)
  local id = active[key]
  if id ~= nil then
    pcall(killTimer, id)
    active[key] = nil
  end
end

function M.cancelAll()
  for key in pairs(active) do
    M.cancel(key)
  end
end

-- Czy timer o danym kluczu jeszcze tyka?
function M.pending(key)
  return active[key] ~= nil
end

return M
