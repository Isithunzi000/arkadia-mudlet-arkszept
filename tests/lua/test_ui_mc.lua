-- Testy M6b — UI multicastu (port rp TestU3MulticastStatic 5 +
-- TestA5McStateResetOnDestroy 1 + U8d picker_escape 1). Statyki
-- zrodlowe (M4-D6: rp ma monolit index.ts, port dzieli moduly).
-- Runner: tests/lua/run.lua.

local function read(path)
  local f = assert(io.open(path, "rb"), "brak pliku: " .. path)
  local s = f:read("*a")
  f:close()
  return s
end

local SRC = {
  ui = read("src/arkszept/ui.lua"),
  logic = read("src/arkszept/logic.lua"),
  transport = read("src/arkszept/transport.lua"),
  wiring = read("src/arkszept/wiring.lua"),
}

local function assertIn(good, hay, what)
  assert(string.find(hay, good, 1, true), what .. " nie zawiera: " .. good)
end

local function fnBody(src, name)
  local i = string.find(src, "function " .. name .. "(", 1, true)
  if not i then
    i = string.find(src, "function M." .. name .. "(", 1, true)
  end
  assert(i, "brak funkcji " .. name)
  return string.sub(src, i, i + 4000)
end

-- ============ test_do_button (adaptacja: "Do: " z rp zyje w widokach
-- VoS/IoS = M9/M7; port pinuje etykiete wiersza "Odbiorcy: ") ============

local function t_do_button()
  assertIn("arkszept-do-btn", SRC.ui, "do_button")
  assertIn("arkszept-composer-meta", SRC.ui, "do_button (meta-wiersz)")
  local body = fnBody(SRC.ui, "renderDoBtn")
  assertIn("Odbiorcy: ", body, "renderDoBtn (etykieta)")
  assertIn('data-event="do-toggle"', body, "renderDoBtn (event)")
end

-- ============ test_picker ============

local function t_picker()
  for _, s in ipairs({ "arkszept-picker", "Odbiorcy", "Bieżący kontakt",
                       "Wybrani", "arkszept-pick-item", "arkszept-pick-count",
                       "wybrano: ", "Sparuj najpierw" }) do
    assertIn(s, SRC.ui, "picker")
  end
end

-- ============ test_auto_select (NIGDY nie wysyla) ============

local function t_auto_select()
  for _, s in ipairs({ "arkszept-pick-team", "Cała drużyna",
                       "arkszept-pick-location", "Wszyscy na lokacji",
                       "getTeamMembers", "getObjectsOnLocation",
                       "mcMatchContacts" }) do
    assertIn(s, SRC.ui, "auto_select")
  end
  -- auto-zaznaczanie nie wywoluje wysylki
  local body = fnBody(SRC.ui, "onComposerEvent")
  assert(not string.find(body, "lg.sendMulticast", 1, true)
    and not string.find(body, "M.sendMulticast", 1, true),
    "onComposerEvent nie moze wysylac")
end

-- ============ test_telepathy_1to1 (guard od M5c, pin UI) ============

local function t_telepathy_1to1()
  assertIn("Telepatia jest 1:1", SRC.transport, "telepathy_1to1 (guard)")
  local body = fnBody(SRC.ui, "sendText")
  assertIn('mcMode == "picked"', body, "sendText (dispatch multicast)")
  assertIn('(c.bearer or "szept") == "szept"', body,
    "sendText (telepatia zawsze 1:1)")
end

-- ============ test_mc_status_row ============

local function t_mc_status_row()
  for _, s in ipairs({ "arkszept-mc-status", "arkszept-mc-row",
                       "arkszept-mc-toggle", "✓ wysłano: ", "rozwiń" }) do
    assertIn(s, SRC.ui, "mc_status_row")
  end
  local body = fnBody(SRC.ui, "buildMcStatus")
  assertIn("✓", body, "buildMcStatus (ikony)")
  assertIn("⏳", body, "buildMcStatus (pending)")
  assertIn("✗", body, "buildMcStatus (failed)")
  assertIn("mcExpanded", body, "buildMcStatus (rozwiniecie)")
end

-- ============ test_mc_send_guards (logika M6a + forceBearer B4.2) ====

local function t_mc_send_guards()
  for _, s in ipairs({ "Zaznacz co najmniej jednego odbiorcę",
                       "Pominięto: ", "niesparowany" }) do
    assertIn(s, SRC.logic, "mc_send_guards")
  end
  local leg = fnBody(SRC.logic, "sendMulticastLeg")
  assertIn("forceBearer", leg, "sendMulticastLeg (forceBearer B4.2)")
  assertIn("transport.sendFrameLines(rc, sealed.frame, msgId, forceBearer, sentRef)",
    leg, "sendMulticastLeg (bearer z forceBearer, nie z nosnika odbiorcy)")
end

-- ============ test_destroy_resets_mc_state (A5) ============

local function t_destroy_resets_mc_state()
  local body = fnBody(SRC.ui, "resetMcState")
  assertIn('mcMode = "current"', body, "resetMcState (mcMode)")
  assertIn("mcPicked = {}", body, "resetMcState (mcPicked)")
  -- wywolanie z toru teardown (sysUninstallPackage)
  local unw = fnBody(SRC.wiring, "onSysUninstallPackage")
  assertIn("resetMcState", unw, "onSysUninstallPackage (A5)")
end

-- ============ U8d: picker_escape ============

local function t_picker_escape()
  local body = fnBody(SRC.ui, "onRootKeydown")
  assertIn("pickerOpen", body, "picker_escape")
  assertIn('ev.key == "Escape"', body, "picker_escape (Escape)")
end

-- ============ MP-09 #7: natywny paintMc 1:1 z dg U3/www ============
-- (1) checklista sortowana alfabetycznie (dg mcSortedContacts
-- localeCompare "pl"); (2) isPaired wymaga session.active (dg/www);
-- (3) lista przewijana jak .arkszept-root overflow-y:auto (dg 3061:
-- dolne wiersze osiagalne) — natywnie kolo myszy + strzalki, bez
-- ucinania; (4) licznik "wybrano: N" pod checklista (dg pick-count).

local function t_picker_native_norm()
  SRC.host = read("src/arkszept/host.lua")
  local body = fnBody(SRC.host, "paintMcPicker")
  assertIn("table.sort", body, "paintMcPicker (sortowanie checklisty)")
  assertIn("sessionActive", body, "paintMcPicker (isPaired z session.active)")
  assertIn("mcScroll", body, "paintMcPicker (stan przewijania)")
  assertIn("setLabelWheelCallback", body, "paintMcPicker (kolo myszy)")
  assertIn("wybrano: ", body, "paintMcPicker (licznik)")
  -- ucinanie listy (break po wysokosci) zabronione: dolne wiersze maja
  -- byc osiagalne przez scroll, nieusuwane z renderu
  assert(not string.find(body, "then break end", 1, true),
    "paintMcPicker nie moze ucinac listy odbiorcow")
end

return function()
  t_do_button()
  t_picker()
  t_auto_select()
  t_telepathy_1to1()
  t_mc_status_row()
  t_mc_send_guards()
  t_destroy_resets_mc_state()
  t_picker_escape()
  t_picker_native_norm()
end
