-- Stub API Mudleta dla testów czysto-Lua (PLAN.md decyzja M3-D4).
-- Współdzielony przez test_transport.lua (M3) i fale M4+ (storage, timery,
-- UI podpinają się pod ten sam stub). Zero zależności, Lua 5.1.
--
-- Silnik regex: minimalny backtracker dla podzbioru PCRE używanego przez
-- wzorce transportu rp (kotwice ^ $, klasy [A-Za-z] z zakresami i negacją,
-- ., grupy ( ) i (?: ), alternacja |, kwantyfikatory * + ? oraz leniwe
-- *? +? ??). Test-only; deterministyczny (kolejność rejestracji triggerów).

local M = {}

-- stan stubu
local state

local function freshState()
  return {
    groups = {},        -- name -> {id=id, type="trigger"}
    triggers = {},      -- kolejność rejestracji; {id,name,parentId,pattern,code}
    aliases = {},       -- {id,name,parentId,regex,code}
    nextId = 100,
    sends = {},         -- {cmd=..., show=...}
    deleteLineCount = 0,
    handlers = {},      -- registerAnonymousEventHandler: event -> {fn,...}
  }
end

-- --- mini silnik regex (podzbiór PCRE, backtracking przez kontynuacje) ---

local parseAtom, matchHere

local function parseClass(p, i)
  -- p[i] == '['; zwraca matcher(znak) -> bool, indeks za ']'
  local j = i + 1
  local negate = false
  if p:sub(j, j) == "^" then negate = true; j = j + 1 end
  local items = {}
  while p:sub(j, j) ~= "]" do
    local c = p:sub(j, j)
    if c == "" then error("niezamknieta klasa w: " .. p) end
    if p:sub(j + 1, j + 1) == "-" and p:sub(j + 2, j + 2) ~= "]" then
      table.insert(items, {lo = c, hi = p:sub(j + 2, j + 2)})
      j = j + 3
    else
      table.insert(items, c)
      j = j + 1
    end
  end
  local function m(ch)
    for _, it in ipairs(items) do
      if type(it) == "table" then
        if ch >= it.lo and ch <= it.hi then return not negate end
      else
        if ch == it then return not negate end
      end
    end
    return negate
  end
  return m, j + 1
end

-- grupa: ( ) przechwytujaca lub (?: ) nieprzechwytujaca, z alternacja |
local function parseGroup(p, pi)
  local capture = true
  local bodyStart = pi + 1
  if p:sub(pi + 1, pi + 2) == "?:" then
    capture = false
    bodyStart = pi + 3
  end
  local depth, j = 0, bodyStart
  while true do
    local ch = p:sub(j, j)
    if ch == "" then error("niezamknieta grupa w: " .. p) end
    if ch == "(" then depth = depth + 1
    elseif ch == ")" then
      if depth == 0 then break end
      depth = depth - 1
    end
    j = j + 1
  end
  local body = p:sub(bodyStart, j - 1)
  local alts, d2, last = {}, 0, 1
  for k = 1, #body do
    local ch = body:sub(k, k)
    if ch == "(" then d2 = d2 + 1
    elseif ch == ")" then d2 = d2 - 1
    elseif ch == "|" and d2 == 0 then
      table.insert(alts, body:sub(last, k - 1)); last = k + 1
    end
  end
  table.insert(alts, body:sub(last))
  local ei = j + 1
  -- fn(si, cb): dla kazdej galezi dopasuj jej cialo, potem cb(newSi)
  local function fn(si, cb, s, caps)
    for _, alt in ipairs(alts) do
      local idx = #caps + 1
      local r = matchHere(alt, 1, s, si, caps, function(newSi)
        if capture then caps[idx] = s:sub(si, newSi - 1) end
        local r2 = cb(newSi)
        if not r2 then caps[idx] = nil end
        return r2
      end)
      if r then return true end
      caps[idx] = nil
    end
    return false
  end
  return ei, fn
end

-- atom prosty (bez grup): klasa, kropka, escape, literal
parseAtom = function(p, pi)
  local c = p:sub(pi, pi)
  if c == "(" then return parseGroup(p, pi) end
  if c == "[" then
    local m, ei = parseClass(p, pi)
    return ei, function(si, cb, s)
      if si <= #s and m(s:sub(si, si)) then return cb(si + 1) end
      return false
    end
  end
  if c == "." then
    return pi + 1, function(si, cb, s)
      if si <= #s then return cb(si + 1) end
      return false
    end
  end
  if c == "\\" then
    local e = p:sub(pi + 1, pi + 1)
    return pi + 2, function(si, cb, s)
      if si <= #s and s:sub(si, si) == e then return cb(si + 1) end
      return false
    end
  end
  if c == "^" or c == "$" then error("kotwica wewnatrz atomu: " .. p) end
  return pi + 1, function(si, cb, s)
    if si <= #s and s:sub(si, si) == c then return cb(si + 1) end
    return false
  end
end

