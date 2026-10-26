-- F7: trwale bajty obrazow maja ten sam cykl zycia co wpis historii.
local stub = assert(loadfile("tests/lua/mudlet_stub.lua"))()
stub.install()
os.execute('rm -rf "' .. stub.state().config.home .. '"')
os.execute('mkdir -p "' .. stub.state().config.home .. '/arkszept"')
package.loaded["arkszept.storage"] = nil
package.preload["arkszept.storage"] = function()
  return assert(loadfile("src/arkszept/storage.lua"))()
end
local storage = require("arkszept.storage")

local function exists(path)
  local f = io.open(path, "rb"); if f then f:close(); return true end; return false
end

local function t_preview_i_unikalne_nazwy()
  local decoded = stub.state().config.home .. "/decoded.png"
  local f = assert(io.open(decoded, "wb")); f:write("PNG\0\255"); f:close()
  local first = storage.saveImagePreview("Peer", decoded)
  local second = storage.saveImagePreview("Peer", decoded)
  assert(first and second and first ~= second, "dwa obrazy w tej samej sekundzie nie nadpisuja sie")
  assert(first:match("%.png$") and second:match("%.png$"), "preview zawsze PNG")
  assert(exists(first) and exists(second), "kanoniczne bajty zapisane w profilu")
  os.remove(decoded)
end

local function t_ttl_i_ewiccja_usuwaja_wszystkie_pliki()
  local dir = stub.state().config.home .. "/arkszept/img"
  os.execute('mkdir -p "' .. dir .. '"')
  local paths = { dir .. "/a.png", dir .. "/a.avif", dir .. "/overlay.png" }
  for _, path in ipairs(paths) do
    local f = assert(io.open(path, "wb")); f:write("x"); f:close()
  end
  storage.removeImageFiles({ path = paths[1], sourcePath = paths[2], previewPath = paths[3] })
  for _, path in ipairs(paths) do assert(not exists(path), "plik usuniety: " .. path) end
  -- Idempotentnosc: powtorne TTL/teardown nie jest bledem.
  storage.removeImageFiles({ path = paths[1], sourcePath = paths[2], previewPath = paths[3] })
end

return function()
  t_preview_i_unikalne_nazwy()
  t_ttl_i_ewiccja_usuwaja_wszystkie_pliki()
  print("IOS FILES OK: 2 grupy")
end
