-- Runner testów czysto-Lua (PLAN.md §6.4): stdlib-only, Lua 5.1.
-- Discovery: pliki test_*.lua w katalogu runnera. Każdy plik zwraca
-- funkcję run() z asercjami; błąd = fail. Exit code: 0 = wszystko zielone.
local dir = arg and arg[0] and arg[0]:match("^(.*)/[^/]*$") or "."
dir = dir == "" and "." or dir

local files = {}
for f in io.popen('ls "' .. dir .. '"'):lines() do
  if f:match("^test_.*%.lua$") then table.insert(files, f) end
end
table.sort(files)

local passed, failed = 0, 0
for _, f in ipairs(files) do
  local chunk, err = loadfile(dir .. "/" .. f)
  if not chunk then
    print("ERROR " .. f .. ": " .. tostring(err))
    failed = failed + 1
  else
    local ok, run_err = pcall(chunk)
    if ok and type(run_err) == "function" then
      ok, run_err = pcall(run_err)
    end
    if ok then
      print("PASS  " .. f)
      passed = passed + 1
    else
      print("FAIL  " .. f .. ": " .. tostring(run_err))
      failed = failed + 1
    end
  end
end

print(string.format("SUMMARY lua: %d passed, %d failed", passed, failed))
os.exit(failed > 0 and 1 or 0)
