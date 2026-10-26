-- ArkSzept Mudlet — deklaracja zdolnosci (caps, spec protokolu v1).
-- Baza 0x12 (IoS PNG/JPEG + reakcje) dziala bez helpera. Dodatkowe bity
-- sa reklamowane wylacznie po gotowym probe realnych mozliwosci helpera.
-- bit3 pozostaje zawsze zerem; 0x3f dotyczy tylko tolerancji parsera.
local ARKSZEPT_CAPS = 0x12

local M = {}
M.ARKSZEPT_CAPS = ARKSZEPT_CAPS

local function supports(runtime, capability)
  return type(runtime) == "table" and type(runtime.supports) == "function"
    and runtime:supports(capability) == true
end

local function supportsAll(runtime, capabilities)
  for _, capability in ipairs(capabilities) do
    if not supports(runtime, capability) then return false end
  end
  return true
end

function M.forRuntime(runtime)
  local value = ARKSZEPT_CAPS
  if supportsAll(runtime, { "captureApi", "codec2", "audioDecode", "playback" }) then
    value = value + 0x01 -- VoS
  end
  if supports(runtime, "avif") then value = value + 0x04 end
  if supportsAll(runtime, { "opus", "diet" }) then value = value + 0x20 end
  return value
end

return M
