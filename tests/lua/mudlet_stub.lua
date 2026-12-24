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
    mainEchoes = {},    -- printy glownej konsoli (echo/hecho 1-arg, B5)
    openUrls = {},      -- openUrl: kolejnosc wywolan (otwieranie poza klientem)
    -- M10b: powierzchnia widgetow (okna/label/minikonsole/cmdline)
    widgets = {
      created = {},     -- kolejność tworzenia: {kind=, name=, parent=, x=,y=,w=,h=}
      byName = {},      -- name -> rekord widgetu
      log = {},         -- pełny log wywołań API: {fn=, name=, ...}
      styles = {},      -- setLabelStyleSheet / setCmdLineStyleSheet
      tooltips = {},    -- setLabelToolTip
      clicks = {},      -- setLabelClickCallback: name -> {fn=, args=}
      wheels = {},      -- setLabelWheelCallback: name -> {fn=, args=} (MP-06/5)
      bg = {},          -- setBackgroundImage: name -> path
      bgc = {},         -- setBackgroundColor: name -> {r,g,b}
      fonts = {},       -- setFont: name -> family
      fontsizes = {},   -- setFontSize: name -> px
      echoes = {},      -- name -> {line,...} (echo/cecho/decho/echoLink)
      links = {},       -- echoLink: name -> {{text=, fn=, hint=},...}
      cmdtext = {},     -- tekst linii komend (symulacja getCommandLine)
      cmdactions = {},  -- setCmdLineAction: name -> fn
      timers = {},      -- tempTimer: {{delay=, fn=},...}
    },
    -- F4: powierzchnia klawiatury (tempKey/killKey/holdingModifiers)
    keys = {
      registered = {},   -- kolejnosc rejestracji: {id, modifier, keycode, fn}
      byId = {},         -- id -> rekord (killKey usuwa z obu)
      nextKeyId = 500,
      modifiersHeld = 0, -- bitmask z holdingModifiers(), sterowany z testu
    },
    config = {
      mainW = 1200, mainH = 800,           -- getMainWindowSize
      home = "/tmp/mudlet_stub_home",      -- getMudletHomeDir
      bgResult = true,                     -- wynik setBackgroundImage
      sizeHint = nil,                      -- wymuszone getLabelSizeHint
      clock = 1000.0,                      -- F4: zegar getEpoch (watchdog PTT)
    },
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
-- Numeracja grup 1:1 z PCRE/Mudletem: slot wg leksykalnej pozycji
-- otwarcia nawiasu (prescan w rexmatch), niedopasowana = false.
local groupSlots = nil

local function parseGroup(p, pi, base)
  base = base or 0
  local capture = true
  local bodyStart = pi + 1
  if p:sub(pi + 1, pi + 2) == "?:" then
    capture = false
    bodyStart = pi + 3
  end
  local slot = capture and groupSlots and groupSlots[base + pi] or nil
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
      table.insert(alts, { body:sub(last, k - 1), last }); last = k + 1
    end
  end
  table.insert(alts, { body:sub(last), last })
  local ei = j + 1
  -- fn(si, cb): dla kazdej galezi dopasuj jej cialo, potem cb(newSi)
  -- base: offset poczatku p w oryginalnym wzorcu; kazda alternatywa ma
  -- wlasny start w body (sloty prescanu liczone leksykalnie na calym
  -- wzorcu)
  local function fn(si, cb, s, caps)
    for _, alt in ipairs(alts) do
      local altBase = base + bodyStart - 1 + alt[2] - 1
      local r = matchHere(alt[1], 1, s, si, caps, function(newSi)
        if capture then caps[slot] = s:sub(si, newSi - 1) end
        local r2 = cb(newSi)
        if not r2 and capture then caps[slot] = nil end
        return r2
      end, altBase)
      if r then return true end
      if capture then caps[slot] = nil end
    end
    return false
  end
  return ei, fn
end

-- atom prosty (bez grup): klasa, kropka, escape, literal
parseAtom = function(p, pi, base)
  local c = p:sub(pi, pi)
  if c == "(" then return parseGroup(p, pi, base) end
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

