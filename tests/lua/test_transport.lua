-- Testy M3: transport na mocku linii (PLAN.md §3 M3, decyzje M3-D1..D4).
-- Sekwencje linii gry -> regexy -> decyzje pluginu; gag; send(false);
-- asercja regulaminowa (odebranie NIGDY nie odpowiada).
-- Runner: tests/lua/run.lua (zwroci run()).

local stub = assert(loadfile("tests/lua/mudlet_stub.lua"))()
stub.install()

-- wrap XML tworzy globalna przestrzen arkszept.* (decyzja 16); w tescie
-- emulujemy ja recznie, zanim zaladujemy moduly.
_G.arkszept = {}

-- transport.lua auto-inituje sie przy ladunku, gdy widzi API Mudleta
local T = assert(loadfile("src/arkszept/transport.lua"))()
_G.arkszept.transport = T -- wrap XML (decyzja 16) robi to samo

local function S() return stub.state() end
local function activeT() return stub.activeTriggers() end
local function activeA() return stub.activeAliases() end
local function activeG() return stub.activeGroups() end
local WANT_PATTERNS = {
  "^[ >]*(.+?) szepcze do ciebie: (.+)$",
  "^[ >]*Szepczesz do (.+?): ?(.+)$",
  "^[ >]*Myslisz do ([A-Za-z]+): (.+)$",
  "^[ >]*W twoim umysle rozbrzmiewa glos ([A-Za-z]+): (.+)$",
  "^[ >]*([A-Za-z]+) koncentruje sie przez chwile, a w twoim umysle rozbrzmiewa (?:jej|jego) glos: (.+)$",
  "^[ >]*(?:Szepnij komu co\\?|Nie widzisz takiej postaci\\.)$",
  "^[ >]*Slucham\\?$",
  "^[ >]*Wydaje sie, ze nikt cie nie uslyszal\\.$",
  "^[ >]*Pomysl sobie \\[co\\] \\?$",
}
local function resetSends() S().sends = {} end

