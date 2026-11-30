-- Testy M6a — multicast core + gmcp_objects. Port: rp tests/test_mc_leg_meta.py
-- (2) + matryca stan×ramka multicastu (ARKSZEPT-v1 §13, nogi) + adapter
-- GMCP (semantyka 1:1 z shimem www: Nums=replace, Data=merge per id,
-- __category, druzyna po desc, guard {} — PLAN M6).
-- Runner: tests/lua/run.lua. Adaptacje (M4-D6) per przypadek.

local function read(path)
  local f = assert(io.open(path, "rb"), "brak pliku: " .. path)
  local s = f:read("*a")
  f:close()
  return s
end

local SRC = {
  logic = read("src/arkszept/logic.lua"),
}

local function assertNotIn(bad, hay, what)
  assert(not string.find(hay, bad, 1, true),
    what .. " nadal zawiera: " .. bad)
end
local function assertIn(good, hay, what)
  assert(string.find(hay, good, 1, true),
    what .. " nie zawiera: " .. good)
end

local function fnBody(src, name)
  local i = string.find(src, "function " .. name .. "(", 1, true)
  if not i then
    i = string.find(src, "function M." .. name .. "(", 1, true)
  end
  assert(i, "brak funkcji " .. name)
  return string.sub(src, i, i + 4000)
end

-- ============ McLeg meta (port test_mc_leg_meta.py, 2) ============

local function t_mclegr_ma_pola_meta()
  -- port McLeg: noga = zwykla tabela (Lua bez typow); meta per noga
  -- (counter + epoch sesji + deleted + reakcje) — analog deklaracji rp.
  local i = assert(string.find(SRC.logic, "legs = {", 1, true)
    or string.find(SRC.logic, "recipients = legs", 1, true),
    "brak konstruktora nog multicastu")
  local decl = string.sub(SRC.logic, i, i + 900)
  assertIn('status = "pending"', decl, "McLeg.status")
  assertIn("leg.counter = ", SRC.logic, "McLeg.counter")
  assertIn("leg.epoch = ", SRC.logic, "McLeg.epoch (adaptacja sessionFp)")
  -- deleted/reactions: adaptacja (rp pinuje pola typu McLeg; Lua nie ma
  -- typow) — ksztalt nog dokumentowany przy konstruktorze, konsumenci M6c
  local k = string.find(SRC.logic, "legs = {", 1, true)
  local shape = string.sub(SRC.logic, k - 500, k)
  assertIn("deleted?", shape, "McLeg.deleted (ksztalt)")
  assertIn("reactions?", shape, "McLeg.reactions (ksztalt)")
end

local function t_noga_dostaje_counter_po_seal()
  local body = fnBody(SRC.logic, "sendMulticastLeg")
  assertIn("leg.counter = fr.counter", body,
    "sendMulticastLeg nie zapisuje countera ramki")
  assertIn("leg.epoch = ", body,
    "sendMulticastLeg nie zapisuje epoki sesji")
  assertIn("parseFrame2", body, "sendMulticastLeg (parse ramki)")
end

-- ============ Kolejka szeregowa (U3: jedna noga w locie) ============

local function t_transport_rozstrzyga_noge()
  -- Norma: noga konczy sie po lokalnym transporcie albo bledzie gry.
  -- Echo jedynie zamyka korelacje i nie prowadzi kolejki.
  local body = fnBody(SRC.logic, "sendMulticastLeg")
  assertIn("leg.status = sent.status", body, "wynik nogi po transporcie")
  assertIn("advance()", body, "transport odblokowuje kolejna noge")
  local echo = fnBody(SRC.logic, "handleEcho")
  assertNotIn('pending.mcLeg.status = "delivered"', echo, "echo nie ustawia wyniku nogi")
  assertNotIn("pending.onDone()", echo, "echo nie prowadzi kolejki")
end

-- ============ sendMulticast: filtry i agregat ============

local function t_sendmulticast_pomija_niesparowanych()
  local body = fnBody(SRC.logic, "sendMulticast")
  assertIn("skipped", body, "sendMulticast (lista pominietych)")
  assertIn("niesparowany", body, "sendMulticast (powod)")
  assertIn("Pominięto: ", body, "sendMulticast (status)")
end

local function t_sendmulticast_gate_forms_leg()
  local body = fnBody(SRC.logic, "sendMulticast")
  assertIn("zła forma", body, "sendMulticast (gateForms per noga)")
end

local function t_mc_aggregate()
  local body = fnBody(SRC.logic, "mcAggregate")
  assertIn('"pending"', body, "mcAggregate")
  assertIn('"wyslano"', body, "mcAggregate")
  assertIn('"nie-wyslano"', body, "mcAggregate")
  assertIn('"wyslano-czesciowo"', body, "mcAggregate")
end

-- ============ mcNorm / mcWordMatch (auto-zaznaczanie, 1d rp) ============

local function t_mcnorm_diakrytyki()
  -- statycznie: mapa znakow polskich + lower (funkcja uzywa obu)
  local i = assert(string.find(SRC.logic, "MC_DIACRITICS = {", 1, true), "brak MC_DIACRITICS")
  local frag = string.sub(SRC.logic, i, i + 900)
  assertIn('["ą"] = "a"', frag, "mcNorm (ą)")
  assertIn('["ż"] = "z"', frag, "mcNorm (ż)")
  assertIn('["ł"] = "l"', frag, "mcNorm (ł)")
  local f2 = fnBody(SRC.logic, "mcNorm")
  assertIn("MC_DIACRITICS", f2, "mcNorm (mapa)")
  assertIn("lower", f2, "mcNorm (lower)")
end

