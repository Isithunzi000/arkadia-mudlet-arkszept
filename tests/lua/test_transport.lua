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
local W = assert(loadfile("src/arkszept/wire.lua"))()

local function S() return stub.state() end
local function resetSends() S().sends = {} end

-- --- T1: init zbudowal grupe, 9 triggerow (kolejnosc rp) i alias ---
local function t_init()
  assert(S().groups["arkszept"], "grupa arkszept istnieje")
  assert(#S().triggers == 9, "dokladnie 9 triggerow, jest " .. #S().triggers)
  local order = {}
  for _, tr in ipairs(S().triggers) do order[#order + 1] = tr.name end
  local want = {"INCOMING", "ECHO", "TELEPATHY_ECHO", "TELEPATHY_REMOTE",
    "TELEPATHY_LOCAL", "ERR_WHISPER", "ERR_TELEPATHY",
    "ERR_TELEPATHY_OFFLINE", "ERR_TELEPATHY_INACTIVE"}
  for i = 1, 9 do
    assert(order[i] == want[i], "kolejnosc rejestracji [" .. i .. "]: " ..
      tostring(order[i]) .. " ~= " .. want[i])
  end
  assert(#S().aliases == 1, "dokladnie 1 alias")
  -- ksztalt API desktop 5.0.1 (zweryfikowany AppImage): parent po
  -- NAZWIE grupy, wzorzec jako TABELA (multiline trigger), alias na
  -- root drzewa jako parent "" — nie id/parent 0.
  for _, tr in ipairs(S().triggers) do
    assert(tr.parentName == "arkszept",
      "trigger parent po nazwie: " .. tostring(tr.parentName))
    assert(type(tr.patterns) == "table" and #tr.patterns == 1,
      "wzorzec jako tabela jednoelementowa: " .. tostring(tr.patterns))
  end
  assert(S().aliases[1].parentName == "",
    "alias na root drzewa (parent \"\")")
end

-- --- T2: idempotentnosc init (restart bez unload nie duplikuje) ---
local function t_init_idempotent()
  T.init()
  T.init()
  assert(#S().triggers == 9, "po ponownym init nadal 9 triggerow")
  assert(#S().aliases == 1, "po ponownym init nadal 1 alias")
end

-- --- T1b: init sprzata resztki po starych wersjach (MP-09 F1) ---
-- Stare wersje deweloperskie zostawialy w profilu triggery/aliasy o
-- znanych nazwach poza biezaca grupa (uninstall paczki ich nie usuwa,
-- bo perm* tworzy elementy PROFILU, nie paczki). init() ma likwidowac
-- WSZYSTKIE instancje znanych nazw i odtwarzac dokladnie po jednym.
local function t_init_cleans_legacy_strays()
  -- resztki: trigger o nazwie wzorca poza grupa + zduplikowany alias
  table.insert(S().triggers,
    {id = 991, name = "INCOMING", parentName = "", patterns = {"x"},
     code = "stary kod"})
  table.insert(S().triggers,
    {id = 992, name = "ECHO", parentName = "inna_grupa", patterns = {"y"},
     code = "stary kod"})
  table.insert(S().aliases,
    {id = 993, name = "arkszept_alias", parentName = "", regex = "^/x$",
     code = "stary kod"})
  T.init()
  assert(#S().triggers == 9,
    "po init dokladnie 9 triggerow (stray wyczyszczony), jest "
      .. #S().triggers)
  for _, tr in ipairs(S().triggers) do
    assert(tr.parentName == "arkszept",
      "po init wszystkie triggery w grupie: " .. tostring(tr.name)
        .. " parent=" .. tostring(tr.parentName))
    assert(tr.code ~= "stary kod",
      "po init zaden trigger nie jest starym kodem")
  end
  assert(#S().aliases == 1,
    "po init dokladnie 1 alias (duplikat wyczyszczony), jest "
      .. #S().aliases)
  assert(S().aliases[1].code ~= "stary kod",
    "po init alias nie jest starym kodem")
end

local function t_init_clean_profile_no_kill_calls()
  -- MP-09 F1: czysty profil (brak grupy, wzorcow i aliasu) — exists()
  -- zwraca 0 i killTrigger/killAlias NIE sa wywolywane; init tworzy
  -- dokladnie jeden komplet. Brak tego przebiegu zostawial galezie
  -- false removeOld odkryte (pomiar MP-09).
  local kills = 0
  local origKill = _G.killTrigger
  local origKillAlias = _G.killAlias
  -- czysty profil: pusty rejestr triggerow/aliasow/grup (wczesniejsze
  -- testy zostawily pelny komplet — MP-09 F1 bylaby glucha)
  S().triggers = {}
  S().aliases = {}
  S().groups = {}
  _G.killTrigger = function() kills = kills + 1 return true end
  _G.killAlias = function() kills = kills + 1 return true end
  T.init()
  _G.killTrigger = origKill
  _G.killAlias = origKillAlias
  assert(kills == 0, "czysty profil: zero wywolan kill*, jest " .. kills)
  assert(#S().triggers == 9, "czysty profil: 9 triggerow po init")
  assert(#S().aliases == 1, "czysty profil: 1 alias po init")
end

-- --- helper: handler capture ---
local function cap()
  local c = {}
  T.handlers.incoming = function(who, payload) c.ev = "incoming"; c.who = who; c.payload = payload end
  -- jeden handler echa z medium, 1:1 z rp handleEcho(_, _, "szept"/"telepatia")
  T.handlers.echo = function(who, payload, medium) c.ev = "echo"; c.who = who; c.payload = payload; c.medium = medium end
  T.handlers.teleRemote = function(who, payload) c.ev = "teleRemote"; c.who = who; c.payload = payload end
  T.handlers.teleLocal = function(who, payload) c.ev = "teleLocal"; c.who = who; c.payload = payload end
  T.handlers.sendError = function(kind, bearer) c.ev = "sendError"; c.kind = kind; c.bearer = bearer end
  T.handlers.panel = function() c.ev = "panel" end
  return c
end
local function resetHandlers() T.handlers = {} end

-- --- T3: odebrany szept -> handler, gag, REGULAMIN: zero send ---
local function t_incoming()
  local c = cap(); resetSends()
  S().deleteLineCount = 0
  local hit = stub.feedLine("Ktos szepcze do ciebie: 123ABCpayload")
  assert(hit == "INCOMING", "trigger INCOMING, jest " .. tostring(hit))
  assert(c.ev == "incoming" and c.who == "Ktos" and c.payload == "123ABCpayload",
    "captures: " .. tostring(c.who) .. " / " .. tostring(c.payload))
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
  assert(hit == "ECHO", "trigger ECHO, jest " .. tostring(hit))
  assert(c.ev == "echo" and c.who == "Ktos" and c.payload == "ramka123" and
    c.medium == "szept", "echo szept z captures")
  assert(S().deleteLineCount == 0, "echo wlasne NIE jest gaggowane (M3-D3)")
  resetHandlers()
end

-- --- T5: echo telepatii wlasne — ten sam handler co szept, medium rozroznia ---
local function t_tele_echo()
  local c = cap()
  local hit = stub.feedLine("Myslisz do Ktos: mysl123")
  assert(hit == "TELEPATHY_ECHO", "trigger TELEPATHY_ECHO, jest " .. tostring(hit))
  assert(c.ev == "echo" and c.who == "Ktos" and c.payload == "mysl123" and
    c.medium == "telepatia", "echo telepatia z medium")
  resetHandlers()
end

-- --- T6: telepatia zdalna ---
local function t_tele_remote()
  local c = cap(); S().deleteLineCount = 0
  local hit = stub.feedLine("W twoim umysle rozbrzmiewa glos Ktos: tresc")
  assert(hit == "TELEPATHY_REMOTE", "trigger TELEPATHY_REMOTE")
  assert(c.ev == "teleRemote" and c.who == "Ktos" and c.payload == "tresc")
  assert(S().deleteLineCount == 0, "M7a2: transport nie zjada TELEPATHY_REMOTE")
  resetHandlers()
end

-- --- T7: telepatia lokalna, obie formy zaimkow (?:jej|jego) ---
local function t_tele_local()
  local c = cap(); S().deleteLineCount = 0
  local hit = stub.feedLine("Ktos koncentruje sie przez chwile, a w twoim umysle rozbrzmiewa jej glos: abc")
  assert(hit == "TELEPATHY_LOCAL", "trigger TELEPATHY_LOCAL (jej)")
  assert(c.ev == "teleLocal" and c.who == "Ktos" and c.payload == "abc")
  c = cap()
  hit = stub.feedLine("Ktos koncentruje sie przez chwile, a w twoim umysle rozbrzmiewa jego glos: def")
  assert(hit == "TELEPATHY_LOCAL", "trigger TELEPATHY_LOCAL (jego)")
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
    assert(hit == case[2], "trigger " .. case[2] .. ", jest " .. tostring(hit))
    assert(c.ev == "sendError" and c.kind == case[3] and c.bearer == case[4],
      case[2] .. " kind=" .. tostring(c.kind) .. " bearer=" .. tostring(c.bearer))
    assert(S().deleteLineCount == 1, case[2] .. " gaggowany")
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

-- --- T13: alias /arkszept (case-insensitive) -> panel ---
local function t_alias()
  local c = cap()
  local hit = stub.feedAlias("/arkszept")
  assert(hit ~= nil, "alias /arkszept dopasowany")
  assert(c.ev == "panel", "alias otwiera panel (handler)")
  c = cap()
  hit = stub.feedAlias("/ARKSZEPT")
  assert(hit ~= nil and c.ev == "panel", "alias case-insensitive")
  resetHandlers()
end

-- --- T14: send z echo wylaczonym (send(false)) ---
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
  assert(S().groups["arkszept"] == nil, "grupa zdjeta")
  assert(#S().triggers == 0, "0 triggerow po teardown")
  assert(#S().aliases == 0, "0 aliasow po teardown")
  local c = cap()
  local hit = stub.feedLine("Ktos szepcze do ciebie: abc")
  assert(hit == nil and c.ev == nil, "po teardown cisza")
  resetHandlers()
end

-- --- T15b: sysUninstallPackage zdejmuje transport (wzorzec destroy() rp) ---
local function t_uninstall_event()
  T.init()
  assert(#S().triggers == 9, "przed eventem: 9 triggerow")
  stub.emitEvent("sysUninstallPackage")
  assert(#S().triggers == 0, "sysUninstallPackage: 0 triggerow")
  assert(#S().aliases == 0, "sysUninstallPackage: 0 aliasow")
end

-- --- T16: init po teardown odtwarza pelny stan (idempotentnosc cyklu) ---
local function t_reinit()
  T.init()
  assert(#S().triggers == 9 and #S().aliases == 1, "reinit: 9 + 1")
end

-- --- T17: komendy wysylki 1:1 z rp (wire.js:422/:435) ---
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

local function withModule(name, loader, fn)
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

local function withSend(fn, body)
  local old = T.send
  T.send = fn
  local ok, err = pcall(body)
  T.send = old
  assert(ok, err)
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
    assert(#S().triggers == 0 and #S().aliases == 1,
      "pusta definicja nie rejestruje triggerow")
  end)
  T.init()
  assert(#S().triggers == 9 and #S().aliases == 1, "DEFS przywrocone")
end

-- T20: alias bez matches oraz wszystkie warianty opcjonalnego updatera.
local function t_alias_update_dependencies()
  local oldMatches = _G.matches
  _G.matches = nil
  local c = cap()
  T.onAlias()
  assert(c.ev == "panel", "brak matches otwiera zwykly panel")
  resetHandlers()

  local checks = 0
  local function updateWith(loader)
    withModule("arkszept.updater", loader, function()
      _G.matches = {[2] = "AKTUALIZUJ"}
      T.onAlias()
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
local function t_send_conscious_failures()
  local registered, discarded, sent = {}, {}, {}
  local ref
  ref = {sendErrors = {
    register = function(self, record)
      assert(self == ref, "register dostaje sentRef")
      assert(record.bearer and record.recipient and record.payload,
        "register dostaje kompletny rekord")
      registered[#registered + 1] = record
      return "token-" .. #registered
    end,
    discard = function(token) discarded[#discarded + 1] = token end,
  }}
  withSend(function() error("odrzucenie lokalne") end, function()
    local ok, err = T.sendConscious("szepnij Ktos tajne", ref)
    assert(not ok and tostring(err):match("odrzucenie lokalne"), "blad wysylki")
    assert(#registered == 1 and #discarded == 1 and discarded[1] == "token-1",
      "token cofniety po odrzuceniu")
    ok = T.sendConscious("pokaz mape", ref)
    assert(not ok and #registered == 1 and #discarded == 1,
      "nieznana komenda nie tworzy tokenu")
    ok = T.sendConscious("pomysl do Ktos tajne", nil)
    assert(not ok, "blad bez sentRef jest zwracany")
  end)
  withSend(function(cmd) sent[#sent + 1] = cmd end, function()
    assert(T.sendConscious("pomysl do Ktos tajne", ref))
    assert(#registered == 2 and registered[2].bearer == "telepatia",
      "telepatia rejestruje wlasciwy nosnik")
    assert(#discarded == 1 and #sent == 1, "sukces nie cofa tokenu")
  end)
end

-- T24: granice zbroi, telepatii, form adresata i bledu pojedynczej linii.
local function t_send_frame_boundaries()
  local lines, armorError, armorArgs = {}, nil, nil
  local fake = {
    armorPayload = function(frame, msgId)
      armorArgs = {frame, msgId}
      if armorError then error(armorError) end
      return lines
    end,
    whisperCommand = function(who, line)
      return "szepnij " .. tostring(who) .. " " .. line
    end,
    telepathyCommand = function(who, line)
      return "pomysl do " .. tostring(who) .. " " .. line
    end,
  }
  withModule("arkszept.wire", function() return fake end, function()
    armorError = "za dluga"
    local result = T.sendFrameLines(nil, {type = "msg"}, "abc")
    assert(not result.ok and result.status == "nie-wyslano" and
      result.sentLines == 0 and result.totalLines == 0 and
      result.reason == "Wiadomość za długa", "blad zbroi jest mapowany")
    assert(armorArgs[1].type == "msg" and armorArgs[2] == "abc",
      "armorPayload dostaje ramke i msgId")

    armorError, lines = nil, {"x"}
    result = T.sendFrameLines({bearer = "telepatia", recipients = {"A", "B"}},
      {}, "abc")
    assert(not result.ok and result.reason:match("multicast"), "telepatia 1:1")

    lines = {"1", "2", "3"}
    result = T.sendFrameLines({bearer = "telepatia", name = "Ktos"}, {}, "abc")
    assert(not result.ok and result.reason:match("Za długie na telepatię"),
      "telepatia ma najwyzej dwie linie")

    lines = {}
    resetSends()
    result = T.sendFrameLines(nil, {}, "abc", "telepatia")
    assert(not result.ok and result.status == "nie-wyslano" and
      result.sentLines == 0 and result.totalLines == 0 and
      result.reason == "Brak linii do wysłania" and #S().sends == 0,
      "pusta zbroja jest bledem lokalnym bez wysylki")

    lines = {"x"}
    resetSends()
    assert(T.sendFrameLines(nil, {}, "abc", "telepatia").ok)
    assert(T.sendFrameLines({}, {}, "abc", "telepatia").ok)
    assert(T.sendFrameLines(nil, {}, "abc").ok)
    assert(T.sendFrameLines({}, {}, "abc").ok)
    assert(#S().sends == 4, "brak kontaktu i pol nazw nie blokuja transportu")

    resetSends()
    assert(T.sendFrameLines({bearer = "telepatia", name = "Ktos", genitive = ""},
      {}, "abc").ok)
    assert(T.sendFrameLines({bearer = "telepatia", name = "Ktos", genitive = "Kogos"},
      {}, "abc").ok)
    assert(S().sends[1].cmd == "pomysl do Ktos x" and
      S().sends[2].cmd == "pomysl do Kogos x", "genitive i nazwa zapasowa")

    resetSends()
    assert(T.sendFrameLines({name = "Ktos", dative = ""}, {}, "abc").ok)
    assert(T.sendFrameLines({name = "Ktos", dative = "Komus"}, {}, "abc").ok)
    assert(S().sends[1].cmd == "szepnij Ktos x" and
      S().sends[2].cmd == "szepnij Komus x", "dative i nazwa zapasowa")

    withSend(function() error("brak polaczenia") end, function()
      result = T.sendFrameLines({name = "Ktos"}, {}, "abc")
      assert(not result.ok and result.status == "nie-wyslano" and
        result.sentLines == 0 and result.totalLines == 1 and
        result.reason == "Błąd wysyłki (linia 1/1)",
        "blad linii przerywa wysylke")
    end)
  end)
end

-- T25: pelny wynik transportu 1:1 z norma: sukces, czesc i blad gry.
local function t_send_frame_result_contract()
  local lines = {"a", "b", "c"}
  local fake = {
    armorPayload = function() return lines end,
    whisperCommand = function(who, line)
      return "szepnij " .. tostring(who) .. " " .. line
    end,
    telepathyCommand = function(who, line)
      return "pomysl do " .. tostring(who) .. " " .. line
    end,
  }
  withModule("arkszept.wire", function() return fake end, function()
    local calls = 0
    local ref = {}
    withSend(function() calls = calls + 1 end, function()
      local result = T.sendFrameLines({name = "Ktos"}, {}, "abc", nil, ref)
      assert(result.ok and result.status == "wyslano" and
        result.sentLines == 3 and result.totalLines == 3,
        "pelny transport zwraca status i liczby linii")
      assert(ref.sentLines == 3 and ref.totalLines == 3 and
        ref.transportComplete == true, "sentRef zamyka pelny transport")
    end)

    calls, ref = 0, {}
    withSend(function()
      calls = calls + 1
      if calls == 3 then error("odrzucenie trzeciej linii") end
    end, function()
      local result = T.sendFrameLines({name = "Ktos"}, {}, "abc", nil, ref)
      assert(not result.ok and result.status == "wyslano-czesciowo" and
        result.sentLines == 2 and result.totalLines == 3 and
        result.reason == "Błąd wysyłki (linia 3/3)",
        "wyjatek po dwoch liniach daje wynik czesciowy")
      assert(ref.sentLines == 2 and ref.totalLines == 3 and
        ref.transportComplete == nil, "czesciowy transport nie jest kompletny")
    end)

    calls, ref = 0, {}
    withSend(function()
      calls = calls + 1
      error("odrzucenie pierwszej linii")
    end, function()
      local result = T.sendFrameLines({name = "Ktos"}, {}, "abc", nil, ref)
      assert(not result.ok and result.status == "nie-wyslano" and
        result.sentLines == 0 and result.totalLines == 3 and
        result.reason == "Błąd wysyłki (linia 1/3)",
        "wyjatek pierwszej linii daje blad lokalny z pozycja")
    end)

    calls, ref = 0, {}
    withSend(function()
      calls = calls + 1
      ref.failed = true
    end, function()
      local result = T.sendFrameLines({name = "Ktos"}, {}, "abc", nil, ref)
      assert(not result.ok and result.status == "nie-wyslano" and
        result.sentLines == 0 and result.totalLines == 3 and
        result.reason == "Błąd wysyłki w grze (linia 1/3)",
        "blad gry rozstrzyga biezaca linie bez globalnej ostatniej wysylki")
    end)

    calls, ref = 0, {}
    withSend(function()
      calls = calls + 1
      if calls == 2 then ref.failed = true end
    end, function()
      local result = T.sendFrameLines({name = "Ktos"}, {}, "abc", nil, ref)
      assert(not result.ok and result.status == "wyslano-czesciowo" and
        result.sentLines == 1 and result.totalLines == 3 and
        result.reason == "Błąd wysyłki w grze (linia 2/3)",
        "blad gry po pierwszej linii daje status czesciowy")
    end)

    lines = {"a"}
    ref = {transportComplete = true, sentLines = 99, totalLines = 99}
    withSend(function() end, function()
      local result = T.sendFrameLines({name = "Ktos"}, {}, "abc", nil, ref)
      assert(result.ok and result.status == "wyslano" and
        result.sentLines == 1 and result.totalLines == 1 and
        ref.sentLines == 1 and ref.totalLines == 1 and ref.transportComplete,
        "liczniki sentRef sa resetowane dla nowej operacji")
    end)
  end)
end

-- T26: "/arkszept okno" otwiera okno GUI (spin sesji); brak modulu/spina
-- jest cichy jak "aktualizuj" (bez panelu, bez wyjatku).
local function t_alias_window_dependencies()
  local oldMatches = _G.matches
  local opens = 0
  local function windowWith(loader)
    withModule("arkszept.gui_session", loader, function()
      resetHandlers()
      _G.matches = { [7] = "OKNO" }
      T.onAlias()
    end)
  end
  windowWith(function() error("brak gui_session") end)
  windowWith(function() return false end)
  windowWith(function() return {} end)
  windowWith(function()
    return { ensure = function() return nil end }
  end)
  windowWith(function()
    return {
      ensure = function()
        return { openWindow = function() opens = opens + 1 end }
      end,
    }
  end)
  assert(opens == 1, "openWindow wywolany dokladnie raz z dostepnym spinem")
  _G.matches = oldMatches
end

-- T25: modul bez opcjonalnych API laduje sie bez inicjalizacji.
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

return function()
  t_init()
  t_init_idempotent()
  t_init_cleans_legacy_strays()
  t_init_clean_profile_no_kill_calls()
  t_incoming()
  t_echo()
  t_tele_echo()
  t_tele_remote()
  t_tele_local()
  t_errors()
  t_nomatch()
  t_alias()
  t_send()
  t_dispatch_guards()
  t_alias_update_dependencies()
  t_alias_width_dependencies()
  t_alias_filter_dependencies()
  t_send_conscious_failures()
  t_send_frame_boundaries()
  t_send_frame_result_contract()
  t_alias_window_dependencies()
  t_load_without_optional_api()
  t_teardown()
  t_uninstall_event()
  t_reinit()
  t_commands()
  t_split()
end
