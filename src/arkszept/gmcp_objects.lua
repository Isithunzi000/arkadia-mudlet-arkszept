-- gmcp_objects.lua -- ArkSzept M6a: stan GMCP Objects do celowania
-- multicastu. Semantyka 1:1 ze shimem www
-- (engines/www-arkadia_arkszept/arkszept.js — port ~80 linii
-- TeamManager/ObjectManager Dargotha; zrodlo danych domkniete analiza
-- 2026-10-03): Nums = replace (id spoza listy wypada ze stanu),
-- Data = merge per id. Ramki ida zawsze do klienta — modul tylko
-- podglada (wiring: gmcp.Objects.Nums/Data -> apply*).
-- Guard []: funkcje nigdy nie zwracaja nil na pustym stanie.
-- Pole team_leader trzymane w scalonych danych (konsument pozniejszy).

local M = {}

local objNums = {} -- ostatnia lista id z Objects.Nums (int)
local objData = {} -- id (string, jak Object.keys JS) -> scalone Objects.Data

function M.applyNums(payload)
  if type(payload) ~= "table" then return end
  local nums, keep = {}, {}
  for _, n in ipairs(payload) do
    local id = tonumber(n)
    if id then
      nums[#nums + 1] = id
      keep[tostring(id)] = true
    end
  end
  objNums = nums
  for id in pairs(objData) do
    if not keep[id] then objData[id] = nil end
  end
end

function M.applyData(payload)
  if type(payload) ~= "table" then return end
  for id, add in pairs(payload) do
    local cur = objData[tostring(id)]
    local merged = {}
    if type(cur) == "table" then
      for k, v in pairs(cur) do merged[k] = v end
    end
    if type(add) == "table" then
      for k, v in pairs(add) do merged[k] = v end
    end
    objData[tostring(id)] = merged
  end
end

-- Obiekty w lokacji: kopie wpisow + id + __category jak w ObjectManager
-- Dargotha (avatar->player, sam team->team; konsument/picker M6b filtruje
-- obie kategorie przy "Wszyscy na lokacji").
function M.getObjectsOnLocation()
  local out = {}
  for id, o in pairs(objData) do
    local entry = {}
    for k, v in pairs(o) do entry[k] = v end
    entry.id = id
    entry.__category = o.avatar == true and "player"
      or (o.team == true and "team" or "")
    out[#out + 1] = entry
  end
  return out
end

-- Czlonkowie druzyny: unikalne desc przy team = true (wpis bez desc
-- nie daje pozycji — imie do dopasowania bierze sie wylacznie z opisu).
function M.getTeamMembers()
  local seen, out = {}, {}
  for _, o in pairs(objData) do
    if o.team == true and type(o.desc) == "string" and o.desc ~= ""
        and not seen[o.desc] then
      seen[o.desc] = true
      out[#out + 1] = o.desc
    end
  end
  return out
end

function M.reset()
  objNums, objData = {}, {}
end

return M
