-- Strażnik metadanych źródeł (część lua, PLAN.md §6.3 M0): format wersji,
-- stempela i caps — czysto tekstowo, stdlib-only.
local function read(rel)
  local f = assert(io.open("src/arkszept/" .. rel, "r"))
  local s = f:read("*a")
  f:close()
  return s
end

return function()
  local version = read("version.lua")
  assert(version:match('local ARKSZEPT_VERSION = "%d+%.%d+%.%d+"'),
    "version.lua: brak poprawnego ARKSZEPT_VERSION")

  local build = read("build.lua")
  assert(build:match('local ARKSZEPT_BUILD%s+= "%d%d%-%d%d%-%d%d%d%d"'),
    "build.lua: brak poprawnego stempla ARKSZEPT_BUILD (DD-MM-YYYY)")
  assert(loadfile("src/arkszept/build.lua"))()
  assert(loadfile("src/arkszept/bootstrap.lua"))()

  local caps = read("caps.lua")
  assert(caps:match("local ARKSZEPT_CAPS = 0x%x+"),
    "caps.lua: brak poprawnej deklaracji ARKSZEPT_CAPS")
end
