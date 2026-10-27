-- F9A: getEpoch() w Mudlecie zwraca sekundy; wspolny zegar logiki ma ms.
package.path = "./src/?.lua;./src/?/init.lua;" .. package.path
local logic = require("arkszept.logic")

local function run()
  local previous = rawget(_G, "getEpoch")
  _G.getEpoch = function() return 1793067829.995 end
  local ok, value = pcall(logic.nowMs)
  _G.getEpoch = previous
  assert(ok, tostring(value))
  assert(math.abs(value - 1793067829995) < 0.001,
    "getEpoch musi byc przeliczone z sekund na ms, wynik=" .. tostring(value))
  print("NOWMS OK: getEpoch sekundy -> ms")
end

return run