-- --- T1: init zbudowal grupe, 9 triggerow (kolejnosc rp) i alias ---
local function t_init()
  assert(#activeT() == 9, "dokladnie 9 aktywnych triggerow, jest " .. #activeT())
  local order = {}
  for _, tr in ipairs(activeT()) do order[#order + 1] = tr.patterns[1] end
  for i = 1, 9 do
    assert(order[i] == WANT_PATTERNS[i], "kolejnosc wzorca [" .. i .. "]: "
      .. tostring(order[i]) .. " ~= " .. tostring(WANT_PATTERNS[i]))
  end
  for _, tr in ipairs(activeT()) do
    assert(tr.isTemp == true, "nowy trigger jest tymczasowy (nie zapisuje sie do XML profilu)")
    assert(type(tr.patterns) == "table" and #tr.patterns == 1, "wzorzec pojedynczy")
  end
  assert(#activeA() == 1, "dokladnie 1 aktywny alias, jest " .. #activeA())
  assert(activeA()[1].isTemp == true, "nowy alias tymczasowy (root, bez XML)")
  assert(activeA()[1].parentName == "", 'alias na root drzewa (parent "")')
end

-- --- T2: idempotentnosc init (restart bez unload nie duplikuje) ---
local function t_init_idempotent()
  T.init()
  for i = 1, 5 do T.init() end
  assert(#activeT() == 9, "po 7x init nadal 9 AKTYWNYCH triggerow, jest " .. #activeT())
  assert(#activeA() == 1, "po 7x init nadal 1 AKTYWNY alias, jest " .. #activeA())
  assert(#activeG() == 0, "nowy init nie tworzy nowych stalych grup (aktywne grupy: " .. #activeG() .. ")")
end

-- --- T1b: init sprzata resztki po starych wersjach (MP-09 F1) ---
-- Stare wersje deweloperskie zostawialy w profilu triggery/aliasy o
-- znanych nazwach poza biezaca grupa (uninstall paczki ich nie usuwa,
-- bo perm* tworzy elementy PROFILU, nie paczki). init() ma likwidowac
-- WSZYSTKIE instancje znanych nazw i odtwarzac dokladnie po jednym.
local function t_init_cleans_legacy_strays()
  -- Symulacja profilu uzytkownika po 8 aktualizacjach: 8 STALYCH kopii kazdego
  -- triggera (nawet rozrzuconych poza grupa) i 8 STALYCH aliasow o nazwach z DEFS.
  for copy = 1, 8 do
    for i, pat in ipairs(WANT_PATTERNS) do
      local names = {"INCOMING","ECHO","TELEPATHY_ECHO","TELEPATHY_REMOTE",
        "TELEPATHY_LOCAL","ERR_WHISPER","ERR_TELEPATHY",
        "ERR_TELEPATHY_OFFLINE","ERR_TELEPATHY_INACTIVE"}
      table.insert(S().triggers,
        {id = 9000 + copy * 20 + i, name = names[i],
         parentName = copy % 2 == 0 and "arkszept" or "inna_grupa",
         patterns = {pat}, code = "stary kod", isTemp = false, active = true, dead = false})
    end
    table.insert(S().aliases,
      {id = 8000 + copy, name = "arkszept_alias", parentName = "",
       regex = "^/old$", code = "stary kod", isTemp = false, active = true, dead = false})
  end
  S().groups["inna_grupa"] = {type = "trigger"}
  T.init()
  assert(#activeT() == 9, "po init dokladnie 9 AKTYWNYCH triggerow (8x8 starych wylaczonych), jest " .. #activeT())
  assert(#activeA() == 1, "po init dokladnie 1 AKTYWNY alias, jest " .. #activeA())
  for _, tr in ipairs(activeT()) do
    assert(tr.code ~= "stary kod", "zadny aktywny trigger nie ma starego kodu")
    assert(tr.isTemp == true, "aktywne triggery sa tymczasowe")
  end

  -- Dowod wykonawczy: pojedyncza linia serwera odpala handler DOKLADNIE 1 raz
  -- (nie 9 razy jak przy naroslych duplikatach).
  T.handlers = {}
  local echoCalls, incCalls = 0, 0
  T.handlers.echo = function(who, payload, medium, line)
    echoCalls = echoCalls + 1
  end
  T.handlers.incoming = function(who, payload, line)
    incCalls = incCalls + 1
  end
  stub.feedLine("Szepczesz do Ktos: 123ABDAAQABABTESTPAYLOAD")
  stub.feedLine("Ktos szepcze do ciebie: 123ABDAAQABABINCOMING")
  assert(echoCalls == 1, "jedno echo serwera = 1 wywolanie handlers.echo (nie duplikaty), jest " .. echoCalls)
  assert(incCalls == 1, "jedna linia przychodzaca = 1 wywolanie handlers.incoming, jest " .. incCalls)
  T.handlers = {}
  S().groups["inna_grupa"] = nil
end

local function t_init_clean_profile_no_kill_calls()
  T.teardown()
  local kills = 0
  local origKill = _G.killTrigger
  local origKillAlias = _G.killAlias
  S().triggers = {}
  S().aliases = {}
  S().groups = {}
  _G.killTrigger = function() kills = kills + 1 return true end
  _G.killAlias = function() kills = kills + 1 return true end
  T.init()
  _G.killTrigger = origKill
  _G.killAlias = origKillAlias
  assert(kills == 0, "czysty profil: zero wywolan kill* (brak naszych starych temp ID), jest " .. kills)
  assert(#activeT() == 9, "czysty profil: 9 aktywnych triggerow po init")
  assert(#activeA() == 1, "czysty profil: 1 aktywny alias po init")
end

-- --- helper: handler capture ---
local function cap()
  local c = {}
  T.handlers.incoming = function(who, payload, line)
    c.ev = "incoming"; c.who = who; c.payload = payload; c.line = line
  end
  T.handlers.echo = function(who, payload, medium, line)
    c.ev = "echo"; c.who = who; c.payload = payload; c.medium = medium; c.line = line
  end
  T.handlers.teleRemote = function(who, payload, line)
    c.ev = "teleRemote"; c.who = who; c.payload = payload; c.line = line
  end
  T.handlers.teleLocal = function(who, payload, line)
    c.ev = "teleLocal"; c.who = who; c.payload = payload; c.line = line
  end
  T.handlers.sendError = function(kind, bearer, line)
    c.ev = "sendError"; c.kind = kind; c.bearer = bearer; c.line = line
  end
  T.handlers.panel = function() c.ev = "panel" end
  return c
end
local function resetHandlers() T.handlers = {} end

-- --- T3: odebrany szept -> handler, gag, REGULAMIN: zero send ---
local function t_incoming()
  local c = cap(); resetSends()
  S().deleteLineCount = 0
  local hit = stub.feedLine("Ktos szepcze do ciebie: 123ABCpayload")
  assert(hit ~= nil, "trigger INCOMING dopasowany")
  assert(c.ev == "incoming" and c.who == "Ktos" and c.payload == "123ABCpayload",
    "captures: " .. tostring(c.who) .. " / " .. tostring(c.payload))
  assert(c.line == "Ktos szepcze do ciebie: 123ABCpayload", "pelna linia do shim")
  -- M7a2: polityka gagu za wiringiem — transport NIE zjada linii
  -- przychodzacych (fail-open: jawny szept zostaje w grze; zjedzenie
  -- robi wiring.ingestIncomingLine przez deleteLine).
  assert(S().deleteLineCount == 0, "M7a2: transport nie zjada INCOMING")
  assert(#S().sends == 0, "REGULAMIN: odebranie nigdy nie odpowiada (send)")
  resetHandlers()
end

-- --- T4: echo wlasne -> handler, BEZ gagu ---
local function t_echo()
  local c = cap(); resetSends()
  S().deleteLineCount = 0
  local hit = stub.feedLine("Szepczesz do Ktos: ramka123")
  assert(hit ~= nil, "trigger ECHO dopasowany")
  assert(c.ev == "echo" and c.who == "Ktos" and c.payload == "ramka123" and
    c.medium == "szept", "echo szept z captures")
  assert(S().deleteLineCount == 0, "transport nie kasuje echa (kasuje shim)")
  assert(c.line == "Szepczesz do Ktos: ramka123", "echo: pelna linia do shim")
  resetHandlers()
end

-- --- T5: echo telepatii wlasne — ten sam handler co szept, medium rozroznia ---
local function t_tele_echo()
  local c = cap()
  local hit = stub.feedLine("Myslisz do Ktos: mysl123")
  assert(hit ~= nil, "trigger TELEPATHY_ECHO dopasowany")
  assert(c.ev == "echo" and c.who == "Ktos" and c.payload == "mysl123" and
    c.medium == "telepatia", "echo telepatia z medium")
  assert(c.line == "Myslisz do Ktos: mysl123", "echo telepatii: pelna linia")
  resetHandlers()
end

-- --- T6: telepatia zdalna ---
local function t_tele_remote()
  local c = cap(); S().deleteLineCount = 0
  local hit = stub.feedLine("W twoim umysle rozbrzmiewa glos Ktos: tresc")
  assert(hit ~= nil, "trigger TELEPATHY_REMOTE")
  assert(c.ev == "teleRemote" and c.who == "Ktos" and c.payload == "tresc")
  assert(c.line == "W twoim umysle rozbrzmiewa glos Ktos: tresc", "teleRemote line")
  assert(S().deleteLineCount == 0, "M7a2: transport nie zjada TELEPATHY_REMOTE")
  resetHandlers()
end

-- --- T7: telepatia lokalna, obie formy zaimkow (?:jej|jego) ---
local function t_tele_local()
  local c = cap(); S().deleteLineCount = 0
  local hit = stub.feedLine("Ktos koncentruje sie przez chwile, a w twoim umysle rozbrzmiewa jej glos: abc")
  assert(hit ~= nil, "trigger TELEPATHY_LOCAL (jej)")
  assert(c.ev == "teleLocal" and c.who == "Ktos" and c.payload == "abc")
  assert(c.line:find("glos: abc", 1, true) ~= nil, "teleLocal pelna linia")
  c = cap()
  hit = stub.feedLine("Ktos koncentruje sie przez chwile, a w twoim umysle rozbrzmiewa jego glos: def")
  assert(hit ~= nil, "trigger TELEPATHY_LOCAL (jego)")
  assert(c.ev == "teleLocal" and c.payload == "def", "forma jego")
  assert(S().deleteLineCount == 0, "M7a2: transport nie zjada TELEPATHY_LOCAL")
  resetHandlers()
end

-- --- T8..T11: linie bledow -> sendError(kind) + gag ---
local function t_errors()
  local cases = {
    {"Szepnij komu co?", "ERR_WHISPER", "generic", "szept"},
    {"Nie widzisz takiej postaci.", "ERR_WHISPER", "generic", "szept"},
    {"Slucham?", "ERR_TELEPATHY", "generic", "telepatia"},
    {"Wydaje sie, ze nikt cie nie uslyszal.", "ERR_TELEPATHY_OFFLINE", "offline", "telepatia"},
    {"Pomysl sobie [co] ?", "ERR_TELEPATHY_INACTIVE", "inactive", "telepatia"},
  }
  for _, case in ipairs(cases) do
    local c = cap(); S().deleteLineCount = 0; resetSends()
    local hit = stub.feedLine(case[1])
    assert(hit ~= nil, "trigger " .. case[2] .. " dopasowany")
    assert(c.ev == "sendError" and c.kind == case[3] and c.bearer == case[4],
      case[2] .. " kind=" .. tostring(c.kind) .. " bearer=" .. tostring(c.bearer))
    assert(S().deleteLineCount == 0, case[2] .. ": transport nie kasuje, kasuje shim")
    assert(c.line == case[1], case[2] .. ": sendError dostaje pelna linie")
    assert(#S().sends == 0, case[2] .. ": blad NIE odpowiada (regulamin)")
    resetHandlers()
  end
end

-- --- T12: linia niedopasowana -> cisza ---
local function t_nomatch()
  local c = cap(); S().deleteLineCount = 0; resetSends()
  local hit = stub.feedLine("Jestes w lesie. Widzisz drzewa.")
  assert(hit == nil, "brak matchu")
  assert(c.ev == nil, "zadnen handler nie wywolany")
  assert(S().deleteLineCount == 0, "bez gagu")
  assert(#S().sends == 0, "bez send")
  resetHandlers()
end

-- -
-- T24: warianty odstepow echo z markerem: przechwytuje ECHO, payload zaczyna sie
-- od 123ABD (po trim w actionFor), a linia przekazywana do mostka pasuje do
-- JS ECHO_RE (/^Szepczesz do (.+?): (.+)$/) z arkszept_logic.js.
local function t_echo_spacing_variants_canonical_and_marker()
  local gm = assert(loadfile("src/arkszept/gui_marker.lua"))()
  local cases = {
    "Szepczesz do Ktos: 123ABDAAQABABSTD",
    "  Szepczesz do Ktos: 123ABDAAQABABLEAD",
    "Szepczesz do Ktos:123ABDAAQABABNOSPACE",
  }
  for _, rawLine in ipairs(cases) do
    local c = cap()
    local hit = stub.feedLine(rawLine)
    assert(hit ~= nil and c.ev == "echo", "ECHO trigger zlapal wariant: " .. rawLine)
    assert(c.payload:sub(1, 6) == "123ABD",
      "payload przekazany dalej zaczyna sie od 123ABD, jest: " .. tostring(c.payload):sub(1, 20))
    assert(gm.actionFor("echo", c.payload) == "gag",
      "gui_marker.actionFor daje gag dla wariantu")
    assert(c.line == "Szepczesz do Ktos: " .. c.payload,
      "linia do mostka jest kanoniczna dla JS ECHO_RE: " .. tostring(c.line))
    assert(stub.rexmatch("^Szepczesz do (.+?): (.+)$", c.line) ~= nil,
      "linia do mostka przechodzi JS ECHO_RE")
    resetHandlers()
  end

  -- Jawny szept bez markera NIE jest gadowany (fail-open jawnego tekstu).
  local c = cap()
  stub.feedLine("Szepczesz do Ktos: zwykly tekst do gracza")
  assert(c.ev == "echo" and c.payload == "zwykly tekst do gracza", "jawny echo przechwycone normalnie")
  assert(gm.actionFor("echo", c.payload) == "keep", "jawny echo zostaje keep (nie gag)")
  resetHandlers()
end

-- T13: alias /arkszept (case-insensitive) -> panel ---
local withModule

-- T13: alias /arkszept (case-insensitive) otwiera natywne okno przez gui_session,
-- bez handlera starego panelu i bez lokalnego kasowania linii.
local function nativeGsMock(onOpen)
  return function()
    return {
      ensure = function()
        return {
          showOrFocusWindow = function(self)
            onOpen()
            return true
          end,
        }
      end,
    }
  end
end

local function t_alias()
  local oldMatches = _G.matches
  local opens = 0
  withModule("arkszept.gui_session", nativeGsMock(function() opens = opens + 1 end), function()
    S().deleteLineCount = 0
    local hit = stub.feedAlias("/arkszept")
    assert(hit ~= nil, "alias /arkszept dopasowany")
    assert(opens == 1, "otwarcie okna wywolane raz, jest " .. opens)
    local c = cap()
    hit = stub.feedAlias("/ARKSZEPT")
    assert(hit ~= nil, "alias case-insensitive dopasowany")
    assert(c.ev == nil and c.payload == nil, "brak wywolania handlers.panel")
    assert(S().deleteLineCount == 0, "alias nie kasuje linii w transporcie")
    resetHandlers()
  end)
  assert(stub.feedAlias("/arkszept okno") == nil, "okno alias juz nie istnieje")
  assert(stub.feedAlias("/arkszept szerokosc waska") == nil, "szerokosc alias nie istnieje")
  assert(stub.feedAlias("/arkszept szukaj abc") == nil, "szukaj alias nie istnieje")
  assert(stub.feedAlias("/arkszept extra") == nil, "obce podkomendy nie pasuja")
  assert(stub.feedAlias("/ArkSzept Aktualizuj") ~= nil, "aktualizuj dopasowane case-insensitive")
  assert(string.lower(_G.matches[2]) == "aktualizuj", "grupa aktualizuj w matches[2]")
  _G.matches = oldMatches
end

local function t_alias_rejects_legacy_subcommands()
  local hostLoaded = false
  withModule("arkszept.host", function() hostLoaded = true return {} end, function()
    withModule("arkszept.gui_session", nativeGsMock(function() end), function()
      for _, word in ipairs({ "okno", "szerokosc", "szukaj" }) do
        assert(stub.feedAlias("/arkszept " .. word) == nil, word .. " nie jest aliasem")
        _G.matches = { "/arkszept " .. word }
        local r = T.onAlias()
        assert(r == true, "onAlias otwiera natywne okno, nie stary panel")
      end
    end)
  end)
  assert(hostLoaded == false, "stary modul host nigdy nie jest ladowany")
end


local function t_send()
  resetSends()
  T.send("szepnij Ktos ramka")
  assert(#S().sends == 1, "send wywolany")
  assert(S().sends[1].cmd == "szepnij Ktos ramka", "komenda")
  assert(S().sends[1].show == false, "send(cmd, false): echo wlasne ukryte")
end

-- --- T15: teardown zdejmuje grupe, trigger i alias ---
local function t_teardown()
  T.teardown()
  assert(#activeG() == 0, "0 aktywnych naszych grup po teardown")
  assert(#activeT() == 0, "0 AKTYWNYCH triggerow po teardown, jest " .. #activeT())
  assert(#activeA() == 0, "0 AKTYWNYCH aliasow po teardown, jest " .. #activeA())
  local c = cap()
  local hit = stub.feedLine("Ktos szepcze do ciebie: abc")
  assert(hit == nil and c.ev == nil, "po teardown cisza (zaden handler nie odpala)")
  assert(stub.feedAlias("/arkszept") == nil, "po teardown alias nie odpala")
  resetHandlers()
end

-- --- T15b: sysUninstallPackage zdejmuje transport tylko dla naszej paczki ---
local function t_uninstall_event()
  T.init()
  assert(#activeT() == 9, "przed eventem: 9 aktywnych triggerow")
  assert(#activeA() == 1, "przed eventem: 1 aktywny alias")
  -- Stub przekazuje ... bez doklejania nazwy zdarzenia; prawdziwy Mudlet
  -- przekazuje mArgumentList = { "sysUninstallPackage", packageName } (Host.cpp).
  stub.emitEvent("sysUninstallPackage", "sysUninstallPackage", "inna_paczka")
  assert(#activeT() == 9, "uninstall innej paczki nie rusza triggerow ArkSzept")
  assert(#activeA() == 1, "uninstall innej paczki nie rusza aliasu ArkSzept")
  stub.emitEvent("sysUninstallPackage", "sysUninstallPackage", "arkszept")
  assert(#activeT() == 9 and #activeA() == 1,
    "krotsza nazwa nie jest nazwa zainstalowanej paczki z config.lua")
  stub.emitEvent("sysUninstallPackage", "sysUninstallPackage", "arkadia_mudlet_arkszept")
  assert(#activeT() == 0, "uninstall ArkSzept: 0 aktywnych triggerow")
  assert(#activeA() == 0, "uninstall ArkSzept: 0 aktywnych aliasow")
end

-- --- T16: init po teardown odtwarza pelny stan (idempotentnosc cyklu) ---
local function t_reinit()
  T.init()
  assert(#activeT() == 9 and #activeA() == 1, "reinit: 9 aktywnych + 1 aktywny alias")
end

local function t_commands()
  assert(W.whisperCommand("komus", "ramka") == "szepnij komus ramka",
    "whisperCommand")
  assert(W.telepathyCommand("kogos", "ramka") == "pomysl do kogos ramka",
    "telepathyCommand")
end

-- --- T18: mid-packet split — sekwencja feedLine, trigger wielokrotnie ---
local function t_split()
  local c = cap()
  stub.feedLine("Ktos szepcze do ciebie: czesc1")
  stub.feedLine("ciag dalszy linii")
  stub.feedLine("Ktos szepcze do ciebie: czesc2")
  assert(c.ev == "incoming" and c.payload == "czesc2",
    "kolejne dopasowanie nadpisuje (stan per linia, reassembly dopiero M4)")
  resetHandlers()
end

withModule = function(name, loader, fn)
  local oldPreload, oldLoaded = package.preload[name], package.loaded[name]
  package.preload[name], package.loaded[name] = loader, nil
  local ok, err = pcall(fn)
  package.preload[name], package.loaded[name] = oldPreload, oldLoaded
  assert(ok, err)
end

local function withDefs(defs, fn)
  local i = 1
  while true do
    local name, old = debug.getupvalue(T.dispatch, i)
    assert(name, "brak upvalue DEFS")
    if name == "DEFS" then
      debug.setupvalue(T.dispatch, i, defs)
      local ok, err = pcall(fn)
      debug.setupvalue(T.dispatch, i, old)
      assert(ok, err)
      return
    end
    i = i + 1
  end
end

-- T19: nieznany trigger, brak handlera i pusta definicja sa cicha.
local function t_dispatch_guards()
  local c = cap()
  _G.matches = {"linia", "Ktos", "ladunek"}
  T.dispatch("NIE_ZNANY")
  assert(c.ev == nil, "nieznana definicja jest ignorowana")
  resetHandlers()
  T.dispatch("INCOMING")
  withDefs({}, function()
    T.dispatch("INCOMING")
    T.init()
    assert(#activeT() == 0 and #activeA() == 1,
      "pusta definicja nie rejestruje triggerow (alias zostaje)")
  end)
  T.init()
  assert(#activeT() == 9 and #activeA() == 1, "DEFS przywrocone")
end

-- T20: alias aktualizuj i sciezki natywnego okna (matches[2] nil/false/inny).
local function t_alias_update_dependencies()
  local oldMatches = _G.matches
  local opens = 0
  local function nativeCounting()
    return nativeGsMock(function() opens = opens + 1 end)
  end
  _G.matches = nil
  withModule("arkszept.gui_session", nativeCounting(), function()
    assert(T.onAlias() == true, "brak matches otwiera natywne okno")
    _G.matches = {}
    assert(T.onAlias() == true, "brak grupy otwiera natywne okno")
    _G.matches = { [2] = false }
    assert(T.onAlias() == true, "grupa false otwiera natywne okno")
    _G.matches = { [2] = 123 }
    assert(T.onAlias() == true, "grupa liczbowa otwiera natywne okno")
    _G.matches = { [2] = "inny" }
    assert(T.onAlias() == true, "inna grupa otwiera natywne okno")
  end)
  assert(opens == 5, "piec sciezek okna, jest " .. opens)

  local checks = 0
  local function updateWith(loader)
    withModule("arkszept.updater", loader, function()
      _G.matches = {[2] = "AKTUALIZUJ"}
      assert(T.onAlias() == true, "aktualizuj zwraca true")
    end)
  end
  updateWith(function() error("brak updatera") end)
  updateWith(function() return false end)
  updateWith(function() return {} end)
  updateWith(function()
    return {check = function(manual)
      assert(manual == true, "reczne sprawdzenie aktualizacji")
      checks = checks + 1
    end}
  end)
  assert(checks == 1, "updater wywolany tylko z dostepnym check")
  _G.matches = oldMatches
end

-- T21: szerokosc obsluguje brak hosta, hosta bez metody i brak echo.
local function t_alias_width_dependencies()
  local oldMatches, oldEcho = _G.matches, _G.echo
  local echoes, modes = {}, {}
  _G.echo = function(text) echoes[#echoes + 1] = text end
  local function widthWith(loader, mode)
    withModule("arkszept.host", loader, function()
      _G.matches = {[3] = "SZEROKOSC", [4] = mode}
      T.onAlias()
    end)
  end
  widthWith(function() error("brak hosta") end, false)
  widthWith(function() error("brak hosta") end, "waska")
  widthWith(function() return false end, "szeroka")
  widthWith(function() return {} end, "auto")
  widthWith(function()
    return {setWidthMode = function(mode) modes[#modes + 1] = mode end}
  end, "waska")
  assert(#modes == 1 and modes[1] == "waska", "setWidthMode tylko z metoda")
  assert(#echoes == 5 and echoes[1]:match("^Użycie:"),
    "brak trybu pokazuje uzycie, poprawne tryby maja potwierdzenie")

  widthWith(function() return {} end, "zla")
  assert(echoes[#echoes]:match("^Użycie:"), "bledny tryb pokazuje uzycie")
  _G.echo = nil
  widthWith(function() return {} end, "zla")
  widthWith(function() return {} end, "auto")
  _G.matches, _G.echo = oldMatches, oldEcho
end

-- T22: filtr i panel sa niezalezne od dostepnosci hosta i handlera.
local function t_alias_filter_dependencies()
  local oldMatches = _G.matches
  local filters = {}
  local function filterWith(loader, phrase, withPanel)
    withModule("arkszept.host", loader, function()
      resetHandlers()
      if withPanel then T.handlers.panel = function() filters.panel = true end end
      _G.matches = {[5] = "SZUKAJ", [6] = phrase}
      T.onAlias()
    end)
  end
  filterWith(function() error("brak hosta") end, "abc", false)
  filterWith(function() return false end, false, false)
  filterWith(function() return {} end, "", false)
  filterWith(function()
    return {setFilter = function(text) filters[#filters + 1] = text end}
  end, "abc", true)
  assert(#filters == 1 and filters[1] == "abc" and filters.panel,
    "filtr i panel z dostepnymi zaleznosciami")
  resetHandlers()
  _G.matches = {}
  T.onAlias()
  _G.matches = oldMatches
end

-- T23: odrzucenie komendy cofa tylko zarejestrowany token korelacji.
local function t_alias_window_dependencies()
  local oldMatches = _G.matches
  _G.matches = {}
  local function windowWith(loader)
    local result
    withModule("arkszept.gui_session", loader, function()
      result = T.onAlias()
    end)
    return result
  end
  assert(windowWith(function() error("brak gui_session") end) == false, "require error -> false")
  assert(windowWith(function() return false end) == false, "modul false -> false")
  assert(windowWith(function() return 42 end) == false, "modul nie-tabela -> false")
  assert(windowWith(function() return {} end) == false, "brak ensure -> false")
  assert(windowWith(function()
    return { ensure = function() error("ensure boom") end }
  end) == false, "ensure wyjatek -> false")
  assert(windowWith(function()
    return { ensure = function() return nil end }
  end) == false, "ensure nil -> false")
  assert(windowWith(function()
    return { ensure = function() return 7 end }
  end) == false, "ensure nie-tabela -> false")
  assert(windowWith(function()
    return { ensure = function() return {} end }
  end) == false, "brak showOrFocusWindow -> false")
  assert(windowWith(function()
    return { ensure = function()
      return { showOrFocusWindow = function() error("show boom") end }
    end }
  end) == false, "showOrFocusWindow wyjatek -> false")
  local gotSelf = false
  assert(windowWith(function()
    return { ensure = function()
      return { showOrFocusWindow = function(self)
        gotSelf = self ~= nil
        return nil, "brak helpera juz zgloszony przez sesje"
      end }
    end }
  end) == true, "poprawne wykonanie pcall zwraca true takze przy nil wyniku metody")
  assert(gotSelf, "showOrFocusWindow wywolane z self (metoda dwukropkowa)")
  _G.matches = oldMatches
end

local function t_load_without_optional_api()
  local oldPerm, oldGlobal, oldRegister =
    _G.permGroup, _G.arkszept, _G.registerAnonymousEventHandler
  _G.permGroup, _G.arkszept, _G.registerAnonymousEventHandler = nil, nil, nil
  local ok, isolated = pcall(assert(loadfile("src/arkszept/transport.lua")))
  _G.permGroup, _G.arkszept, _G.registerAnonymousEventHandler =
    oldPerm, oldGlobal, oldRegister
  assert(ok and type(isolated) == "table", "ladunek bez API Mudleta")
  assert(type(isolated.dispatch) == "function" and type(isolated.onAlias) == "function",
    "eksport pozostaje dostepny bez API")
end


local function t_prompt_prefix_lines_1to1()
  local gm = assert(loadfile("src/arkszept/gui_marker.lua"))()
  local cases = {
    {
      raw = "> Szepczesz do Ktos: 123ABDAAQABABTESTPAYLOAD",
      kind = "echo", who = "Ktos", payload = "123ABDAAQABABTESTPAYLOAD",
      line = "Szepczesz do Ktos: 123ABDAAQABABTESTPAYLOAD", markerKind = "echo",
    },
    {
      raw = ">  Szepczesz do Ktos:123ABDAAQABABNOSPACE",
      kind = "echo", who = "Ktos", payload = "123ABDAAQABABNOSPACE",
      line = "Szepczesz do Ktos: 123ABDAAQABABNOSPACE", markerKind = "echo",
    },
    {
      raw = "> Myslisz do Ktos: 123ABDTELEECHO",
      kind = "echo", who = "Ktos", payload = "123ABDTELEECHO",
      line = "Myslisz do Ktos: 123ABDTELEECHO", markerKind = "echo",
    },
    {
      raw = "> Ktos szepcze do ciebie: 123ABDINCOMING1",
      kind = "incoming", who = "Ktos", payload = "123ABDINCOMING1",
      line = "Ktos szepcze do ciebie: 123ABDINCOMING1", markerKind = "incoming",
    },
    {
      raw = ">  Ktos szepcze do ciebie: >nickowe", kind = "incoming",
      who = "Ktos", payload = ">nickowe",
      line = "Ktos szepcze do ciebie: >nickowe", markerKind = "incoming",
    },
    {
      raw = "> W twoim umysle rozbrzmiewa glos Ktos: 123ABDREMOTE",
      kind = "teleRemote", who = "Ktos", payload = "123ABDREMOTE",
      line = "W twoim umysle rozbrzmiewa glos Ktos: 123ABDREMOTE", markerKind = "teleRemote",
    },
    {
      raw = "> Ktos koncentruje sie przez chwile, a w twoim umysle rozbrzmiewa jej glos: 123ABDHER",
      kind = "teleLocal", who = "Ktos", payload = "123ABDHER",
      line = "Ktos koncentruje sie przez chwile, a w twoim umysle rozbrzmiewa jej glos: 123ABDHER",
      markerKind = "teleLocal",
    },
    {
      raw = "> Ktos koncentruje sie przez chwile, a w twoim umysle rozbrzmiewa jego glos: jawny tekst",
      kind = "teleLocal", who = "Ktos", payload = "jawny tekst",
      line = "Ktos koncentruje sie przez chwile, a w twoim umysle rozbrzmiewa jego glos: jawny tekst",
      markerKind = "teleLocal",
    },
  }
  for _, tc in ipairs(cases) do
    local c = cap()
    local hit = stub.feedLine(tc.raw)
    assert(hit ~= nil and c.ev == tc.kind, "trigger zlapal linie z promptem: " .. tc.raw)
    assert(c.who == tc.who, "czysty odbiorca/nadawca bez > i spacji: " .. tostring(c.who))
    assert(c.payload == tc.payload, "ladunek bez zmiany: " .. tostring(c.payload))
    assert(c.line == tc.line, "linia do mostka kanoniczna bez prompta: " .. tostring(c.line))
    local expectAction = (tc.payload:sub(1, 6) == "123ABD") and "gag" or "keep"
    assert(gm.actionFor(tc.markerKind, c.payload) == expectAction,
      "actionFor zgodny z markerem w ladunku dla: " .. tc.raw)
    resetHandlers()
  end

  local c = cap()
  local hit = stub.feedLine("> Slucham?")
  assert(hit ~= nil and c.ev == "sendError", "blad telepatii z promptem zlapienny")
  assert(c.line == "Slucham?", "linia bledu bez prompta dla JS ERR_RE: " .. tostring(c.line))
  assert(gm.actionFor("sendError", "telepatia") == "gag")
  resetHandlers()
end

return function()
  t_init()
  t_init_idempotent()
  t_init_cleans_legacy_strays()
  t_init_clean_profile_no_kill_calls()
  t_incoming()
  t_echo()
  t_echo_spacing_variants_canonical_and_marker()
  t_tele_echo()
  t_tele_remote()
  t_tele_local()
  t_errors()
  t_prompt_prefix_lines_1to1()
  t_nomatch()
  t_alias()
  t_send()
  t_dispatch_guards()
  t_alias_update_dependencies()
  t_alias_rejects_legacy_subcommands()
  t_alias_window_dependencies()
  t_load_without_optional_api()
  t_teardown()
  t_uninstall_event()
  t_reinit()
  t_split()
end