local function t_mcwordmatch_granica_slowa()
  local i = assert(string.find(SRC.logic, "function M.mcWordMatch", 1, true),
    "brak mcWordMatch")
  local frag = string.sub(SRC.logic, i, i + 1600)
  assertIn("%w", frag, "mcWordMatch (klasa slowa)")
  assertIn("string.find(desc, name", frag, "mcWordMatch (find po desc)")
  assertIn(", true)", frag, "mcWordMatch (plain=true — brak regexow)")
end

-- ============ gmcp_objects (funkcyjnie) ============

local function loadGmcp()
  return assert(loadfile("src/arkszept/gmcp_objects.lua"))()
end

local function t_gmcp_nums_replace()
  local g = loadGmcp()
  g.applyNums({ 1, 2, 3 })
  g.applyData({ ["1"] = { desc = "Krasnolud" }, ["2"] = { desc = "Elf" },
                ["3"] = { desc = "Ork" } })
  g.applyNums({ 2 }) -- replace: 1 i 3 wypadaja ze stanu
  local objs = g.getObjectsOnLocation()
  assert(#objs == 1, "Nums replace: oczekiwano 1 obiektu, jest " .. #objs)
  assert(objs[1].id == "2", "Nums replace: zostal zly id")
end

local function t_gmcp_data_merge()
  local g = loadGmcp()
  g.applyNums({ 7 })
  g.applyData({ ["7"] = { desc = "Wysoki elf", hp = 5 } })
  g.applyData({ ["7"] = { hp = 3, team = true } }) -- merge: desc zostaje
  local objs = g.getObjectsOnLocation()
  assert(#objs == 1, "Data merge: oczekiwano 1 obiektu")
  assert(objs[1].desc == "Wysoki elf", "Data merge: desc nadpisane zamiast scalone")
  assert(objs[1].hp == 3, "Data merge: hp nie scalone")
  assert(objs[1].team == true, "Data merge: team nie scalone")
end

local function t_gmcp_category()
  local g = loadGmcp()
  g.applyNums({ 1, 2, 3, 4 })
  g.applyData({ ["1"] = { desc = "Gracz A", avatar = true },
                ["2"] = { desc = "Druzynnik", team = true },
                ["3"] = { desc = "Obcy", team = true, avatar = true },
                ["4"] = { desc = "Pinezka" } })
  local cat = {}
  for _, o in ipairs(g.getObjectsOnLocation()) do cat[o.desc] = o.__category end
  assert(cat["Gracz A"] == "player", "avatar -> player")
  assert(cat["Druzynnik"] == "team", "team -> team")
  assert(cat["Obcy"] == "player", "avatar+team -> player (avatar wygrywa)")
  assert(cat["Pinezka"] == "", "brak flag -> pusty")
end

local function t_gmcp_team_members_unikalni()
  local g = loadGmcp()
  g.applyNums({ 1, 2, 3 })
  g.applyData({ ["1"] = { desc = "Legolas", team = true },
                ["2"] = { desc = "Legolas", team = true },
                ["3"] = { desc = "Gimli", team = false } })
  local m = g.getTeamMembers()
  assert(#m == 1 and m[1] == "Legolas", "teamMembers: unikalne desc, tylko team=true")
end

local function t_gmcp_guard_pusty_stan()
  local g = loadGmcp() -- zero apply: guard [] — nigdy nil
  local objs = g.getObjectsOnLocation()
  assert(type(objs) == "table" and #objs == 0, "guard: getObjectsOnLocation bez stanu")
  local m = g.getTeamMembers()
  assert(type(m) == "table" and #m == 0, "guard: getTeamMembers bez stanu")
end

local function t_gmcp_granice_wejsc()
  local g = loadGmcp()
  g.applyNums("niepoprawne")
  g.applyData("niepoprawne")
  g.applyData({})
  assert(#g.getObjectsOnLocation() == 0,
    "puste dane nie tworza zadnego obiektu")

  g.applyNums({ 1 })
  g.applyData({ ["1"] = { desc = "Obiekt testowy" } })
  g.applyNums({})
  assert(#g.getObjectsOnLocation() == 0,
    "pusta lista identyfikatorow czysci dawny stan")

  g.applyData({ ["nie-liczba"] = { desc = "Odrzucony obiekt" } })
  g.applyNums({ "nie-liczba" })
  assert(#g.getObjectsOnLocation() == 0,
    "nie-liczbowy identyfikator nie zachowuje swojego obiektu")

  g.applyData({ ["7"] = "niepoprawne dane" })
  local initial = g.getObjectsOnLocation()
  assert(#initial == 1 and initial[1].id == "7" and initial[1].desc == nil,
    "niepoprawne dane tworza pusty, bezpieczny wpis")
  g.applyData({ ["7"] = { desc = "Scalony obiekt" } })
  local merged = g.getObjectsOnLocation()
  assert(#merged == 1 and merged[1].desc == "Scalony obiekt"
    and merged[1].stale == nil,
    "pusty istniejacy wpis scala nowe dane bez zbednych pol")
end

return function()
  t_mclegr_ma_pola_meta()
  t_noga_dostaje_counter_po_seal()
  t_transport_rozstrzyga_noge()
  t_sendmulticast_pomija_niesparowanych()
  t_sendmulticast_gate_forms_leg()
  t_mc_aggregate()
  t_mcnorm_diakrytyki()
  t_mcwordmatch_granica_slowa()
  t_gmcp_nums_replace()
  t_gmcp_data_merge()
  t_gmcp_category()
  t_gmcp_team_members_unikalni()
  t_gmcp_guard_pusty_stan()
  t_gmcp_granice_wejsc()
end