-- matchHere(p, pi, s, si, caps, k, base): czy p[pi..] dopasuje s[si..] tak,
-- ze kontynuacja k(noweSi) zwroci true? base = offset p w oryginalnym
-- wzorcu (numeracja grup prescanu)
matchHere = function(p, pi, s, si, caps, k, base)
  base = base or 0
  local c = p:sub(pi, pi)
  if c == "" then return k(si) end
  if c == "^" then
    if si ~= 1 then return false end
    return matchHere(p, pi + 1, s, si, caps, k, base)
  end
  if c == "$" then
    if si ~= #s + 1 then return false end
    return matchHere(p, pi + 1, s, si, caps, k, base)
  end
  local ei, atomFn = parseAtom(p, pi, base)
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
      return matchHere(p, ei, s, newSi, caps, k, base)
    end, s, caps)
  end
  local min = (q == "+") and 1 or 0
  -- Mudlet dopasowuje PCRE bez sztucznego limitu powtórzeń. Sufit stubu
  -- musi przykrywać najdłuższą linię legalną protokołem: chunk zbroi
  -- CHUNK_SIZE 3736 (WIRE-v2) + nagłówek ramki 13 + prefiksy gry
  -- ("Szepczesz do X: " / "X szepcze do ciebie: ") — ok. 3800 znaków.
  -- 8192 zostawia zapas 2x; nieograniczone .+ na wejściu spoza protokołu
  -- groziłoby przepełnieniem stosu rekurencyjnego matchHere.
  local max = (q == "?") and 1 or 8192
  local function tryRep(count, curSi)
    local tryOne = function()
      if count >= max then return false end
      return atomFn(curSi, function(newSi)
        if newSi == curSi then return false end -- postep wymagany
        return tryRep(count + 1, newSi)
      end, s, caps)
    end
    local tryStop = function()
      if count >= min then return matchHere(p, ei, s, curSi, caps, k, base) end
      return false
    end
    if lazy then return tryStop() or tryOne() end
    return tryOne() or tryStop()
  end
  return tryRep(0, si)
end

