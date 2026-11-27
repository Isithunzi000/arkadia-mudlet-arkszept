-- F8: publiczne caps wynikaja wylacznie z gotowego runtime i realnego probe.
package.path = "./src/?.lua;./src/?/init.lua;" .. package.path
local caps = require("arkszept.caps")

local tests = {}
local function test(name, fn) tests[#tests + 1] = { name = name, fn = fn } end
local function eq(actual, expected, label)
  assert(actual == expected, string.format("%s: oczekiwano 0x%02x, jest %s",
    label, expected, type(actual) == "number" and string.format("0x%02x", actual)
      or tostring(actual)))
end

local FULL = {
  captureApi = true, codec2 = true, audioDecode = true, playback = true,
  avif = true, webp = true, opus = true, diet = true,
}
local function runtime(state, capabilities)
  local r = { state = state, capabilities = capabilities or {} }
  function r:supports(name)
    return self.state == "ready" and self.capabilities[name] == true
  end
  return r
end
local function copyExcept(missing)
  local capabilities = {}
  for name, value in pairs(FULL) do capabilities[name] = value end
  if missing then capabilities[missing] = nil end
  return capabilities
end

test("bezpieczna baza przed probe i po kazdej degradacji", function()
  assert(type(caps.forRuntime) == "function", "brak caps.forRuntime")
  eq(caps.ARKSZEPT_CAPS, 0x12, "stala bazowa")
  eq(caps.forRuntime(nil), 0x12, "brak runtime")
  for _, state in ipairs({ "new", "probing", "unavailable", "stopped" }) do
    eq(caps.forRuntime(runtime(state, FULL)), 0x12, state)
  end
  eq(caps.forRuntime(runtime("ready", {})), 0x12, "pusty probe")
end)

test("pelny probe reklamuje dokladnie 0x37 bez bitu legacy", function()
  local value = caps.forRuntime(runtime("ready", FULL))
  eq(value, 0x37, "pelny helper")
  eq(value % 16 >= 8 and 1 or 0, 0, "bit3 legacy")
end)

test("VoS wymaga przechwytywania, Codec2, dekodowania i odtwarzania", function()
  for _, name in ipairs({ "captureApi", "codec2", "audioDecode", "playback" }) do
    eq(caps.forRuntime(runtime("ready", copyExcept(name))), 0x36,
      "brak " .. name)
  end
end)

test("AVIF i Opus-diet maja niezalezne negatywy", function()
  eq(caps.forRuntime(runtime("ready", copyExcept("avif"))), 0x33, "brak avif")
  eq(caps.forRuntime(runtime("ready", copyExcept("opus"))), 0x17, "brak opus")
  eq(caps.forRuntime(runtime("ready", copyExcept("diet"))), 0x17, "brak diet")
end)

test("pojedyncze galezie nie wlaczaja obcych bitow", function()
  eq(caps.forRuntime(runtime("ready", { avif = true })), 0x16, "tylko avif")
  eq(caps.forRuntime(runtime("ready", { opus = true, diet = true })), 0x32,
    "tylko opus-diet")
  eq(caps.forRuntime(runtime("ready", {
    captureApi = true, codec2 = true, audioDecode = true, playback = true,
    syntheticMarker = true,
  })), 0x13, "tylko VoS; fixture nie dodaje caps")
end)

test("pusta lista zdolnosci jest spelniona bez wywolania runtime", function()
  local index = 1
  local supportsAll
  while true do
    local name, value = debug.getupvalue(caps.forRuntime, index)
    assert(name, "brak upvalue supportsAll")
    if name == "supportsAll" then
      supportsAll = value
      break
    end
    index = index + 1
  end
  local calls = 0
  local probe = runtime("ready", FULL)
  function probe:supports(name)
    calls = calls + 1
    return true
  end
  eq(supportsAll(probe, {}) and 1 or 0, 1, "pusta lista")
  eq(calls, 0, "liczba wywolan runtime")
end)

return function()
  for _, t in ipairs(tests) do t.fn(); print("PASS caps/" .. t.name) end
  print("CAPS OK: " .. #tests .. " grup")
end
