-- arkszept/wiring — Fala B: pompowanie linii/GMCP do spinu GUI i
-- sprzatanie sesji. Straznicy tekstowe (konwencja test_ingest.lua):
-- domkniecia transportowe wzywaja pushGuiLine, handlery GMCP wzywaja
-- pushGuiGmcp, a sysExit/sysUninstall zatrzymuja sesje GUI. Provider
-- binarki helpera czyta audio runtime (info.path przy state ready).
local function read(path)
  local f = assert(io.open(path, "rb"), "brak pliku: " .. path)
  local s = f:read("*a")
  f:close()
  return s
end

local SRC = read("src/arkszept/wiring.lua")

local function assertIn(good, hay, what)
  assert(string.find(hay, good, 1, true), what .. " nie zawiera: " .. good)
end

local function fnBody(name)
  local i = string.find(SRC, "function " .. name .. "(", 1, true)
  if not i then
    i = string.find(SRC, "function M." .. name .. "(", 1, true)
  end
  assert(i, "brak funkcji " .. name)
  local j = string.find(SRC, "\nend", i + 1, true)
  if j then return string.sub(SRC, i, j) end
  return string.sub(SRC, i, i + 4000)
end

-- Provider binarki: wiring podpina go w attach na gui_session i czyta
-- sciezke helpera z audio runtime dopiero gdy ready.
local function t_provider_binarki()
  assertIn('arkszept.gui_session', SRC, "require gui_session (wiring)")
  local attach = fnBody("M.attach")
  assertIn("setBinaryProvider", attach, "attach podpina provider")
  assertIn('audio.state == "ready"', attach, "provider czeka na audio ready")
  assertIn("audio.info.path", attach, "provider czyta info.path")
end

-- Zamkniecia transportowe pchaja surowa linie do spinu GUI (webview
-- dostaje linie jak w www: na kazdej pasujacej sciezce przychodzacej).
local function t_pushline_w_zamknieciach()
  local attach = fnBody("M.attach")
  assertIn("pushGuiLine", attach, "attach uzywa pushGuiLine")
  local _, closures = attach:gsub("pushGuiLine%(line%)", "")
  assert(closures >= 3, "pushGuiLine(line) w 3 zamknieciach przychodzacych: "
    .. tostring(closures))
  assertIn('pcall(require, "arkszept.gui_session")', SRC,
    "require gui_session przez pcall (bramka)")
end

-- Handlery GMCP pchaja paczki do spinu: Objects.Nums zastepuje widoczny
-- zbior, Objects.Data domyka dane obiektow, Char.Name przenosi postac.
local function t_pushgmcp_w_handlerach()
  local nums = fnBody("onObjectsNums")
  assertIn('pushGuiGmcp("Objects.Nums"', nums, "Nums -> pushGmcp")
  local data = fnBody("onObjectsData")
  assertIn('pushGuiGmcp("Objects.Data"', data, "Data -> pushGmcp")
  local name = fnBody("onCharacterName")
  assertIn('pushGuiGmcp("Char.Name"', name, "Char.Name -> pushGmcp")
end

-- Sprzatanie: sysExitEvent i sysUninstallPackage zatrzymuja spin GUI
-- (helper dostaje POST /shutdown przez mostek).
local function t_stop_w_teardownach()
  local exitBody = fnBody("onSysExitEvent")
  assertIn("stopGui()", exitBody, "sysExitEvent stopuje GUI")
  local uninstall = fnBody("onSysUninstallPackage")
  assertIn("stopGui()", uninstall, "sysUninstallPackage stopuje GUI")
end

return function()
  t_provider_binarki()
  t_pushline_w_zamknieciach()
  t_pushgmcp_w_handlerach()
  t_stop_w_teardownach()
end