-- prescan: leksykalna numeracja grup przechwytujacych (poza klasami
-- [...] i escape'ami) — PCRE/Mudlet numeruje wg otwarcia nawiasu
local function prescanGroups(p)
  local slots = {}
  local i, n, count = 1, #p, 0
  while i <= n do
    local c = p:sub(i, i)
    if c == "\\" then
      i = i + 2
    elseif c == "[" then
      local j = i + 1
      if p:sub(j, j) == "^" then j = j + 1 end
      if p:sub(j, j) == "]" then j = j + 1 end
      while j <= n and p:sub(j, j) ~= "]" do
        if p:sub(j, j) == "\\" then j = j + 1 end
        j = j + 1
      end
      i = j + 1
    elseif c == "(" then
      if p:sub(i + 1, i + 2) == "?:" then
        i = i + 3
      else
        count = count + 1
        slots[i] = count
        i = i + 1
      end
    else
      i = i + 1
    end
  end
  return slots, count
end

M.rexmatch = function(p, s)
  local slots, groupCount = prescanGroups(p)
  groupSlots = slots
  local caps = {}
  local ok = matchHere(p, 1, s, 1, caps, function() return true end)
  groupSlots = nil
  if not ok then return nil end
  -- Mudlet: niedopasowana grupa = false (slot zostaje zajety);
  -- ostroznie: "x == nil and false or x" daloby nil (false or nil)
  local out = { s }
  for i = 1, groupCount do
    local v = caps[i]
    if v == nil then v = false end
    out[#out + 1] = v
  end
  return out
end

-- --- API Mudleta (stub) ---

function M.install()
  state = freshState()
  -- Kontrakt API Mudlet 5.0.1 (desktop, zweryfikowany AppImage,
  -- smoke M3-SMOKE-DESKTOP 2026-10-05): permGroup zwraca true (nie id),
  -- permRegexTrigger bierze parent po NAZWIE i TABELE wzorcow,
  -- permAlias parent po NAZWIE (root = "").
  local function nextId()
    state.nextId = state.nextId + 1
    return state.nextId
  end
  local function groupActiveByName(pname)
    if not pname or pname == "" then return true end
    local found = false
    for _, g in ipairs(state.groups) do
      if g.name == pname and not g.dead then
        found = true
        if g.active ~= false then return true end
      end
    end
    return not found
  end
  local function trigActive(t)
    if t.dead or t.active == false then return false end
    if not groupActiveByName(t.parentName) then return false end
    return true
  end
  local function aliasActive(a)
    return not a.dead and a.active ~= false
  end
  M.isTriggerActive = trigActive
  M.activeTriggers = function()
    local out = {}
    for _, t in ipairs(state.triggers) do
      if trigActive(t) then out[#out + 1] = t end
    end
    return out
  end
  M.activeAliases = function()
    local out = {}
    for _, a in ipairs(state.aliases) do
      if aliasActive(a) then out[#out + 1] = a end
    end
    return out
  end
  M.activeGroups = function()
    local out = {}
    for _, g in ipairs(state.groups) do
      if not g.dead and g.active ~= false then out[#out + 1] = g end
    end
    return out
  end

  -- Wierny kontrakt C++ Mudleta: perm* tworza obiekty STALE o nowych ID,
  -- temp* obiekty TYMCZASOWE o nazwie = tostring(id) i zwracaja id.
  _G.permGroup = function(name, itype)
    local id = nextId()
    table.insert(state.groups,
      {id = id, name = name, type = itype or "trigger", active = true,
       isTemp = false, dead = false})
    return true
  end
  _G.permRegexTrigger = function(name, parentName, patterns, code)
    local id = nextId()
    table.insert(state.triggers,
      {id = id, name = name, parentName = parentName,
       patterns = patterns, code = code, isTemp = false, active = true, dead = false})
    return id
  end
  _G.permAlias = function(name, parentName, regex, code)
    local id = nextId()
    table.insert(state.aliases,
      {id = id, name = name, parentName = parentName,
       regex = regex, code = code, isTemp = false, active = true, dead = false})
    return id
  end
  _G.tempRegexTrigger = function(pattern, code, expiry)
    assert(type(pattern) == "string", "tempRegexTrigger pattern string")
    assert(type(code) == "string" or type(code) == "function",
      "tempRegexTrigger code string lub funkcja")
    local id = nextId()
    table.insert(state.triggers,
      {id = id, name = tostring(id), parentName = "",
       patterns = {pattern}, code = code, isTemp = true, active = true, dead = false})
    return id
  end
  _G.tempAlias = function(regex, code)
    assert(type(regex) == "string", "tempAlias regex string")
    assert(type(code) == "string" or type(code) == "function",
      "tempAlias code string lub funkcja")
    local id = nextId()
    table.insert(state.aliases,
      {id = id, name = tostring(id), parentName = "",
       regex = regex, code = code, isTemp = true, active = true, dead = false})
    return id
  end
  _G.exists = function(nameOrId, itype)
    local function matchId(rec)
      if type(nameOrId) == "number" then return rec.id == nameOrId end
      return rec.name == nameOrId
    end
    local n = 0
    if itype == "trigger" then
      for _, g in ipairs(state.groups) do
        if not g.dead and matchId(g) then n = n + 1 end
      end
      for _, t in ipairs(state.triggers) do
        if not t.dead and matchId(t) then n = n + 1 end
      end
    elseif itype == "alias" then
      for _, a in ipairs(state.aliases) do
        if not a.dead and matchId(a) then n = n + 1 end
      end
    end
    return n
  end
  -- C++ killTrigger/killAlias: TYLKO obiekty tymczasowe, jeden na wywolanie;
  -- killAlias dodatkowo tylko na root (parent == nil).
  _G.killTrigger = function(arg)
    local name = tostring(arg)
    for _, t in ipairs(state.triggers) do
      if t.name == name and t.isTemp and not t.dead then
        t.active = false
        t.dead = true
        return true
      end
    end
    return false
  end
  _G.killAlias = function(arg)
    local name = tostring(arg)
    for _, a in ipairs(state.aliases) do
      if a.name == name and a.isTemp and (a.parentName == nil or a.parentName == "")
         and not a.dead then
        a.active = false
        a.dead = true
        return true
      end
    end
    return false
  end
  -- C++ disableTrigger/disableAlias: setIsActive(false) na WSZYSTKICH o tej nazwie
  -- (takze stalych); wylaczenie grupy wylacza jej dzieci przez parentName.
  _G.disableTrigger = function(arg)
    local name = tostring(arg)
    local found = false
    for _, g in ipairs(state.groups) do
      if g.name == name and not g.dead then g.active = false; found = true end
    end
    for _, t in ipairs(state.triggers) do
      if t.name == name and not t.dead then t.active = false; found = true end
    end
    return found
  end
  _G.disableAlias = function(arg)
    local name = tostring(arg)
    local found = false
    for _, a in ipairs(state.aliases) do
      if a.name == name and not a.dead then a.active = false; found = true end
    end
    return found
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

  -- --- M10b: powierzchnia widgetow (desktop) ---
  -- Kontrakt Mudlet 5.0.1: createLabel/createMiniConsole/createCommandLine
  -- z rodzicem jako pierwszym argumentem (wariant userwindow), QSS przez
  -- setLabelStyleSheet, kliki przez setLabelClickCallback, Enter w
  -- cmdline przez setCmdLineAction (callback dostaje tekst).
  local W = function() return state.widgets end
  local function logCall(fn, name, extra)
    local rec = { fn = fn, name = name }
    for k, v in pairs(extra or {}) do rec[k] = v end
    table.insert(W().log, rec)
  end
  local function register(kind, parent, name, x, y, w, h)
    local rec = { kind = kind, name = name, parent = parent,
      x = x, y = y, w = w, h = h, visible = true }
    if not W().byName[name] then
      table.insert(W().created, rec)
    else
      -- ponowne uzycie slotu: zachowaj pozycje w created
      for i, r in ipairs(W().created) do
        if r.name == name then W().created[i] = rec break end
      end
    end
    W().byName[name] = rec
    logCall(kind, name, { parent = parent, x = x, y = y, w = w, h = h })
    return true
  end
  _G.createUserWindow = nil
  -- openUrl: globalne API Mudleta (otwarcie URL w przeglądarce systemowej).
  -- Stub rejestruje wywołania w state.openUrls (kolejność = kolejność kliknięć
  -- przycisków typu "otwórz poza klientem"); testy czytają pełny URL.
  _G.openUrl = function(url)
    table.insert(state.openUrls, tostring(url))
    logCall("openUrl", nil, { url = url })
    return true
  end
  _G.openUserWindow = function(name, restoreLayout, autoDock, pos)
    local r = W().byName[name]
    if not r then
      register("userwindow", nil, name, 0, 0, 0, 0)
      r = W().byName[name]
    end
    r.visible = true
    logCall("openUserWindow", name, { restoreLayout = restoreLayout,
      autoDock = autoDock, pos = pos })
    return true
  end
  _G.closeUserWindow = function(name)
    local r = W().byName[name]
    if r then r.visible = false end
    logCall("closeUserWindow", name)
    return true
  end
  _G.createLabel = function(a1, a2, a3, a4, a5, a6, a7)
    -- wariant z rodzicem: (parent, name, x, y, w, h, fill)
    if type(a2) == "string" then
      return register("label", a1, a2, a3, a4, a5, a6)
    end
    return register("label", nil, a1, a2, a3, a4, a5)
  end
  _G.createMiniConsole = function(a1, a2, a3, a4, a5, a6)
    if type(a2) == "string" then
      return register("miniconsole", a1, a2, a3, a4, a5, a6)
    end
    return register("miniconsole", nil, a1, a2, a3, a4, a5)
  end
  _G.createCommandLine = function(parent, name, x, y, w, h)
    return register("cmdline", parent, name, x, y, w, h)
  end
  _G.setCmdLineAction = function(name, fn)
    W().cmdactions[name] = fn
    logCall("setCmdLineAction", name)
    return true
  end
  _G.setCmdLineStyleSheet = function(name, css)
    W().styles[name] = css
    logCall("setCmdLineStyleSheet", name)
    return true
  end
  _G.getCommandLine = function(name)
    return W().cmdtext[name] or ""
  end
  -- getCmdLine: to samo API co getCommandLine (odczyt linii komend
  -- po nazwie; produkt uzywa getCmdLine — zweryfikowane w natywnym E2E
  -- na Mudlecie 5.1.1, gdzie przycisk [Wyslij] odczytywal kompozer).
  _G.getCmdLine = _G.getCommandLine
  _G.appendCmdLine = function(name, text)
    W().cmdtext[name] = (W().cmdtext[name] or "") .. tostring(text or "")
    logCall("appendCmdLine", name)
    return true
  end
  _G.clearCmdLine = function(name)
    W().cmdtext[name] = ""
    logCall("clearCmdLine", name)
    return true
  end
  _G.setLabelStyleSheet = function(name, css)
    W().styles[name] = css
    logCall("setLabelStyleSheet", name)
    return true
  end
  _G.setLabelToolTip = function(name, text)
    W().tooltips[name] = text
    logCall("setLabelToolTip", name)
    return true
  end
  _G.setLabelClickCallback = function(name, fn, ...)
    W().clicks[name] = { fn = fn, args = { ... } }
    logCall("setLabelClickCallback", name)
    return true
  end
  -- MP-06/5: wheel callback działa na labelu i minikonsoli (wiki Mudleta),
  -- event niesie angleDeltaY (dodatni = w górę).
  _G.setLabelWheelCallback = function(name, fn, ...)
    W().wheels[name] = { fn = fn, args = { ... } }
    logCall("setLabelWheelCallback", name)
    return true
  end
  _G.setBackgroundImage = function(name, path)
    W().bg[name] = path
    logCall("setBackgroundImage", name, { path = path })
    return state.config.bgResult
  end
  -- U1 flat-row: tlo i typografia minikonsoli historii
  _G.setBackgroundColor = function(name, r, g, b)
    W().bgc[name] = { r, g, b }
    logCall("setBackgroundColor", name, { r = r, g = g, b = b })
    return true
  end
  _G.setFont = function(name, family)
    W().fonts[name] = family
    logCall("setFont", name, { family = family })
    return true
  end
  _G.setFontSize = function(name, size)
    W().fontsizes[name] = size
    logCall("setFontSize", name, { size = size })
    return true
  end
  _G.getLabelSizeHint = function(name)
    if state.config.sizeHint then return state.config.sizeHint[1], state.config.sizeHint[2] end
    return 0, 0
  end
  _G.showWindow = function(name)
    local r = W().byName[name]
    if r then r.visible = true end
    logCall("showWindow", name)
    return true
  end
  _G.hideWindow = function(name)
    local r = W().byName[name]
    if r then r.visible = false end
    logCall("hideWindow", name)
    return true
  end
  _G.moveWindow = function(name, x, y)
    local r = W().byName[name]
    if r then r.x, r.y = x, y end
    logCall("moveWindow", name, { x = x, y = y })
    return true
  end
  _G.resizeWindow = function(name, w, h)
    local r = W().byName[name]
    if r then r.w, r.h = w, h end
    logCall("resizeWindow", name, { w = w, h = h })
    return true
  end
  _G.echo = function(name, text)
    if text == nil then
      -- forma glownej konsoli: echo("tekst") — printy B5 ląduja tu
      state.mainEchoes[#state.mainEchoes + 1] = tostring(name or "")
      logCall("echo", nil)
      return true
    end
    if name then
      W().echoes[name] = W().echoes[name] or {}
      table.insert(W().echoes[name], tostring(text or ""))
      logCall("echo", name)
    end
    return true
  end
  _G.hecho = function(name, text)
    if text == nil then
      state.mainEchoes[#state.mainEchoes + 1] = tostring(name or "")
      logCall("hecho", nil)
    else
      W().echoes[name] = W().echoes[name] or {}
      table.insert(W().echoes[name], tostring(text))
      logCall("hecho", name)
    end
    return true
  end
  _G.cecho = _G.echo
  _G.decho = _G.echo
  _G.echoLink = function(name, text, fn, hint)
    W().echoes[name] = W().echoes[name] or {}
    table.insert(W().echoes[name], tostring(text or ""))
    W().links[name] = W().links[name] or {}
    table.insert(W().links[name], { text = tostring(text or ""), fn = fn, hint = hint })
    logCall("echoLink", name)
    return true
  end
  _G.clearWindow = function(name)
    W().echoes[name] = {}
    W().links[name] = {}
    logCall("clearWindow", name)
    return true
  end
  _G.getMainWindowSize = function()
    return state.config.mainW, state.config.mainH
  end
  _G.getMudletHomeDir = function() return state.config.home end
  _G.tempTimer = function(delay, fn)
    table.insert(W().timers, { delay = delay, fn = fn })
    return #W().timers
  end
  -- F4: klawiatura. Kontrakt API Mudlet: tempKey([modifier], keycode, fn) —
  -- wywolanie 2-argumentowe oznacza brak modyfikatorow; suma modyfikatorow
  -- z mudlet.keymodifier. holdingModifiers (4.18+) raportuje bitmask
  -- trzymanych modyfikatorow (stub: wartosc sterowana z testu).
  _G.mudlet = _G.mudlet or {}
  _G.mudlet.keymodifier = {
    None = 0, Shift = 33554432, Control = 67108864, Alt = 134217728,
    Meta = 268435456, Keypad = 536870912, GroupSwitch = 1073741824,
  }
  _G.mudlet.key = {
    F5 = 116, V = 86, B = 66, C = 67, ["5"] = 53, Escape = 27,
    Control = 17, Alt = 18, Shift = 16,
  }
  _G.tempKey = function(a, b, c)
    local modifier, keycode, fn
    if c == nil then modifier, keycode, fn = 0, a, b
    else modifier, keycode, fn = a, b, c end
    state.keys.nextKeyId = state.keys.nextKeyId + 1
    local rec = { id = state.keys.nextKeyId, modifier = modifier or 0,
      keycode = keycode, fn = fn }
    table.insert(state.keys.registered, rec)
    state.keys.byId[rec.id] = rec
    return rec.id
  end
  _G.killKey = function(id)
    state.keys.byId[id] = nil
    for i = #state.keys.registered, 1, -1 do
      if state.keys.registered[i].id == id then
        table.remove(state.keys.registered, i)
      end
    end
    return true
  end
  _G.holdingModifiers = function()
    return state.keys.modifiersHeld
  end
  _G.getEpoch = function() return state.config.clock end
  -- downloadFile (API Mudleta): noop — testy nie wychodza w siec; auto-check
  -- updatera (wiring.start, tempTimer 10 s) odpala sie w runTimers i bez
  -- tej atrap wywalal pompy timerow w scenariuszach timeoutow echa.
  _G.downloadFile = function() return false end
  -- table.save/table.load: minimalna serializacja Lua (podzbior Mudleta:
  -- tablice/stringi/liczby/booleany), wystarcza dla prefs hosta.
  local function serialize(v, ind)
    local t = type(v)
    if t == "string" then return string.format("%q", v)
    elseif t == "number" or t == "boolean" then return tostring(v)
    elseif t == "table" then
      local parts = {}
      local keys = {}
      for k in pairs(v) do keys[#keys + 1] = k end
      table.sort(keys, function(a, b) return tostring(a) < tostring(b) end)
      for _, k in ipairs(keys) do
        local ks
        if type(k) == "string" and string.match(k, "^[A-Za-z_][A-Za-z0-9_]*$") then
          ks = k .. " = "
        else
          ks = "[" .. serialize(k, "") .. "] = "
        end
        parts[#parts + 1] = ind .. "  " .. ks .. serialize(v[k], ind .. "  ") .. ","
      end
      return "{\n" .. table.concat(parts, "\n") .. "\n" .. ind .. "}"
    end
    return "nil"
  end
  -- lfs: Mudlet ma LuaFileSystem; stub daje minimalne mkdir (rekurencyjne),
  -- ktorego uzywaja storage.lua i host.lua do zakladania katalogow.
  if type(_G.lfs) ~= "table" then
    _G.lfs = {
      mkdir = function(path)
        os.execute('mkdir -p "' .. tostring(path) .. '"')
        return true
      end,
    }
  end
  _G.table = _G.table or {}
  _G.table.save = function(path, tbl)
    local f = io.open(path, "wb")
    if not f then return false end
    f:write("return " .. serialize(tbl, "") .. "\n")
    f:close()
    return true
  end
  _G.table.load = function(path, loadinto)
    local f = io.open(path, "rb")
    if not f then return nil end
    f:close()
    local chunk = loadfile(path)
    if not chunk then error("niepoprawny plik tabeli") end
    local data = chunk()
    if type(data) ~= "table" then return nil end
    -- Mudlet 5.0.1: table.load NIE zwraca danych; deserializuje do
    -- loadinto albo _G (Other.lua table.unpickle).
    local target = type(loadinto) == "table" and loadinto or _G
    for k, v in pairs(data) do target[k] = v end
    return nil
  end
  return M
end

function M.state() return state end

-- feedLine: dopasuj linie do triggerow w kolejnosci rejestracji
-- (jak silnik Mudleta); zwraca nazwe triggera lub nil.
function M.feedLine(line)
  _G.line = line
  local firstName = nil
  local snap = {}
  for _, t in ipairs(state.triggers) do snap[#snap + 1] = t end
  -- Jak TriggerUnit::processDataStream: przechodzi po WSZYSTKICH aktywnych
  -- triggerach (duplikaty tez odpalaja), z pominieniem wylaczonych/zabitych.
  for _, t in ipairs(snap) do
    if M.isTriggerActive(t) then
      for _, p in ipairs(t.patterns or {}) do
        local m = M.rexmatch(p, line)
        if m then
          _G.matches = m
          if type(t.code) == "function" then
            t.code()
          else
            assert(loadstring(t.code))()
          end
          if firstName == nil then firstName = t.name end
          break
        end
      end
    end
  end
  return firstName
end

function M.feedAlias(text)
  local firstName = nil
  local snap = {}
  for _, a in ipairs(state.aliases) do snap[#snap + 1] = a end
  for _, a in ipairs(snap) do
    if not a.dead and a.active ~= false then
      local m = M.rexmatch(a.regex, text)
      if m then
        _G.matches = m
        if type(a.code) == "function" then
          a.code()
        else
          assert(loadstring(a.code))()
        end
        if firstName == nil then firstName = a.name end
      end
    end
  end
  return firstName
end

-- emitEvent: odpal rejestry zdarzen (np. "sysUninstallPackage").
function M.emitEvent(ev, ...)
  for _, fn in ipairs(state.handlers[ev] or {}) do fn(...) end
end

-- --- M10b: interakcje z widgetami ---

-- click: symulacja lewego kliku na labelu (callback + args).
-- Wierne Mudletowi: ukryte okno nie dostaje zdarzen myszy (hideWindow
-- zdejmuje widocznosc do showWindow; host odswietla label ensureLabel).
function M.click(name)
  local c = state.widgets.clicks[name]
  if not c then return false end
  local r = state.widgets.byName and state.widgets.byName[name]
  if r and r.visible == false then return false end
  c.fn(unpack(c.args))
  return true
end

-- pressCmdLine: wpisz tekst i Enter (setCmdLineAction dostaje tekst).
-- Wierne Mudletowi (TCommandLine): linia z akcją jest czyszczona po
-- Enterze przy preferencji autoClear (Mirror tez czysci; host.lua readCmd
-- dokumentuje ten kontrakt). Przy odmowie wysylki host przywraca szkic
-- przez appendCmdLine, wiec stan pola po Enterze ma znaczenie.
function M.pressCmdLine(name, text)
  state.widgets.cmdtext[name] = text
  local fn = state.widgets.cmdactions[name]
  if not fn then return false end
  state.widgets.cmdtext[name] = ""
  fn(text)
  return true
end

-- cmdText: odczyt biezacego tekstu linii komend.
function M.cmdText(name) return state.widgets.cmdtext[name] or "" end

-- keys: rejestr tempKey (F4).
function M.keys() return state.keys end

-- setModifiers: ustaw bitmask trzymanych modyfikatorow (holdingModifiers).
function M.setModifiers(mask) state.keys.modifiersHeld = mask or 0 end

-- advanceClock/setClock: sterowanie zegarem getEpoch (watchdog PTT, F4).
function M.advanceClock(sec) state.config.clock = state.config.clock + sec end
function M.setClock(v) state.config.clock = v end

-- fireKey: symuluj wscisniecie klawisza — dokladne dopasowanie
-- (keycode + suma modyfikatorow), jak dispatcher Mudleta. Zwraca liczbe
-- odpalonych rejestracji.
function M.fireKey(keycode, modifier)
  local fired = 0
  for _, rec in ipairs(state.keys.registered) do
    if rec.keycode == keycode and rec.modifier == (modifier or 0) then
      rec.fn(); fired = fired + 1
    end
  end
  return fired
end

-- runTimers: odpal zarejestrowane tempTimery (w kolejnosci, raz).
-- Indeksowana petla z nil-check: killTimer zostawia martwe sloty
-- (timers[id] = nil), a ipairs zatrzymywalby sie na pierwszej dziurze.
function M.runTimers()
  local t = state.widgets.timers
  state.widgets.timers = {}
  for i = 1, table.maxn(t) do
    local timer = t[i]
    if timer then timer.fn() end
  end
end

-- echoesOf: linie wrzucone do konsoli/labela (echo/cecho/decho/echoLink).
function M.echoesOf(name) return state.widgets.echoes[name] or {} end

-- linksOf: linki echoLink (text + fn) dla konsoli.
function M.linksOf(name) return state.widgets.links[name] or {} end

-- clickLink: kliknij link w konsoli po indeksie lub tekscie.
function M.clickLink(name, which)
  local links = state.widgets.links[name] or {}
  local link = nil
  if type(which) == "number" then
    link = links[which]
  else
    for _, l in ipairs(links) do
      if string.find(l.text, which, 1, true) then link = l break end
    end
  end
  if not link then return false end
  link.fn()
  return true
end

return M