-- matchHere(p, pi, s, si, caps, k): czy p[pi..] dopasuje s[si..] tak,
-- ze kontynuacja k(noweSi) zwroci true?
matchHere = function(p, pi, s, si, caps, k)
  local c = p:sub(pi, pi)
  if c == "" then return k(si) end
  if c == "^" then
    if si ~= 1 then return false end
    return matchHere(p, pi + 1, s, si, caps, k)
  end
  if c == "$" then
    if si ~= #s + 1 then return false end
    return matchHere(p, pi + 1, s, si, caps, k)
  end
  local ei, atomFn = parseAtom(p, pi)
  local q = p:sub(ei, ei)
  local lazy = false
  if q == "*" or q == "+" or q == "?" then
    if p:sub(ei + 1, ei + 1) == "?" then lazy = true; ei = ei + 1 end
    ei = ei + 1
  else
    q = nil
  end
  if not q then
    return atomFn(si, function(newSi)
      return matchHere(p, ei, s, newSi, caps, k)
    end, s, caps)
  end
  local min = (q == "+") and 1 or 0
  local max = (q == "?") and 1 or 100
  local function tryRep(count, curSi)
    local tryOne = function()
      if count >= max then return false end
      return atomFn(curSi, function(newSi)
        if newSi == curSi then return false end -- postep wymagany
        return tryRep(count + 1, newSi)
      end, s, caps)
    end
    local tryStop = function()
      if count >= min then return matchHere(p, ei, s, curSi, caps, k) end
      return false
    end
    if lazy then return tryStop() or tryOne() end
    return tryOne() or tryStop()
  end
  return tryRep(0, si)
end

M.rexmatch = function(p, s)
  local caps = {}
  local ok = matchHere(p, 1, s, 1, caps, function() return true end)
  if not ok then return nil end
  local out = { s }
  for i = 1, #caps do out[#out + 1] = caps[i] end
  return out
end

-- --- API Mudleta (stub) ---

function M.install()
  state = freshState()
  -- Kontrakt API Mudlet 5.0.1 (desktop, zweryfikowany AppImage,
  -- smoke M3-SMOKE-DESKTOP 2026-10-05): permGroup zwraca true (nie id),
  -- permRegexTrigger bierze parent po NAZWIE i TABELE wzorcow,
  -- permAlias parent po NAZWIE (root = "").
  _G.permGroup = function(name, itype)
    state.groups[name] = {type = itype or "trigger"}
    return true
  end
  _G.permRegexTrigger = function(name, parentName, patterns, code)
    state.nextId = state.nextId + 1
    table.insert(state.triggers,
      {id = state.nextId, name = name, parentName = parentName,
       patterns = patterns, code = code})
    return state.nextId
  end
  _G.permAlias = function(name, parentName, regex, code)
    state.nextId = state.nextId + 1
    table.insert(state.aliases,
      {id = state.nextId, name = name, parentName = parentName,
       regex = regex, code = code})
    return state.nextId
  end
  _G.exists = function(name, itype)
    if itype == "trigger" and state.groups[name] then return true end
    for _, a in ipairs(state.aliases) do
      if a.name == name then return true end
    end
    return false
  end
  _G.killTrigger = function(name)
    -- jak w Mudlet: zabicie grupy zabija jej dzieci
    state.groups[name] = nil
    for i = #state.triggers, 1, -1 do
      if state.triggers[i].name == name
         or state.triggers[i].parentName == name then
        table.remove(state.triggers, i)
      end
    end
  end
  _G.killAlias = function(id)
    for i = #state.aliases, 1, -1 do
      if state.aliases[i].id == id or state.aliases[i].name == id then
        table.remove(state.aliases, i)
      end
    end
  end
  _G.send = function(cmd, show)
    table.insert(state.sends, {cmd = cmd, show = show})
  end
  _G.deleteLine = function()
    state.deleteLineCount = state.deleteLineCount + 1
  end
  _G.registerAnonymousEventHandler = function(ev, fn)
    state.handlers[ev] = state.handlers[ev] or {}
    table.insert(state.handlers[ev], fn)
    return true
  end
  return M
end

function M.state() return state end

-- feedLine: dopasuj linie do triggerow w kolejnosci rejestracji
-- (jak silnik Mudleta); zwraca nazwe triggera lub nil.
function M.feedLine(line)
  _G.line = line
  for _, t in ipairs(state.triggers) do
    for _, p in ipairs(t.patterns or {}) do
      local m = M.rexmatch(p, line)
      if m then
        _G.matches = m
        local chunk = loadstring(t.code)
        chunk()
        return t.name
      end
    end
  end
  return nil
end

-- feedAlias: dopasuj tekst do aliasow.
function M.feedAlias(text)
  for _, a in ipairs(state.aliases) do
    local m = M.rexmatch(a.regex, text)
    if m then
      _G.matches = m
      local chunk = loadstring(a.code)
      chunk()
      return a.name
    end
  end
  return nil
end

-- emitEvent: odpal rejestry zdarzen (np. "sysUninstallPackage").
function M.emitEvent(ev, ...)
  for _, fn in ipairs(state.handlers[ev] or {}) do fn(...) end
end

return M
