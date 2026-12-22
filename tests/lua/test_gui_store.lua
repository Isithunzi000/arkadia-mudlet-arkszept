package.path = "./src/?.lua;./src/?/init.lua;" .. package.path
local okModule, guiStore = pcall(require, "arkszept.gui_store")
assert(okModule, "brak produkcyjnego modulu src/arkszept/gui_store.lua")

local baseDir = os.tmpname()
os.remove(baseDir)

local function listNamesLua(dir)
  local names = {}
  local p = io.popen('ls -A "' .. dir .. '" 2>/dev/null')
  if p then
    for line in p:lines() do names[#names + 1] = line end
    p:close()
  end
  return names
end

local function removeDirLua(dir)
  os.execute('rm -rf "' .. dir .. '"')
end

-- Prosty lfs-atrapa dla domyslnego fs na prawdziwych plikach (bez modulu C lfs).
local function makeFakeLfs()
  return {
    mkdir = function(p)
      os.execute('mkdir -p "' .. p .. '" 2>/dev/null')
      return true
    end,
    attributes = function(p, field)
      local d = io.popen('test -d "' .. p .. '" && echo yes 2>/dev/null')
      local out = d and d:read("*a") or ""
      if d then d:close() end
      if out:find("yes") then return field == "mode" and "directory" or 1 end
      return nil
    end,
    dir = function(p)
      local names = listNamesLua(p)
      local i = 0
      return function()
        i = i + 1
        return names[i]
      end, names
    end,
  }
end

local tests = {}
local function test(name, fn)
  tests[#tests + 1] = { name = name, fn = fn }
end

test("walidacja konstruktora gui_store", function()
  assert(pcall(guiStore.new, nil) == false)
  assert(pcall(guiStore.new, "x") == false)
  assert(pcall(guiStore.new, {}) == false)
  assert(pcall(guiStore.new, { dir = 5 }) == false)
  assert(pcall(guiStore.new, { dir = "" }) == false)
end)

test("helper walidacji nazw plikow i hex", function()
  assert(guiStore.keyFromName(nil) == nil)
  assert(guiStore.keyFromName(123) == nil)
  assert(guiStore.keyFromName("notes.txt") == nil)
  assert(guiStore.keyFromName("a.kv") == nil)
  assert(guiStore.keyFromName(".kv") == nil)
  assert(guiStore.keyFromName("2e.kv") == ".")
  assert(guiStore.hexEncode("a/b") == "612f62")
end)

test("domyslny fs z lfs tabela: pelny cykl na plikach", function()
  local savedLfs = rawget(_G, "lfs")
  _G.lfs = makeFakeLfs()
  local dir = baseDir .. "-default"
  local s = guiStore.new({ dir = dir })
  _G.lfs = savedLfs

  assert(s:ensureDir() == true)
  assert(s:ensureDir() == true)
  assert(next(s:loadAll()) == nil)

  local k1 = "boria:arkszept.voice_ptt"
  assert(s:set(k1, "1") == true)
  assert(s:set("global:polskie", "Zażółć gęślą jaźń / ścieżka\\z\\*") == true)
  local all1 = s:loadAll()
  assert(all1[k1] == "1")
  assert(all1["global:polskie"] == "Zażółć gęślą jaźń / ścieżka\\z\\*")
  assert(s:set(k1, "0") == true)
  assert(s:loadAll()[k1] == "0")
  assert(s:remove(k1) == true)
  assert(s:remove(k1) == false)
  assert(s:remove("nie:ma") == false)
  assert(s:loadAll()[k1] == nil)

  local s2
  _G.lfs = makeFakeLfs()
  s2 = guiStore.new({ dir = dir })
  _G.lfs = savedLfs
  assert(s2:loadAll()["global:polskie"] ~= nil)
  assert(s:set("k", "v") == true)
  assert(s:remove("k") == true)
  removeDirLua(dir)
end)

test("domyslny fs bez lfs: galaz nieobslugiwana", function()
  local saved = rawget(_G, "lfs")
  _G.lfs = nil
  local s1 = guiStore.new({ dir = baseDir .. "-nolfs" })
  _G.lfs = saved
  assert(s1:ensureDir() == false)
  assert(s1:set("a", "b") == false)
  assert(next(s1:loadAll()) == nil)
  assert(s1:remove("a") == false)
end)

test("walidacja argumentow set i remove", function()
  local dir = baseDir .. "-args"
  local s = guiStore.new({ dir = dir, fs = {
    mode = function() return "directory" end,
    mkdir = function() return true end,
    dir = function() return function() return nil end, {} end,
    open = io.open, rename = os.rename, remove = os.remove,
  } })
  assert(s:set(nil, "x") == false)
  assert(s:set(123, "x") == false)
  assert(s:set("", "x") == false)
  assert(s:set("ok", 123) == false)
  assert(s:set("ok", nil) == false)
  assert(s:remove(nil) == false)
  assert(s:remove(42) == false)
  assert(s:remove("") == false)
  removeDirLua(dir)
end)

test("sciezki bledow systemu plikow przez wstrzykniety fs", function()
  local dir = baseDir .. "-stub"
  local realOpen = io.open
  local state = {
    mode = "directory",
    mkdirOk = true,
    openTmp = "real",
    readMode = "real",
    dirMode = "real",
  }
  local renameSeq = {}
  local fakeFs = {
    mode = function() return state.mode end,
    mkdir = function() return state.mkdirOk end,
    open = function(path, mode)
      if mode == "wb" then
        if state.openTmp == "nil" then return nil end
        if state.openTmp == "err" then
          return {
            write = function() error("disk full") end,
            close = function() error("close ignored") end,
          }
        end
        return realOpen(path, mode)
      end
      if state.readMode == "open_throw" then error("open boom") end
      if state.readMode == "nil" then return nil end
      if state.readMode == "read_err" then
        return { read = function() error("read err") end, close = function() end }
      end
      if state.readMode == "read_num" then
        return { read = function() return 42 end, close = function() end }
      end
      return realOpen(path, mode)
    end,
    rename = function(a, b)
      if #renameSeq == 0 then return os.rename(a, b) end
      local r = table.remove(renameSeq, 1)
      if r == "real" then return os.rename(a, b) end
      return r
    end,
    remove = os.remove,
    dir = function(p)
      if state.dirMode == "err" then error("dir error") end
      if state.dirMode == "niliter" then return nil end
      local names = listNamesLua(p)
      local i = 0
      return function()
        i = i + 1
        return names[i]
      end, names
    end,
  }

  local s = guiStore.new({ dir = dir, fs = fakeFs })
  -- mkdir true/false i real mkdir tworzy katalog dla pozniejszych plikow:
  os.execute('mkdir -p "' .. dir .. '"')
  state.mode = nil
  state.mkdirOk = true
  assert(s:ensureDir() == true)
  state.mkdirOk = false
  assert(s:ensureDir() == false)
  assert(s:set("a", "b") == false)
  state.mode = "directory"
  state.mkdirOk = true

  state.openTmp = "nil"
  assert(s:set("a", "b") == false)
  state.openTmp = "err"
  assert(s:set("a", "b") == false)
  state.openTmp = "real"

  renameSeq = { false, true }
  assert(s:set("win1", "v1") == true)
  renameSeq = { false, false }
  assert(s:set("win2", "v2") == false)
  renameSeq = {}
  assert(s:set("win3", "v3") == true)

  assert(type(s:loadAll()) == "table")
  local function writeRaw(name, content)
    local f = realOpen(dir .. "/" .. name, "wb")
    f:write(content)
    f:close()
  end
  writeRaw("notes.txt", "x")
  writeRaw("abc.kv", "x")
  writeRaw(guiStore.hexEncode("k1") .. ".kv", "wartosc")
  assert(s:loadAll()["k1"] == "wartosc")

  state.dirMode = "err"
  assert(next(s:loadAll()) == nil)
  state.dirMode = "niliter"
  assert(next(s:loadAll()) == nil)
  state.dirMode = "real"

  state.readMode = "open_throw"
  assert(next(s:loadAll()) == nil)
  state.readMode = "nil"
  assert(type(s:loadAll()) == "table")
  state.readMode = "read_err"
  assert(next(s:loadAll()) == nil)
  state.readMode = "read_num"
  assert(next(s:loadAll()) == nil)
  state.readMode = "real"

  state.mode = nil
  state.mkdirOk = false
  assert(next(s:loadAll()) == nil)

  removeDirLua(dir)
end)

return function()
  for _, t in ipairs(tests) do
    local ok, err = pcall(t.fn)
    if not ok then error(t.name .. ": " .. tostring(err), 2) end
  end
  removeDirLua(baseDir .. "-real")
  print("GUI_STORE OK: " .. #tests .. " testow")
end
