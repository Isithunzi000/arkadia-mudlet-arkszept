-- Testy graniczne natywnego bindingu host.lua.
-- Kazda grupa dziala w izolacji: przywraca globale oraz rejestry modulow,
-- dzieki czemu plik przechodzi osobno i we wspolnym runnerze.

local tests = {}
local function test(name, fn) tests[#tests + 1] = { name = name, fn = fn } end
local function eq(a, b, msg)
  assert(a == b, (msg or "rownosc") .. ": " .. tostring(a) .. " ~= " .. tostring(b))
end
local function yes(v, msg) assert(v, msg or "oczekiwano wartosci prawdziwej") end
local function no(v, msg) assert(not v, msg or "oczekiwano wartosci falszywej") end

local stub = assert(loadfile("tests/lua/mudlet_stub.lua"))()
local HOST_SOURCE = "src/arkszept/host.lua"

local pairsIn = pairs

local function copyTable(source)
  local out = {}
  for k, v in pairsIn(source) do out[k] = v end
  return out
end

local function restoreTable(target, saved)
  for k in pairsIn(target) do target[k] = nil end
  for k, v in pairsIn(saved) do target[k] = v end
end

local function isolated(action)
  local globals = copyTable(_G)
  local loaded = copyTable(package.loaded)
  local preloaded = copyTable(package.preload)
  local special = {}
  for _, name in ipairs({ "table", "mudlet", "lfs", "os", "io" }) do
    if type(_G[name]) == "table" then special[name] = copyTable(_G[name]) end
  end
  local ok, err = pcall(action)
  restoreTable(package.loaded, loaded)
  restoreTable(package.preload, preloaded)
  restoreTable(_G, globals)
  for name, saved in pairs(special) do restoreTable(_G[name], saved) end
  assert(ok, err)
end

local COLORS = {
  accent = "#010203", bg = "#101112", border = "#202122",
  danger = "#303132", ok = "#404142", surface = "#505152",
  surface2 = "#606162", text = "#707172", textDim = "#808182",
}

local function newUi()
  local u = {
    ARKSZEPT_TOKENS = COLORS,
    UI_TEXTS = setmetatable({}, { __index = function(_, key) return key end }),
    IOS_TEXTS = {},
    AVATAR_COLORS = { "#111111", "#222222" },
    AUTOPLAY_TIP_PREFIX = "Automatyczne odtwarzanie: ",
    TTL_LABELS = { [0] = "Wył.", [60] = "1 min", [300] = "5 min" },
    TTL_PRESETS = { 0, 60, 300 },
    MENU_ITEMS = {}, MENU_TOOLTIPS = {}, MENU_CONFIRM_TEXT = {},
    VOICE_BIND_HELP = "bind", VOICE_PTT_LABEL = "PTT",
    SAS_CONFIRM = "potwierdz",
    contacts = {}, status = { text = "" }, calls = {},
    view = { contacts = {}, width = 360, widthMode = "auto" },
  }
  local function record(name, result)
    u[name] = function(...)
      u.calls[#u.calls + 1] = { name = name, args = { ... } }
      return result
    end
  end
  for _, name in ipairs({
    "setPanelAdapter", "setHistoryAdapter", "setStatus", "setFilter",
    "setWidthMode", "switchTo", "toggleMenu", "toggleBearerMenu",
    "openTtlView", "openSettingsView", "openHelp", "openSasView", "onShieldClick",
    "onAction", "onMuteToggle", "onEncryptCheckChange", "setInlineMode",
    "onWindowBlur", "vosProcessFile", "togglePopup", "setVoiceBindCapture",
    "saveVoiceBind", "saveVoicePtt", "saveEnterSends", "markRead",
    "onHistoryEvent", "onComposerInput", "sendText", "onComposerEvent",
    "vosToggleRecording", "vosSetCaption", "sendVosPreview", "cancelVosPreview",
    "closeMenu", "deleteActiveContact", "onBearerPick", "onTtlPresetClick",
    "onVoiceAutoplayChange", "setInlineValues", "discardInlineChanges",
    "onRootKeydown",
  }) do record(name, true) end
  -- MP-04/3: zamknięcie okna przechodzi przez model (host M.close)
  function u.windowCloseOrder(afterBlocked)
    u.calls[#u.calls + 1] = { name = "windowCloseOrder",
      args = { afterBlocked } }
    return true
  end
  function u.closeSettingsView()
    u.calls[#u.calls + 1] = { name = "closeSettingsView", args = {} }
    u.view.settingsOpen = false
    return true
  end
  function u.viewState() return u.view end
  -- MP-05/4: tooltip cooldownu pochodzi z modelu UI (kanoniczny tekst
  -- normy); fixture zwraca rozpoznawalny wzorzec z surowymi milisekundami.
  function u.vosCooldownTip(leftMs)
    u.calls[#u.calls + 1] = { name = "vosCooldownTip", args = { leftMs } }
    return "CDTIP:" .. tostring(leftMs)
  end
  function u.renderShield(c) return c.shieldIcon or "lock-open", c.shieldTip or "tarcza" end
  function u.renderBanner(c) return c.banner end
  function u.contactPreview(c) return c.preview or "" end
  function u.isSessionActive(c) return c.sessionActive == true end
  function u.loadVoiceBind() return u.voiceBind end
  function u.loadVoicePtt() return u.voicePtt end
  function u.loadVoiceAutoplay() return u.voiceAutoplay end
  function u.loadEnterSends() return u.enterSends end
  function u.formatVoiceBind(b) return b and b.label or "" end
  function u.vosReplay(...)
    u.calls[#u.calls + 1] = { name = "vosReplay", args = { ... } }
    return u.replayOk, u.replayErr
  end
  function u.vosPreviewPlay(...)
    u.calls[#u.calls + 1] = { name = "vosPreviewPlay", args = { ... } }
    return u.replayOk, u.replayErr
  end
  function u.voiceBindCapture() return u.captureOn == true end
  function u.modalBlock() return u.modalBlocked == true end
  -- MP-04/4: zoom jako warstwa modelu — mock routuje do adaptera z attach
  function u.setZoomAdapter(a) u.zoomAdapter = a end
  function u.openZoom(entry)
    u.closeZoom()
    if u.zoomAdapter and u.zoomAdapter.open then
      local ok, res = pcall(u.zoomAdapter.open, entry)
      if ok and res ~= false then u.zoomOpenState = true return true end
    end
    return false
  end
  function u.closeZoom()
    if not u.zoomOpenState then return end
    u.zoomOpenState = false
    if u.zoomAdapter and u.zoomAdapter.close then
      pcall(u.zoomAdapter.close)
    end
  end
  function u.zoomOpen() return u.zoomOpenState == true end
  function u.vosPttDown(code)
    u.calls[#u.calls + 1] = { name = "vosPttDown", args = { code } }
    return u.pttStart == true
  end
  function u.vosPttUp(code)
    u.calls[#u.calls + 1] = { name = "vosPttUp", args = { code } }
    return true
  end
  function u.guardActive() return u.guardActiveValue == true end
  function u.guardAction() return u.guardActionValue end
  function u.guardDirtyForm(action)
    u.leaveForm = action
    return u.guardDirtyResult == true
  end
  function u.removeInlineGuard()
    u.calls[#u.calls + 1] = { name = "removeInlineGuard", args = {} }
    u.guardActiveValue = false
    return true
  end
  function u.cancelInline()
    u.calls[#u.calls + 1] = { name = "cancelInline", args = {} }
    u.view.inlineMode = nil
    return true
  end
  function u.submitAddForm(...)
    u.calls[#u.calls + 1] = { name = "submitAddForm", args = { ... } }
    return u.addOk, u.addErr
  end
  function u.submitEditForm(...)
    u.calls[#u.calls + 1] = { name = "submitEditForm", args = { ... } }
    return u.editOk, u.editErr
  end
  function u.closeTtlView()
    u.calls[#u.calls + 1] = { name = "closeTtlView", args = {} }
    u.view.ttlMenuOpen = false
  end
  function u.closeHelp()
    u.calls[#u.calls + 1] = { name = "closeHelp", args = {} }
    u.view.helpOpen = false
  end
  function u.closeSasView()
    u.calls[#u.calls + 1] = { name = "closeSasView", args = {} }
    u.view.sasViewOpen = false
  end
  function u.iosSetCaption(...)
    u.calls[#u.calls + 1] = { name = "iosSetCaption", args = { ... } }
    return u.captionOk, u.captionErr
  end
  return u
end

local function loadHost(u, logic)
  package.loaded["arkszept.ui"] = nil
  package.loaded["arkszept.host"] = nil
  package.loaded["arkszept.logic"] = nil
  package.loaded["arkszept.transport"] = nil
  package.loaded["arkszept.ios_preview"] = nil
  package.preload["arkszept.ui"] = function() return u end
  package.preload["arkszept.logic"] = function()
    return logic or { loadTtlSec = function() return nil end }
  end
  package.preload["arkszept.transport"] = function() return {} end
  package.preload["arkszept.ios_preview"] = function()
    return { IOS_TEXTS = u.IOS_TEXTS }
  end
  local host = assert(loadfile(HOST_SOURCE))()
  no(host._error, "host nie moze zwrocic bledu z poprawnym UI")
  return host
end

local function newHost(options)
  options = options or {}
  stub.install()
  _G.arkszept = { crypto = {} }
  local u = options.ui or newUi()
  local host = loadHost(u, options.logic)
  if options.attach ~= false then eq(host.attach(), true, "attach") end
  return host, u
end

local function openedHost(options)
  local host, u = newHost(options)
  host.open()
  yes(host.isOpen(), "panel otwarty")
  return host, u
end

local function called(u, name)
  local out = {}
  for _, call in ipairs(u.calls) do
    if call.name == name then out[#out + 1] = call end
  end
  return out
end

test("brak UI zwraca sentinel, a brak tekstow podgladu ma fallback", function()
  isolated(function()
    stub.install()
    package.loaded["arkszept.ui"] = nil
    package.preload["arkszept.ui"] = function() error("brak modulu UI") end
    local host = assert(loadfile(HOST_SOURCE))()
    eq(host._error, "arkszept.host: brak arkszept.ui")

    local u = newUi()
    package.loaded["arkszept.ui"] = nil
    package.preload["arkszept.ui"] = function() return u end
    package.preload["arkszept.ios_preview"] = function() error("brak tekstow") end
    package.loaded["arkszept.ios_preview"] = nil
    host = assert(loadfile(HOST_SOURCE))()
    eq(host._glyph("nieznana"), "?")
    eq(host._glyph("image"), "🖼")
  end)
end)

test("preferencje czytaja pusty i zachowany stan oraz odzyskuja po bledzie", function()
  isolated(function()
    local host = newHost()
    local home = stub.state().config.home
    os.execute('rm -rf "' .. home .. '"')
    eq(loadPrefs("brak"), nil, "brak pliku preferencji")
    eq(savePrefs("liczba", 7), true, "zapis preferencji")
    eq(loadPrefs("liczba"), 7, "odczyt zapisanej preferencji")

    local oldLoad = table.load
    table.load = function() error("uszkodzony plik") end
    eq(loadPrefs("liczba"), nil, "bledny odczyt daje pusta tabele")
    table.load = oldLoad

    local oldSave, oldMkdir = table.save, lfs.mkdir
    lfs.mkdir = function() error("katalog niedostepny") end
    table.save = function() error("zapis niedostepny") end
    eq(savePrefs("inna", 1), false, "dwa bledy zapisu sa sygnalizowane")
    table.save, lfs.mkdir = oldSave, oldMkdir

    local originalLoad = function() return "obcy" end
    local originalSave = function() return "zachowane" end
    _G.loadPrefs, _G.savePrefs = originalLoad, originalSave
    local second = loadHost(newUi())
    eq(second.attach(), true, "drugi attach")
    eq(_G.loadPrefs, originalLoad, "istniejacy loadPrefs nie jest nadpisywany")
    eq(_G.savePrefs, originalSave, "istniejacy savePrefs nie jest nadpisywany")

    _G.loadPrefs, _G.savePrefs = nil, nil
    _G.getMudletHomeDir = nil
    local third = loadHost(newUi())
    eq(third.attach(), true, "attach bez API katalogu domowego")
    eq(loadPrefs("brak"), nil, "katalog biezacy jako fallback odczytu")
  end)
end)

test("detekcja ikon obsluguje katalog glowny, stary, brak pliku i cache", function()
  isolated(function()
    local host = newHost({ attach = false })
    local originalOpen = io.open
    local existing, opened = {}, {}
    io.open = function(path)
      opened[#opened + 1] = path
      if not existing[path] then return nil end
      return { close = function() return true end }
    end

    local home = stub.state().config.home
    local primary = home .. "/arkadia_mudlet_arkszept/icons/"
    local legacy = home .. "/icons/"
    existing[primary .. "dots-dim-16.png"] = true
    existing[primary .. "image-dim-16.png"] = true
    existing[primary .. "lock-open-accent-24.png"] = true
    eq(host._iconPath("image"), primary .. "image-dim-16.png")
    eq(host._iconPath("lock-open", "accent", 24),
      primary .. "lock-open-accent-24.png")
    local reads = #opened
    eq(host._iconPath("image"), primary .. "image-dim-16.png")
    eq(#opened, reads + 1, "katalog jest keszowany, plik ikony nadal sprawdzany")

    host._resetIconCache()
    existing = { [legacy .. "dots-dim-16.png"] = true,
      [legacy .. "gear-dim-16.png"] = true }
    eq(host._iconPath("gear"), legacy .. "gear-dim-16.png")

    host._resetIconCache()
    existing = { [primary .. "dots-dim-16.png"] = true }
    eq(host._iconPath("brak"), nil, "brak konkretnego pliku ikony")

    host._resetIconCache()
    existing = {}
    eq(host._iconPath("image"), nil, "brak katalogu ikon")
    reads = #opened
    eq(host._iconPath("gear"), nil)
    eq(#opened, reads, "negatywny wynik detekcji tez jest keszowany")
    io.open = originalOpen
  end)
end)

test("rozmiar okna ma domyslne wartosci, clampy i trzy tryby layoutu", function()
  isolated(function()
    -- MP-09 F2/#5: domyslny rozmiar zgodny z norma W29 360x560 (dawniej
    -- proporcjonalny 45%/60% ucinal pasek statusu). Degenerate odczyt ma
    -- fallback 1000x700; przy vh=h clamp y schodzi do 0.
    local cases = {
      { size = nil, w = 360, h = 560, x = 320, y = 40 },
      -- MP-06/4 G-J: degenerate odczyt 0 ma fallback 1000x700 (viewportSize
      -- jak w normie), a clamp W29 nie dopuszcza ujemnych wspolrzednych
      { size = { 0, 800 }, w = 360, h = 560, x = 320, y = 40 },
      { size = { "zle", 800 }, w = 360, h = 560, x = 320, y = 40 },
      { size = { 600, 400 }, w = 360, h = 400, x = 120, y = 0 },
      { size = { 1600, 1000 }, w = 360, h = 560, x = 620, y = 40 },
    }
    for _, case in ipairs(cases) do
      local host = newHost()
      if case.size then
        _G.getMainWindowSize = function() return case.size[1], case.size[2] end
      else
        _G.getMainWindowSize = nil
      end
      host.open()
      local win = stub.state().widgets.byName.arkszeptPanel
      eq(win.w, case.w, "szerokosc okna")
      eq(win.h, case.h, "wysokosc okna")
      eq(win.x, case.x, "wycentrowanie okna")
      eq(win.y, case.y, "pionowa pozycja okna")
    end

    local host = newHost()
    host.open()
    _G.loadPrefs = function() return "waska" end
    eq(host._layoutMode(), "single")
    _G.loadPrefs = function() return "szeroka" end
    eq(host._layoutMode(), "two")
    _G.loadPrefs = function() return "nieznany" end
    eq(host._layoutMode(), "single", "auto dla waskiego okna")
    host.close()
    no(host.isOpen(), "zamkniecie panelu")
  end)
end)

test("pasek gorny kieruje ustawienia, TTL, tarcze, nosnik i powrot", function()
  isolated(function()
    local logic = { ttl = 60 }
    function logic.loadTtlSec() return logic.ttl end
    local host, u = openedHost({ logic = logic })
    local c = { name = "Alfa", bearer = "telepatia", encryptOut = true,
      history = {}, machine = { state = "sparowany" } }
    local other = { name = "Beta", unseenCount = 2 }
    u.activeContact, u.contacts = c, { c, other }
    u.view.contacts = u.contacts
    host.repaint()
    yes(stub.state().widgets.byName["arkszeptPanel/top/backbadge"], "badge innych rozmow")
    yes(stub.click("arkszeptPanel/top/gear"))
    eq(#called(u, "openSettingsView"), 1)
    u.view.settingsOpen = true
    yes(stub.click("arkszeptPanel/top/gear"))
    eq(#called(u, "closeSettingsView"), 1)
    yes(stub.click("arkszeptPanel/top/ttl"))
    eq(#called(u, "openTtlView"), 1)
    yes(stub.click("arkszeptPanel/top/shield"))
    eq(#called(u, "onShieldClick"), 1)
    yes(stub.click("arkszeptPanel/top/bearer"))
    eq(#called(u, "toggleBearerMenu"), 1)
    yes(stub.click("arkszeptPanel/top/back"))
    eq(u.activeContact, nil, "powrot czysci aktywny kontakt")

    u.activeContact = c
    c.encryptOut, logic.ttl = false, 60
    host.repaint()
    eq(stub.state().widgets.byName["arkszeptPanel/top/ttl"].visible, false,
      "chip TTL jest chowany dla jawnej rozmowy")
    c.encryptOut, logic.ttl = true, 999
    host.repaint()
    yes(stub.click("arkszeptPanel/top/back"), "powrot bez chipu TTL")
  end)
end)

test("banery mapuja wszystkie akcje i wariant jedno/dwuprzyciskowy", function()
  isolated(function()
    local host, u = openedHost()
    local c = { name = "Alfa", history = {} }
    u.activeContact, u.contacts = c, { c }
    local kinds = {
      { kind = "offer", action = "Akceptuj", action2 = "Odrzuc",
        actionTooltip = "tak", action2Tooltip = "nie", expected = "accept" },
      { kind = "own-offer", action = "Anuluj", expected = "cancel-offer" },
      { kind = "sas", action = "Sprawdz", expected = nil },
      { kind = "unpaired", action = "Sparuj", expected = "pair" },
      { kind = "desync", action = "Resetuj", expected = "reset-notify" },
      { kind = "crossed", action2 = "Pomocnicza", expected = nil },
      { kind = "offer", expected = nil },
    }
    for _, case in ipairs(kinds) do
      c.banner = { kind = case.kind, text = "Baner", title = "Tytul",
        action = case.action, action2 = case.action2,
        actionTooltip = case.actionTooltip, action2Tooltip = case.action2Tooltip }
      host.repaint()
      if case.action then
        yes(stub.click("arkszeptPanel/ban/action"), "akcja " .. case.kind)
        if case.expected then
          local calls = called(u, "onAction")
          eq(calls[#calls].args[2], case.expected, "mapowanie akcji")
        end
      end
      if case.kind == "offer" and case.action2 then
        yes(stub.click("arkszeptPanel/ban/reject"))
        local calls = called(u, "onAction")
        eq(calls[#calls].args[2], "reject")
      end
    end
    eq(#called(u, "openSasView"), 1, "baner SAS otwiera widok")
  end)
end)

test("lista obsluguje filtr, kontakty, szyfrowanie, wyciszenie i stopke", function()
  isolated(function()
    local logic = { ttl = 60 }
    function logic.loadTtlSec() return logic.ttl end
    local host, u = openedHost({ logic = logic })
    local paired = { name = "Alfa", machine = { state = "sparowany",
        session = { active = true } },
      bearer = "telepatia", voiceMuted = false, unseenCount = 3, preview = "wpis" }
    local plain = { name = "Beta", machine = { state = "sparowany",
        session = { active = true } },
      bearer = "szept", encryptOut = false, voiceMuted = true }
    local unpaired = { name = "Cel", machine = { state = "brak" } }
    u.contacts = { paired, plain, unpaired }
    host.repaint()
    yes(stub.click("arkszeptPanel/list/1/name"))
    eq(called(u, "switchTo")[1].args[1], "Alfa")
    yes(stub.click("arkszeptPanel/list/1/mute"))
    eq(called(u, "onMuteToggle")[1].args[1], "Alfa")
    yes(stub.click("arkszeptPanel/list/2/plain"))
    eq(called(u, "onEncryptCheckChange")[1].args[2], true)
    yes(stub.click("arkszeptPanel/list/3/sparuj"))
    eq(called(u, "switchTo")[#called(u, "switchTo")].args[2], true)

    host.setFilter("zzz")
    eq(host.getFilter(), "zzz")
    yes(stub.state().widgets.byName["arkszeptPanel/list/empty"], "pusty wynik filtra")
    yes(stub.click("arkszeptPanel/list/filterx"))
    eq(host.getFilter(), "", "czyszczenie filtra")
    host.setFilter("beta")
    host.repaint()
    yes(stub.click("arkszeptPanel/list/1/name"), "filtrowany kontakt zachowuje akcje")
    host.setFilter("")
    yes(stub.click("arkszeptPanel/list/add"))
    eq(called(u, "setInlineMode")[1].args[1], "add")
    yes(stub.click("arkszeptPanel/list/gear"))
    eq(#called(u, "openSettingsView"), 1)
    u.view.settingsOpen = true
    yes(stub.click("arkszeptPanel/list/gear"))
    eq(#called(u, "closeSettingsView"), 1)
  end)
end)

local function richLogic()
  return {
    nowMs = function() return 100000 end,
    sessionActive = function(session) return session and session.active == true end,
    epochOf = function() return 77 end,
    canReact = function() return true end,
    pairTooltip = function() return "Sparuj bezpiecznie" end,
    imageLabelText = function(w, h, caption)
      return tostring(w) .. "x" .. tostring(h) .. " " .. tostring(caption or "")
    end,
    voiceLabelText = function(ms, caption)
      return tostring(ms) .. " ms " .. tostring(caption or "")
    end,
  }
end

local function installModule(name, value)
  package.loaded[name] = nil
  package.preload[name] = type(value) == "function" and value or function() return value end
end

test("historia renderuje potwierdzenia, typy wpisow, reakcje i multicast", function()
  isolated(function()
    local source = assert(io.open(HOST_SOURCE, "rb")):read("*a")
    yes(string.find(source, 'l.status == "wyslano"', 1, true),
      "natywny agregat rozpoznaje wynik wyslano")
    yes(string.find(source, "✓ wysłano: ", 1, true),
      "natywny agregat opisuje transport, nie odbior przez rozmowce")
    yes(string.find(source, "— wysłano żądanie usunięcia", 1, true),
      "natywna noga DELETE opisuje wyslane zadanie")
    no(string.find(source, "dostarczono: ", 1, true),
      "natywny agregat nie uzywa starego dostarczono")
    local logic = richLogic()
    local host, u = openedHost({ logic = logic })
    installModule("arkszept.wire", { REACTION_EMOJIS = { "👍", "❤" } })
    local c = { name = "Alfa", bearer = "szept", encryptOut = true,
      machine = { state = "sparowany", session = { active = true } }, history = {} }
    u.activeContact, u.contacts = c, { c }

    local confirmed = { dir = "out", text = "do usuniecia", counter = 4,
      epoch = 77, recipients = { { name = "Beta", status = "wyslano" } } }
    c.history = { confirmed }
    u.view.delConfirmEntry = confirmed
    host.repaint()
    yes(stub.clickLink("arkszeptPanel/hist/console", "Usuń u siebie"))
    yes(stub.clickLink("arkszeptPanel/hist/console", "Usuń u wszystkich"))
    yes(stub.clickLink("arkszeptPanel/hist/console", "Anuluj"))
    eq(called(u, "onHistoryEvent")[1].args[2], "del-local")
    eq(called(u, "onHistoryEvent")[2].args[2], "del-all")
    eq(called(u, "onHistoryEvent")[3].args[2], "del-cancel")

    local remote = { dir = "out", text = "zdalne", counter = 5, epoch = 77 }
    c.history, u.view.delConfirmEntry = { remote }, remote
    host.repaint()
    yes(stub.clickLink("arkszeptPanel/hist/console", "Usuń u obu stron"))
    eq(called(u, "onHistoryEvent")[#called(u, "onHistoryEvent")].args[2], "del-remote")
    c.encryptOut = false
    host.repaint()
    no(stub.clickLink("arkszeptPanel/hist/console", "Usuń u obu stron"),
      "brak zdalnego usuwania dla jawnego wpisu")
    c.encryptOut = true

    local hidden = { dir = "in", ttlSec = 60, text = "tajne" }
    c.history, u.view.delConfirmEntry = { hidden }, nil
    host.repaint()
    yes(stub.clickLink("arkszeptPanel/hist/console", "Znikająca wiadomość"))
    eq(called(u, "onHistoryEvent")[#called(u, "onHistoryEvent")].args[2], "msg-reveal")

    local image = { dir = "out", bearer = "telepatia", expiresAt = 1061000,
      counter = 8, image = { width = 20, height = 10, caption = "obraz" },
      voice = {}, reactions = { { emoji = 0, from = "Alfa" } } }
    local system = { dir = "info", kind = "system", text = nil }
    local success = { dir = "info", kind = "success", text = "ok" }
    local failure = { dir = "info", kind = "error", text = "blad" }
    local info = { dir = "info", kind = "info", text = "info" }
    local multicast = { dir = "out", text = "grupowa", mcExpanded = true,
      recipients = {
        { name = "Beta", status = "wyslano", plain = true,
          reactions = { { emoji = 1, from = "Beta" } } },
        { name = "Cel", status = "pending", deleted = true },
        { name = "Dag", status = "nie-wyslano", reason = "odrzucono" },
      } }
    c.history = { image, system, success, failure, info, multicast }
    u.view.reactPickerFor = image
    u.replayOk = false
    u.replayErr = { message = "nie mozna odtworzyc" }
    host.repaint()
    yes(stub.clickLink("arkszeptPanel/hist/console", "Pokaż podgląd") == false,
      "szukanie odbywa sie po tresci linku, nie podpowiedzi")
    yes(stub.clickLink("arkszeptPanel/hist/console", "🖼"))
    yes(stub.clickLink("arkszeptPanel/hist/console", "×"))
    yes(stub.clickLink("arkszeptPanel/hist/console", "☺"))
    yes(stub.clickLink("arkszeptPanel/hist/console", "Odtwórz ponownie"))
    yes(stub.clickLink("arkszeptPanel/hist/console", "👍"))
    yes(stub.clickLink("arkszeptPanel/hist/console", "zwiń"))
    eq(called(u, "vosReplay")[1].args[2], image)
    eq(called(u, "onHistoryEvent")[#called(u, "onHistoryEvent")].args[2], "mc-toggle")

    multicast.mcExpanded = false
    u.view.reactPickerFor = nil
    host.repaint()
    yes(stub.clickLink("arkszeptPanel/hist/console", "rozwiń"))
  end)
end)

test("historia zachowuje przewijanie, onboarding i limit dwustu wpisow", function()
  isolated(function()
    local host, u = openedHost({ logic = richLogic() })
    local c = { name = "Alfa", history = {}, unseenCount = 2,
      machine = { state = "niesparowany" } }
    u.activeContact = c
    local initial = host.historyViewState()
    eq(initial.scrollTop, 0)
    eq(initial.newBelow, true, "brak metryk z nieprzeczytanymi")
    host.repaint()
    yes(stub.clickLink("arkszeptPanel/hist/console", "Sparuj"))
    eq(called(u, "onAction")[1].args[2], "pair")

    local scrollCalls = {}
    _G.getScroll = function() return 2 end
    _G.getLineCount = function() return 10 end
    _G.getRowCount = function() return 5 end
    _G.scrollTo = function(...) scrollCalls[#scrollCalls + 1] = { ... } end
    _G.enableScrollBar = function() return true end
    local metrics = host.historyViewState()
    eq(metrics.maxScrollTop, 5)
    eq(metrics.atBottom, false)
    eq(metrics.newBelow, true)
    host.repaint()
    eq(c.scrollTop, 2, "pozycja przed przemalowaniem")
    eq(scrollCalls[#scrollCalls][2], 2, "przywrocenie pozycji")
    _G.getScroll = function() return 5 end
    host.repaint()
    eq(#scrollCalls[#scrollCalls], 1, "dol historii przewija bez jawnej pozycji")
    eq(c.scrollTop, -1, "dol historii jest zapamietywany jako -1")
    _G.getLineCount = function() error("brak liczby linii") end
    eq(host.historyViewState().lineCount, 0, "bledne API daje metryki puste")
    _G.getLineCount = function() return "zle" end
    eq(host.historyViewState().rowCount, 0, "nienumeryczne API daje metryki puste")

    for i = 1, 201 do c.history[i] = { dir = "in", text = tostring(i) } end
    _G.getLineCount = function() return 10 end
    host.repaint()
    yes(stub.clickLink("arkszeptPanel/hist/console", "Wczytaj starsze"))
    eq(#stub.linksOf("arkszeptPanel/hist/console"), 201,
      "po rozwinieciu widoczne sa wszystkie wpisy i ich akcje")
  end)
end)

test("historia sciaga widok z ducha linii poza koncem bufora", function()
  isolated(function()
    local host, u = openedHost({ logic = richLogic() })
    local c = { name = "Alfa", history = {},
      machine = { state = "sparowany" } }
    for i = 1, 10 do c.history[i] = { dir = "in", text = tostring(i) } end
    u.activeContact = c
    -- duch linii: pozycja widoku (8) wykracza poza maxTop = 10 - 5 = 5;
    -- minikonsole przyklejona do scrollu nie domyka sie po skroceniu
    -- bufora (clearWindow podczas odsuniecia od dolu) i kazde czytanie
    -- metryk klama (pozytywny prog dolna, przekroczony zakres).
    local pos = 8
    _G.getScroll = function() return pos end
    _G.getLineCount = function() return 10 end
    _G.getRowCount = function() return 5 end
    local downCalls = {}
    _G.scrollDown = function(name, n)
      downCalls[#downCalls + 1] = { name = name, n = n }
      pos = math.max(0, pos - n)
    end
    _G.scrollTo = function(...) end
    _G.enableScrollBar = function() return true end
    host.repaint()
    eq(downCalls[1] and downCalls[1].n, 3,
      "widok sciagniety o nadmiar ponad koniec bufora")
    eq(pos, 5, "pozycja domknieta do ostatniej legalnej")
    eq(c.scrollTop, -1, "domkniecie do konca kotwiczy pozycje")
    local metrics = host.historyViewState()
    eq(metrics.scrollTop, 5)
    eq(metrics.atBottom, true)
    -- brak scrollDown: duch bez sciagniecia (skrocenie drugiego and);
    -- pozycja zostaje, a skoro nadal wykracza, dol jest liczony falszywie
    _G.scrollDown = nil
    pos = 8
    host.repaint()
    eq(pos, 8, "bez scrollDown pozycja zostaje")
    eq(c.scrollTop, -1, "wykraczajaca pozycja dalej liczy sie jako dol")
  end)
end)

test("historia kotwiczy widok na dole przed czyszczeniem bufora", function()
  isolated(function()
    local host, u = openedHost({ logic = richLogic() })
    local c = { name = "Alfa", history = {},
      machine = { state = "sparowany" } }
    for i = 1, 10 do c.history[i] = { dir = "in", text = tostring(i) } end
    u.activeContact = c
    local CONS = "arkszeptPanel/hist/console"
    local order = {}
    local origClear = _G.clearWindow
    _G.clearWindow = function(name)
      order[#order + 1] = "clear:" .. tostring(name)
      return origClear(name)
    end
    _G.scrollTo = function(name)
      order[#order + 1] = "scrollTo:" .. tostring(name)
    end
    _G.getScroll = function() return 3 end
    _G.getLineCount = function() return 10 end
    _G.getRowCount = function() return 5 end
    _G.enableScrollBar = function() return true end
    host.repaint()
    -- duch linii powstaje, gdy clearWindow wykonuje sie przy widoku
    -- odsunietym od dolu; kotwiczenie na dole przed czyszczeniem czyni
    -- czyszczenie wiernym, a pozycje odtwarza restoreHistoryScroll.
    local clearPos
    for i, entry in ipairs(order) do
      if entry == "clear:" .. CONS then
        clearPos = i
        break
      end
    end
    yes(clearPos, "bufor historii czyszczony podczas malowania")
    if clearPos then
      eq(order[clearPos - 1], "scrollTo:" .. CONS,
        "kotwiczenie na dole bezposrednio przed czyszczeniem bufora")
    end
  end)
end)

test("podglad obrazu tworzy kopie, sygnalizuje blad i usuwa pliki", function()
  isolated(function()
    local host = newHost()
    host.previewImage(nil)
    host.previewImage({})
    host.previewImage({ image = {} })

    local storage = { removals = 0, previewPath = nil }
    function storage.saveImagePreview(kind, path)
      storage.lastKind, storage.lastPath = kind, path
      return storage.previewPath
    end
    function storage.removeImageFiles(entry)
      storage.removals = storage.removals + 1
      storage.lastRemoved = entry.path
      return true
    end
    installModule("arkszept.storage", storage)
    host.previewImage({ image = { path = "/tmp/a.png" } })
    eq(stub.state().widgets.byName["arkszeptPanel/imgprev/preview"], nil,
      "brak kopii kanonicznej przerywa podglad")

    storage.previewPath = "/tmp/overlay.png"
    local image = { image = { path = "/tmp/a.png", width = 20, height = 10 } }
    host.previewImage(image)
    eq(storage.lastKind, "overlay")
    eq(stub.state().config.sizeHint, nil)
    yes(stub.click("arkszeptPanel/imgprev/preview"))
    eq(storage.removals, 1, "zamkniecie usuwa kopie")
    eq(storage.lastRemoved, "/tmp/overlay.png")

    stub.state().config.sizeHint = { 20, 10 }
    host.previewImage(image)
    eq(stub.state().config.bgResult, true)
    stub.state().config.sizeHint = { 21, 10 }
    host.previewImage(image)
    local echoes = stub.echoesOf("arkszeptPanel/imgprev/preview")
    eq(echoes[#echoes], " Podgląd niedostępny — plik: /tmp/overlay.png")
    stub.state().config.bgResult = false
    host.previewImage(image)
    host.closeImagePreview()
    yes(storage.removals >= 4, "kolejne podglady zamykaja poprzednie kopie")

    package.loaded["arkszept.storage"] = nil
    package.preload["arkszept.storage"] = function() error("brak storage") end
    host.previewImage(image)
    host.closeImagePreview()
  end)
end)

test("kompozer obsluguje przyciski, Enter i bramke emoji", function()
  isolated(function()
    local host, u = openedHost()
    local c = { name = "Alfa", bearer = "szept", history = {}, encryptOut = true,
      machine = { state = "sparowany", session = { active = function() return true end } } }
    u.activeContact, u.contacts = c, { c }
    u.enterSends = false
    host.repaint()
    yes(stub.click("arkszeptPanel/comp/do"))
    yes(stub.click("arkszeptPanel/comp/enc"))
    yes(stub.click("arkszeptPanel/comp/enter"))
    yes(stub.click("arkszeptPanel/comp/img"))
    yes(stub.click("arkszeptPanel/comp/emoji"))
    eq(called(u, "onComposerEvent")[1].args[1], "do-toggle")
    eq(called(u, "onComposerEvent")[2].args[1], "img-pick")
    eq(called(u, "onComposerEvent")[3].args[1], "emoji-toggle")

    yes(stub.pressCmdLine("arkszeptPanel/composer/input", "zostaje"))
    eq(#called(u, "sendText"), 0, "Enter bez zgody nie wysyla")
    u.enterSends = true
    yes(stub.pressCmdLine("arkszeptPanel/composer/input", "wyslij"))
    eq(#called(u, "sendText"), 1)
    eq(_G.composerText, "wyslij")
    _G.getCmdLine = function() return "z pola" end
    yes(stub.click("arkszeptPanel/comp/send"))
    eq(_G.composerText, "z pola")
    _G.getCmdLine = function() error("brak odczytu") end
    yes(stub.click("arkszeptPanel/comp/send"))
    eq(_G.composerText, "", "bledny odczyt pola daje pusty tekst")

    local events = #called(u, "onComposerEvent")
    c.machine.session.active = function() return false end
    host.repaint()
    yes(stub.click("arkszeptPanel/comp/emoji"))
    eq(#called(u, "onComposerEvent"), events, "emoji zablokowane bez aktywnej sesji")
    c.machine.session.active = true
    host.repaint()
    yes(stub.click("arkszeptPanel/comp/emoji"))
    eq(#called(u, "onComposerEvent"), events + 1, "emoji z aktywna sesja boolean")
    c.encryptOut = false
    host.repaint()
    yes(stub.click("arkszeptPanel/comp/emoji"))
    eq(#called(u, "onComposerEvent"), events + 1, "emoji zablokowane bez szyfrowania")

    local tele = { name = "Tele", bearer = "telepatia", history = {}, machine = {} }
    u.activeContact = tele
    host.repaint()
    yes(stub.click("arkszeptPanel/comp/send"), "telepatia nadal ma kompozer")
  end)
end)

test("VoS obsluguje mikrofon, dialog pliku, podglad i timery", function()
  isolated(function()
    local host, u = openedHost({ logic = richLogic() })
    local c = { name = "Alfa", bearer = "szept", history = {}, machine = {} }
    u.activeContact = c
    u.view.vosRecording = true
    host.repaint()
    yes(stub.click("arkszeptPanel/comp/mic"))
    eq(#called(u, "vosToggleRecording"), 1)
    local timerCount = #stub.state().widgets.timers
    host.repaint()
    eq(#stub.state().widgets.timers, timerCount, "timer VoS nie jest duplikowany")
    stub.runTimers()
    yes(#stub.state().widgets.timers > 0, "aktywne nagrywanie planuje kolejny odczyt")
    host.close()
    stub.runTimers()
    host.open()

    u.view.vosRecording = false
    u.view.vosCooldownLeft = 2000
    host.repaint()
    yes(stub.click("arkszeptPanel/comp/audio"))
    eq(called(u, "vosProcessFile")[1].args[1], nil, "cooldown nie otwiera dialogu")
    u.view.vosCooldownLeft = 0
    _G.invokeFileDialog = nil
    host.repaint()
    yes(stub.click("arkszeptPanel/comp/audio"))
    eq(called(u, "setStatus")[#called(u, "setStatus")].args[1],
      "Wybór pliku audio nie jest dostępny")
    _G.invokeFileDialog = function() return "/tmp/glos.wav" end
    yes(stub.click("arkszeptPanel/comp/audio"))
    eq(called(u, "vosProcessFile")[#called(u, "vosProcessFile")].args[1], "/tmp/glos.wav")
    _G.invokeFileDialog = function() return "" end
    local files = #called(u, "vosProcessFile")
    yes(stub.click("arkszeptPanel/comp/audio"))
    eq(#called(u, "vosProcessFile"), files, "pusta sciezka jest pomijana")

    u.view.vosPreview = { durationMs = 1250, caption = "opis",
      sourceName = "glos.wav", dietPath = "/tmp/glos.diet" }
    host.repaint()
    yes(stub.pressCmdLine("arkszeptPanel/vos/caption", "nowy opis"))
    eq(called(u, "vosSetCaption")[1].args[1], "nowy opis")
    u.vosSetCaption = function() return false, { message = "zly opis" } end
    yes(stub.pressCmdLine("arkszeptPanel/vos/caption", nil))
    eq(called(u, "setStatus")[#called(u, "setStatus")].args[1], "zly opis")
    u.replayOk, u.replayErr = false, "blad odtwarzania"
    yes(stub.click("arkszeptPanel/vos/play"))
    eq(called(u, "vosPreviewPlay")[1].args[1], 6)
    eq(called(u, "setStatus")[#called(u, "setStatus")].args[1], "blad odtwarzania")
    yes(stub.click("arkszeptPanel/vos/send"))
    yes(stub.click("arkszeptPanel/vos/cancel"))
    eq(#called(u, "sendVosPreview"), 1)
    eq(#called(u, "cancelVosPreview"), 1)

    _G.appendCmdLine = nil
    u.view.vosPreview = { durationMs = 10, caption = "" }
    host.repaint()
    u.view.vosPreview = nil
    u.view.vosPreparing = true
    host.repaint()
    host.teardown()
    stub.runTimers()
    no(host.isAttached(), "teardown odpina hosta z aktywnym timerem")
  end)
end)

test("menu wykonuje wszystkie akcje oraz potwierdzenia Tak i Nie", function()
  isolated(function()
    local logic = richLogic()
    logic.wipes = 0
    function logic.doWipeHistory() logic.wipes = logic.wipes + 1 end
    local host, u = openedHost({ logic = logic })
    local c = { name = "Alfa", history = {}, encryptOut = false, machine = {} }
    u.activeContact, u.contacts = c, { c }
    u.view.menuOpen = true
    u.MENU_CONFIRM_TEXT = "Potwierdz akcje"
    u.MENU_TOOLTIPS = { wipe = "Usun historie", help = "Pomoc" }
    -- MP-09 F4 (#10): menu rozmowy 1:1 z dg U2/UI-v3 — syntetyczny
    -- zestaw ograniczony do akcji normowych (pair/reset-notify/ttl/
    -- bearer/add jada banerem, ikona kompozera, chip i stopka)
    local actions = { "settings", "sas", "wipe", "unpair",
      "edit", "delete-contact", "help" }
    u.MENU_ITEMS = {}
    for _, action in ipairs(actions) do
      u.MENU_ITEMS[#u.MENU_ITEMS + 1] = { action = action, label = action,
        confirm = action == "wipe" or action == "delete-contact" }
    end
    host.repaint()
    yes(stub.click("arkszeptPanel/menu/wipe"))
    yes(stub.state().widgets.byName["arkszeptPanel/menu/confirm"].visible)
    yes(stub.click("arkszeptPanel/menu/no"))
    eq(logic.wipes, 0, "odmowa nie wykonuje akcji")
    yes(stub.click("arkszeptPanel/menu/wipe"))
    yes(stub.click("arkszeptPanel/menu/yes"))
    eq(logic.wipes, 1, "potwierdzenie wipe")

    for _, action in ipairs({ "settings", "sas", "unpair",
      "edit", "help" }) do
      yes(stub.click("arkszeptPanel/menu/" .. action), action)
    end
    yes(stub.click("arkszeptPanel/menu/delete-contact"))
    yes(stub.click("arkszeptPanel/menu/yes"))
    eq(#called(u, "deleteActiveContact"), 1)

    u.activeContact = nil
    u.view.menuOpen = true
    host.repaint()
    yes(stub.click("arkszeptPanel/menu/wipe"))
    yes(stub.click("arkszeptPanel/menu/yes"))
    eq(logic.wipes, 1, "potwierdzenie bez kontaktu nie wykonuje akcji")
    eq(called(u, "openSettingsView")[1].name, "openSettingsView")
    eq(called(u, "onAction")[1].args[2], "unpair")
    eq(#called(u, "openSasView"), 1)
    eq(#called(u, "openHelp"), 1)
  end)
end)

test("nosnik i TTL maja dzialajace wyboru oraz powroty", function()
  isolated(function()
    local logic = richLogic()
    logic.currentTtl = nil
    function logic.loadTtlSec() return logic.currentTtl end
    local host, u = openedHost({ logic = logic })
    local c = { name = "Alfa", bearer = "szept", history = {}, machine = {} }
    u.activeContact = c
    u.view.bearerMenuOpen = true
    host.repaint()
    yes(stub.click("arkszeptPanel/bearer/telepatia"))
    yes(stub.click("arkszeptPanel/bearer/szept"))
    eq(called(u, "onBearerPick")[1].args[1], "telepatia")
    eq(called(u, "onBearerPick")[2].args[1], "szept")
    u.view.bearerMenuOpen = false

    u.view.ttlMenuOpen = true
    host.repaint()
    for _, preset in ipairs({ 0, 60, 300 }) do
      yes(stub.click("arkszeptPanel/ttl/" .. preset))
    end
    eq(#called(u, "onTtlPresetClick"), 3)
    logic.currentTtl = 60
    host.repaint()
    yes(stub.click("arkszeptPanel/ttl/back"))
    eq(u.view.ttlMenuOpen, false)
    u.activeContact = nil
    u.view.bearerMenuOpen = true
    host.repaint()
    u.view.bearerMenuOpen = false
    u.view.ttlMenuOpen = true
    host.repaint()
  end)
end)

test("ustawienia, pomoc i SAS obsluguja wszystkie stany i przyciski", function()
  isolated(function()
    local host, u = openedHost()
    local c = { name = "Alfa", history = {},
      machine = { verified = false, fp8 = { 1, 2, 3 } } }
    u.activeContact = c
    u.view.settingsOpen = true
    u.voiceAutoplay, u.voicePtt = true, false
    u.voiceBind = { key = "V", label = "Ctrl+V" }
    host.repaint()
    yes(stub.click("arkszeptPanel/settings/autoplay"))
    yes(stub.click("arkszeptPanel/settings/ptt"))
    yes(stub.click("arkszeptPanel/settings/bindclear"))
    yes(stub.click("arkszeptPanel/settings/bindset"))
    eq(#called(u, "onVoiceAutoplayChange"), 1)
    eq(#called(u, "saveVoicePtt"), 1)
    eq(called(u, "saveVoiceBind")[1].args[1], nil)
    eq(u.voiceBindCapture(), false, "atrapa modelu nie wlacza capture automatycznie")
    u.captureOn = true
    u.voiceBind = nil
    u.voicePtt = true
    host.repaint()
    yes(stub.click("arkszeptPanel/settings/back"))
    eq(u.view.settingsOpen, false)

    u.view.helpOpen = true
    host.repaint()
    yes(stub.click("arkszeptPanel/help/back"))
    eq(u.view.helpOpen, false)

    local wire = { sasFromFp8 = function() return "1234 5678" end }
    installModule("arkszept.wire", wire)
    u.view.sasViewOpen = true
    host.repaint()
    eq(stub.echoesOf("arkszeptPanel/sas/fp")[1], "1234 5678")
    yes(stub.click("arkszeptPanel/sas/ok"))
    eq(called(u, "onAction")[#called(u, "onAction")].args[2], "confirm-sas")
    c.machine.verified = true
    u.view.sasViewOpen = true
    host.repaint()
    eq(stub.state().widgets.byName["arkszeptPanel/sas/ok"].visible, false)
    yes(stub.click("arkszeptPanel/sas/back"))

    c.machine.verified = false
    wire.sasFromFp8 = function() error("zly odcisk") end
    u.view.sasViewOpen = true
    host.repaint()
    local sasEchoes = stub.echoesOf("arkszeptPanel/sas/fp")
    eq(sasEchoes[#sasEchoes], "........")
    wire.sasFromFp8 = function() return {} end
    host.repaint()
    c.machine.fp8 = nil
    host.repaint()
    c.machine = nil
    host.repaint()
    u.activeContact = nil
    host.repaint()
    yes(stub.click("arkszeptPanel/sas/ok"), "SAS bez kontaktu zamyka widok")
  end)
end)

test("formularze dodawania i edycji zapisuja, odrzucaja i pilnuja zmian", function()
  isolated(function()
    local host, u = openedHost()
    _G.getCmdLine = function(name) return stub.cmdText(name) end
    u.addOk, u.addErr = true, nil
    u.editOk, u.editErr = true, nil
    u.view.inlineMode = "add"
    host.repaint()
    yes(stub.pressCmdLine("arkszeptPanel/form/name", "Alfa"))
    yes(stub.pressCmdLine("arkszeptPanel/form/gen", "Alfy"))
    yes(stub.pressCmdLine("arkszeptPanel/form/dat", "Alfie"))
    yes(stub.click("arkszeptPanel/form/ok"))
    eq(called(u, "submitAddForm")[1].args[1], "Alfa")
    eq(called(u, "submitAddForm")[1].args[2], "Alfy")
    u.addOk, u.addErr = false, "Niepoprawny formularz"
    yes(stub.pressCmdLine("arkszeptPanel/form/name", nil))
    yes(stub.click("arkszeptPanel/form/ok"))
    yes(stub.state().widgets.byName["arkszeptPanel/form/err"].visible)
    yes(stub.click("arkszeptPanel/form/cancel"))
    eq(u.view.inlineMode, nil)

    local c = { name = "Alfa", genitive = "Alfy", dative = "Alfie", history = {} }
    u.activeContact = c
    u.view.inlineMode = "edit"
    host.repaint()
    yes(stub.pressCmdLine("arkszeptPanel/form/gen", "Nowej"))
    yes(stub.pressCmdLine("arkszeptPanel/form/dat", "Nowej"))
    yes(stub.click("arkszeptPanel/form/ok"))
    eq(called(u, "submitEditForm")[1].args[2], "Nowej")
    u.editOk, u.editErr = false, "Blad edycji"
    yes(stub.click("arkszeptPanel/form/ok"))
    yes(stub.state().widgets.byName["arkszeptPanel/form/err"].visible)
    u.guardDirtyResult = true
    yes(stub.click("arkszeptPanel/form/back"))
    eq(u.view.inlineMode, "edit", "brudny formularz pozostaje")
    u.guardDirtyResult = false
    yes(stub.click("arkszeptPanel/form/back"))
    eq(u.view.inlineMode, nil)

    u.view.inlineMode = "add"
    u.guardActiveValue = true
    host.repaint()
    yes(stub.click("arkszeptPanel/form/guard-back"))
    eq(u.guardActiveValue, false)
    local deferred = 0
    u.guardActiveValue, u.guardActionValue = true, function() deferred = deferred + 1 end
    u.addOk, u.addErr = true, nil
    host.repaint()
    yes(stub.click("arkszeptPanel/form/guard-save"))
    eq(deferred, 1, "zapis wykonuje odlozona akcje")
    u.guardActiveValue, u.guardActionValue = true, function() deferred = deferred + 1 end
    u.addOk, u.addErr = false, "nadz zle"
    host.repaint()
    yes(stub.click("arkszeptPanel/form/guard-save"))
    eq(deferred, 1, "bledny zapis nie wykonuje odlozonej akcji")
    u.guardActiveValue, u.guardActionValue = true, function() deferred = deferred + 1 end
    host.repaint()
    yes(stub.click("arkszeptPanel/form/guard-discard"))
    eq(deferred, 2, "odrzucenie wykonuje odlozona akcje")
    eq(u.view.inlineMode, nil)

    u.view.inlineMode = "edit"
    u.guardActiveValue = true
    u.guardActionValue = function() deferred = deferred + 1 end
    u.editOk, u.editErr = true, nil
    host.repaint()
    yes(stub.click("arkszeptPanel/form/guard-save"))
    eq(deferred, 3, "zapis edycji przez strażnika")
    u.guardActiveValue = true
    host.repaint()
    yes(stub.click("arkszeptPanel/form/guard-discard"))
  end)
end)

test("panel emoji obsluguje ostatnie, szukanie, siatke i wybor", function()
  isolated(function()
    local host, u = openedHost()
    local c = { name = "Alfa", history = {}, machine = {} }
    u.activeContact = c
    u.view.emojiOpen = true
    local emoji = { EMOJI_SECTIONS = {
      { name = "Twarze", items = {
        { ch = "😀", name = "smile" }, { ch = "😃", name = "happy" },
        { ch = "😎", name = "cool" },
      } },
      { name = "Symbole", items = { { ch = "♥", name = "heart" } } },
    } }
    installModule("arkszept.emoji", emoji)
    _G.getCmdLine = function(name) return stub.cmdText(name) end
    _G.loadPrefs = function(key)
      if key == "arkszept.emoji_recent" then return { "😀", { ch = "😃", name = "recent" } } end
      return nil
    end
    host.repaint()
    yes(stub.click("arkszeptPanel/emoji/Ostatnie/0"))
    yes(stub.click("arkszeptPanel/emoji/Twarze/0"))
    yes(stub.click("arkszeptPanel/emoji/Symbole/0"))
    eq(called(u, "onComposerEvent")[1].args[1], "emoji-pick")

    yes(stub.pressCmdLine("arkszeptPanel/emoji/query", " smile "))
    local search = called(u, "onComposerEvent")[#called(u, "onComposerEvent")]
    eq(search.args[1], "emoji-search")
    eq(search.args[2].q, " smile ")
    no(stub.click("arkszeptPanel/emoji/Symbole/0"),
      "zapytanie przetrzymuje czyszczenie linii po Enterze: niedopasowana sekcja ukryta")
    yes(stub.click("arkszeptPanel/emoji/Twarze/0"))
    _G.appendCmdLine = nil
    yes(stub.pressCmdLine("arkszeptPanel/emoji/query", nil))
    yes(stub.click("arkszeptPanel/emoji/Ostatnie/1"))

    package.loaded["arkszept.emoji"] = nil
    package.preload["arkszept.emoji"] = function() error("brak emoji") end
    host.repaint()
  end)
end)

test("picker multicast wybiera tryb, kontakty, druzyne i lokacje", function()
  isolated(function()
    local host, u = openedHost()
    local c = { name = "Alfa", history = {}, machine = { state = "sparowany",
      session = { active = true } } }
    local other = { name = "Beta", machine = { state = "sparowany",
      session = { active = true } } }
    local plain = { name = "Cel", machine = { state = "brak" } }
    u.activeContact, u.contacts = c, { c, other, plain }
    u.view.pickerOpen = true
    u.view.mcMode = "current"
    u.view.mcAutoNote = "Uzupelniono automatycznie"
    host.repaint()
    yes(stub.click("arkszeptPanel/mc/current"))
    yes(stub.click("arkszeptPanel/mc/picked"))
    eq(called(u, "onComposerEvent")[1].args[1], "mc-radio-current")
    eq(called(u, "onComposerEvent")[2].args[1], "mc-radio-picked")

    u.view.mcMode = "picked"
    u.view.mcPicked = { Alfa = true }
    host.repaint()
    yes(stub.click("arkszeptPanel/mc/pick/Alfa"))
    yes(stub.click("arkszeptPanel/mc/pick/Beta"))
    yes(stub.click("arkszeptPanel/mc/pick/Cel"))
    yes(stub.click("arkszeptPanel/mc/team"))
    yes(stub.click("arkszeptPanel/mc/loc"))
    local picks = {}
    for _, call in ipairs(called(u, "onComposerEvent")) do
      if call.args[1] == "mc-pick" then picks[#picks + 1] = call.args[2] end
    end
    eq(#picks, 2, "niesparowany kontakt nie zmienia wyboru")
    eq(picks[1].checked, false)
    eq(picks[2].checked, true)

    u.activeContact = nil
    host.repaint()
    yes(stub.click("arkszeptPanel/mc/current"), "radio bez biezacego kontaktu")
  end)
end)

test("przygotowanie obrazu obsluguje sciezke, podglad, podpis i wysylke", function()
  isolated(function()
    local host, u = openedHost()
    local c = { name = "Alfa", history = {}, machine = {} }
    u.activeContact = c
    u.view.imgPathOpen = true
    u.view.iosPreparing = true
    u.IOS_TEXTS.GRAY_RECALC = "Przeliczanie szarosci"
    u.IOS_TEXTS.FAST_PREVIEW = "Szybki podglad"
    u.IOS_TEXTS.FULL_PENDING = "Czekaj na pelny obraz"
    _G.getCmdLine = function(name) return stub.cmdText(name) end
    host.repaint()
    yes(stub.pressCmdLine("arkszeptPanel/imgpath/input", "/tmp/obraz.png"))
    yes(stub.pressCmdLine("arkszeptPanel/imgpath/input", nil))
    yes(stub.click("arkszeptPanel/imgp/clip"))
    yes(stub.click("arkszeptPanel/imgp/send"))
    yes(stub.click("arkszeptPanel/imgp/x"))

    local storage = {}
    function storage.saveImagePreview() return "/tmp/ios-overlay.png" end
    function storage.removeImageFiles() return true end
    installModule("arkszept.storage", storage)
    local preview = { decodedPath = "/tmp/decoded.png", format = 3,
      width = 20, height = 10, maxDim = 100, quality = 80,
      bytes = { 1, 2, 3 }, lines = 4, etaSeconds = 2, gray = false,
      contact = c, multicastNote = "grupa", caption = "opis",
      captionBytes = 4, provisional = true }
    u.view.iosPreparing = false
    u.view.iosPreview = preview
    u.view.iosStatus, u.view.iosEncoding = "ready", false
    u.captionOk = true
    host.repaint()
    yes(stub.click("arkszeptPanel/ios/thumb"))
    yes(stub.pressCmdLine("arkszeptPanel/ios/caption", "nowy opis"))
    eq(called(u, "iosSetCaption")[1].args[1], "nowy opis")
    u.captionOk, u.captionErr = false, { message = "zly podpis" }
    yes(stub.pressCmdLine("arkszeptPanel/ios/caption", nil))
    eq(called(u, "setStatus")[#called(u, "setStatus")].args[1], "zly podpis")
    yes(stub.click("arkszeptPanel/ios/gray"))
    yes(stub.click("arkszeptPanel/ios/send"))
    yes(stub.click("arkszeptPanel/ios/cancel"))

    _G.appendCmdLine = nil
    u.view.iosGrayRecalc = true
    u.view.iosEncoding = true
    u.view.iosPreview = { previewPath = "/tmp/preview.png", format = 2,
      caption = "", provisional = false }
    host.repaint()
    yes(stub.click("arkszeptPanel/ios/send"))
    u.view.iosPreview = nil
    host.repaint()
    u.view.iosPreview = preview
    u.view.iosGrayRecalc = false
    host.repaint()
  end)
end)

test("przycisk Plik wybiera obraz przez invokeFileDialog i go wysyla", function()
  -- MP-09 #6: brak natywnego wyboru pliku — norma www/dg ma picker;
  -- adaptacja Mudlet: invokeFileDialog(true, tytul) -> sciezka albo ""
  isolated(function()
    local host, u = openedHost()
    local c = { name = "Alfa", history = {}, machine = {} }
    u.activeContact = c
    u.view.imgPathOpen = true
    host.repaint()
    local asked = {}
    _G.invokeFileDialog = function(fileOrFolder, title)
      asked[#asked + 1] = { fof = fileOrFolder, title = title }
      return "/tmp/wybrany.png"
    end
    yes(stub.click("arkszeptPanel/imgp/file"))
    eq(#asked, 1, "dialog otwarty dokladnie raz")
    eq(asked[1].fof, true, "tryb wyboru pliku")
    eq(type(asked[1].title), "string", "tytul dialogu")
    local evs = called(u, "onComposerEvent")
    eq(evs[#evs - 1].args[1], "img-path", "sciezka do kompozera")
    eq(evs[#evs - 1].args[2].text, "/tmp/wybrany.png")
    eq(evs[#evs].args[1], "img-send", "wysylka po wyborze")

    -- anulowanie dialogu: brak zdarzen wysylki
    _G.invokeFileDialog = function() return "" end
    local before = #called(u, "onComposerEvent")
    yes(stub.click("arkszeptPanel/imgp/file"))
    eq(#called(u, "onComposerEvent"), before,
      "pusty wynik dialogu nie wysyla")

    -- brak API dialogu w srodowisku: klik bez wyjatku i bez zdarzen
    _G.invokeFileDialog = nil
    yes(stub.click("arkszeptPanel/imgp/file"),
      "klik bez API dialogu nie wywala")
    eq(#called(u, "onComposerEvent"), before,
      "brak API dialogu nie wysyla")
    -- wynik nienapisowy (nil): ignorowany, bez wyjatku
    _G.invokeFileDialog = function() return nil end
    yes(stub.click("arkszeptPanel/imgp/file"),
      "klik z nil z dialogu nie wywala")
    eq(#called(u, "onComposerEvent"), before,
      "nil z dialogu nie wysyla")
  end)
end)

test("resztkowe powroty, fallbacki modelu i presety sa wykonywane", function()
  isolated(function()
    local host, u = openedHost()
    local c = { name = "Alfa", history = {}, machine = { state = "niesparowany" } }
    u.activeContact = c
    package.loaded["arkszept.logic"] = nil
    package.preload["arkszept.logic"] = function() error("brak logiki") end
    host.repaint()
    local links = stub.linksOf("arkszeptPanel/hist/console")
    eq(links[1].hint, "Sparuj", "fallback podpowiedzi parowania")

    package.preload["arkszept.logic"] = function() return richLogic() end
    package.loaded["arkszept.logic"] = nil
    u.view.inlineMode = "add"
    u.guardActiveValue = true
    host.repaint()
    yes(stub.click("arkszeptPanel/form/back"))
    eq(u.guardActiveValue, false, "powrot z paska strażnika")

    host.close()
    host.setFilter(nil)
    eq(host.getFilter(), "")
    host.setFilter("Alfa")
    host.setWidthMode("auto")
    host.setWidthMode("szeroka")
    _G.savePrefs = nil
    host.setWidthMode("waska")
    host.setFilter(nil)
  end)
end)

test("bind glosowy ma fallbacki API, poprawne modyfikatory i capture", function()
  isolated(function()
    local host, u = newHost()
    local km = mudlet.keymodifier
    local all = km.Control + km.Alt + km.Shift
    u.voiceBind = { code = "V", ctrl = true, alt = true, shift = true }
    eq(host.applyVoiceBind(), true)
    local registered = stub.keys().registered
    eq(registered[#registered].modifier, all)
    eq(host.applyVoiceBind(), true, "ponowne zastosowanie usuwa stary bind")
    u.voiceBind = nil
    eq(host.applyVoiceBind(), false)

    _G.mudlet.keymodifier = nil
    u.voiceBind = { code = "V", ctrl = true, alt = true, shift = true }
    eq(host.applyVoiceBind(), true, "fallback stalej mapy modyfikatorow")
    eq(stub.keys().registered[#stub.keys().registered].modifier, all)
    _G.mudlet.keymodifier = {}
    eq(host.applyVoiceBind(), true, "fallback pojedynczych bitow")

    _G.tempKey = nil
    eq(host.applyVoiceBind(), false)
    _G.mudlet = nil
    eq(host.applyVoiceBind(), false)
    _G.mudlet = { keymodifier = km }
    eq(host.applyVoiceBind(), false)
    _G.mudlet = { key = {}, keymodifier = km }
    eq(host.applyVoiceBind(), false)
    u.voiceBind = { code = "Nieznany" }
    eq(host.applyVoiceBind(), false)
    _G.tempKey = function() error("brak rejestracji") end
    u.voiceBind = { code = "V" }
    eq(host.applyVoiceBind(), false)
    _G.tempKey = function() return nil end
    eq(host.applyVoiceBind(), false)

    stub.install()
    host = loadHost(u)
    _G.tempKey = nil
    eq(host.startVoiceBindCapture(), false)
    _G.tempKey = function() return 1 end
    _G.mudlet = nil
    eq(host.startVoiceBindCapture(), false)
    _G.mudlet = { keymodifier = km }
    eq(host.startVoiceBindCapture(), false)

    stub.install()
    host = loadHost(u)
    _G.mudlet.key["Nieznany"] = "tekst"
    eq(host.startVoiceBindCapture(), true)
    eq(host.startVoiceBindCapture(), false, "ponowny start anuluje capture")
    eq(host.startVoiceBindCapture(), true)
    eq(stub.fireKey(mudlet.key.V, all), 1)
    local saved = called(u, "saveVoiceBind")
    yes(#saved > 0, "capture zapisuje kombinacje")
    local bind = saved[#saved].args[1]
    eq(bind.code, "V")
    eq(bind.ctrl, true)
    eq(bind.alt, true)
    eq(bind.shift, true)
    eq(host.startVoiceBindCapture(), true)
    eq(stub.fireKey(mudlet.key.Escape, 0), 1)
    eq(#called(u, "saveVoiceBind"), #saved, "Escape tylko anuluje")

    _G.mudlet.keymodifier = nil
    eq(host.startVoiceBindCapture(), true)
    eq(stub.fireKey(mudlet.key.B, 0), 1)
    _G.tempKey = function() return false end
    eq(host.startVoiceBindCapture(), true)
    eq(host.startVoiceBindCapture(), false)
  end)
end)

test("dispatch PTT i watchdog koncza nagrywanie po ciszy lub modyfikatorze", function()
  isolated(function()
    local host, u = newHost()
    host.open()
    u.voiceBind = { code = "V" }
    u.voicePtt = false
    eq(host.applyVoiceBind(), true)
    stub.setClock(1000.0)
    eq(stub.fireKey(mudlet.key.V, 0), 1)
    eq(#called(u, "vosToggleRecording"), 1)
    u.captureOn = true
    stub.advanceClock(1)
    stub.fireKey(mudlet.key.V, 0)
    eq(#called(u, "vosToggleRecording"), 1, "capture blokuje dispatch")
    u.captureOn = false
    u.modalBlocked = true
    stub.advanceClock(1)
    stub.fireKey(mudlet.key.V, 0)
    eq(#called(u, "vosToggleRecording"), 1, "modal blokuje dispatch")
    u.modalBlocked = false
    u.voicePtt = true
    u.pttStart = false
    stub.advanceClock(1)
    -- MP-06/5: przy otwartym panelu zyje obserwator scrolla — asercja
    -- wzgledna: nieudany start PTT nie dopisuje watchdog do kolejki
    local timersBeforeFailedPtt = #stub.state().widgets.timers
    stub.fireKey(mudlet.key.V, 0)
    eq(#called(u, "vosPttDown"), 1)
    eq(#stub.state().widgets.timers, timersBeforeFailedPtt,
      "nieudany start nie ma watchdoga")

    local km = mudlet.keymodifier
    local all = km.Control + km.Alt + km.Shift
    local function pttFixture()
      local ui = newUi()
      ui.voiceBind = { code = "V", ctrl = true, alt = true, shift = true }
      ui.voicePtt, ui.pttStart = true, true
      ui.view.vosPttActive = true
      local h = newHost({ ui = ui })
      h.open()
      stub.setModifiers(all)
      stub.fireKey(mudlet.key.V, all)
      return h, ui
    end

    host, u = pttFixture()
    stub.advanceClock(0.2)
    stub.runTimers()
    eq(#called(u, "vosPttUp"), 0)
    yes(#stub.state().widgets.timers > 0, "aktywny PTT przedluza watchdog")
    stub.advanceClock(0.6)
    stub.runTimers()
    eq(called(u, "vosPttUp")[1].args[1], "V", "cisza konczy PTT")

    host, u = pttFixture()
    stub.setModifiers(km.Alt + km.Shift)
    stub.runTimers()
    eq(#called(u, "vosPttUp"), 1, "puszczenie Control konczy PTT")
    host, u = pttFixture()
    stub.setModifiers(km.Control + km.Shift)
    stub.runTimers()
    eq(#called(u, "vosPttUp"), 1, "puszczenie Alt konczy PTT")
    host, u = pttFixture()
    stub.setModifiers(km.Control + km.Alt)
    stub.runTimers()
    eq(#called(u, "vosPttUp"), 1, "puszczenie Shift konczy PTT")

    host, u = pttFixture()
    _G.holdingModifiers = nil
    stub.runTimers()
    eq(#called(u, "vosPttUp"), 0, "stare Mudlet bez holdingModifiers")
    host, u = pttFixture()
    _G.holdingModifiers = function() error("brak maski") end
    stub.runTimers()
    eq(#called(u, "vosPttUp"), 0)
    host, u = pttFixture()
    _G.holdingModifiers = function() return "zle" end
    stub.runTimers()
    eq(#called(u, "vosPttUp"), 0)

    host, u = pttFixture()
    _G.getEpoch = nil
    host.applyVoiceBind()
    stub.fireKey(mudlet.key.V, all)
    stub.runTimers()
    host, u = pttFixture()
    _G.getEpoch = function() error("brak zegara") end
    stub.runTimers()
    host, u = pttFixture()
    _G.getEpoch = function() return "zle" end
    stub.runTimers()

    host, u = pttFixture()
    u.view.vosPttActive = false
    stub.runTimers()
    eq(#called(u, "vosPttUp"), 0, "nieaktywny PTT tylko zamyka watchdog")
    host, u = pttFixture()
    -- MP-06/5: przy otwartym panelu timers[1] to obserwator scrolla
    -- (0.25 s) — watchdog PTT wybieramy po opóźnieniu 0.1 s.
    local function pttTick()
      for _, t in ipairs(stub.state().widgets.timers) do
        if t.delay == 0.1 then return t.fn end
      end
      error("brak watchdog PTT w kolejce timerow")
    end
    local tick = pttTick()
    u.view.vosPttActive = false
    tick()
    u.view.vosPttActive = true
    stub.setModifiers(0)
    tick()
    eq(#called(u, "vosPttUp"), 0, "zwolnienie bez kodu nie wysyla pttUp")

    host, u = pttFixture()
    _G.tempTimer = nil
    host.applyVoiceBind()
    stub.fireKey(mudlet.key.V, all)
    host, u = pttFixture()
    _G.tempTimer = nil
    stub.runTimers()
  end)
end)

test("adaptery, zdarzenia i teardown domykaja cykl zycia hosta", function()
  isolated(function()
    stub.install()
    _G.arkszept = { crypto = {} }
    local u = newUi()
    local transport = { handlers = {} }
    local host = loadHost(u)
    installModule("arkszept.transport", transport)
    eq(host.attach(), true)
    eq(host.attach(), true, "attach jest idempotentny")
    local panel = called(u, "setPanelAdapter")[1].args[1]
    local history = called(u, "setHistoryAdapter")[1].args[1]
    eq(panel.isOpen(), false)
    panel.open()
    eq(panel.isOpen(), true)
    transport.handlers.panel()
    eq(#called(u, "togglePopup"), 1)
    u.onRepaint()
    u.onImageSendStatus()
    stub.emitEvent("sysWindowResizeEvent")
    stub.emitEvent("sysProfileFocusChangeEvent", "profil", false)
    stub.emitEvent("sysApplicationFocusChangeEvent", "profil", true)
    stub.emitEvent("sysDropEvent", "drop", "/tmp/glos.wav")
    stub.emitEvent("sysDropEvent", "drop", "")
    stub.emitEvent("sysDropEvent", "drop", nil)
    eq(#called(u, "onWindowBlur"), 1)
    eq(#called(u, "vosProcessFile"), 1)

    local c = { name = "Alfa", history = {} }
    u.activeContact = c
    host.repaint()
    eq(history.isAtBottom({}), false, "obcy kontakt nie ma metryk hosta")
    eq(history.isAtBottom(c), true, "brak API oznacza dol")
    _G.getScroll = function() return 0 end
    _G.getLineCount = function() return 10 end
    _G.getRowCount = function() return 5 end
    eq(history.isAtBottom(c), false)
    local scrolls = 0
    _G.scrollTo = function() scrolls = scrolls + 1 end
    history.scrollToBottom(c)
    eq(c.scrollTop, -1)
    eq(scrolls, 1)
    history.scrollToBottom({})
    eq(scrolls, 1)
    _G.scrollTo = nil
    history.scrollToBottom(c)
    panel.close()
    stub.emitEvent("sysWindowResizeEvent")

    -- MP-06/3 G-A: dispatch wymaga otwartego panelu — ponowne otwarcie
    -- przed strzalem, scenariusz teardownu watchdoga bez zmian
    panel.open()
    u.voiceBind = { code = "V" }
    u.voicePtt, u.pttStart = true, true
    u.view.vosPttActive = true
    host.applyVoiceBind()
    stub.fireKey(mudlet.key.V, 0)
    host.startVoiceBindCapture()
    local killedTimers = {}
    _G.killTimer = function(id) killedTimers[#killedTimers + 1] = id end
    host.teardown()
    eq(#killedTimers, 1, "teardown zabija aktywny watchdog")
    no(host.isAttached())

    stub.install()
    host = loadHost(newUi())
    _G.registerAnonymousEventHandler = nil
    eq(host.attach(), true, "attach bez rejestru zdarzen")
    host.open()
    host.setWidthMode("auto")
    host.teardown()

    for _, name in ipairs({ "openUserWindow", "moveWindow", "resizeWindow",
      "createLabel", "createMiniConsole", "createCommandLine" }) do
      stub.install()
      host = loadHost(newUi())
      _G[name] = nil
      eq(host._hasWidgetApi(), false, name)
      eq(host.attach(), false, "attach odrzuca brak " .. name)
    end
  end)
end)

test("ostatnie callbacki widgetow i odrzucenie bindu sa wykonywane", function()
  isolated(function()
    local host, u = newHost()
    local originalOpen = io.open
    io.open = function(path, mode)
      if string.find(path, "/icons/", 1, true) then
        return { close = function() return true end }
      end
      return originalOpen(path, mode)
    end
    host._resetIconCache()
    host.open()
    yes(string.find(stub.state().widgets.bg["arkszeptPanel/top/gear"] or "",
      "gear-dim-16.png", 1, true) ~= nil, "ikona PNG na przycisku")
    yes(stub.click("arkszeptPanel/top/menu"))
    eq(#called(u, "toggleMenu"), 1)

    local c = { name = "Alfa", history = {}, unseenCount = 2, machine = {} }
    u.activeContact = c
    host.repaint()
    yes(stub.click("arkszeptPanel/hist/newbelow"))
    eq(called(u, "markRead")[1].args[1], c)

    u.view.menuOpen = true
    u.MENU_ITEMS = { { action = "wipe", label = "Wipe", confirm = true } }
    host.repaint()
    yes(stub.click("arkszeptPanel/menu/wipe"))
    u.voiceBind = { code = "V" }
    eq(host.applyVoiceBind(), true)
    stub.fireKey(mudlet.key.V, 0)
    eq(#called(u, "vosToggleRecording"), 0, "potwierdzenie menu blokuje bind")
    yes(stub.click("arkszeptPanel/menu/no"))
    _G.tempKey = function() return false end
    eq(host.applyVoiceBind(), false)
  end)
end)

test("fallbacki katalogow, listy i banerow maja pelne warianty", function()
  isolated(function()
    local detached = newHost({ attach = false })
    eq(detached._layoutMode(), "single", "layout przed otwarciem i bez preferencji")
    _G.getMudletHomeDir = nil
    detached._resetIconCache()
    local originalOpen = io.open
    io.open = function() return nil end
    eq(detached._iconPath("gear"), nil, "ikony z katalogu biezacego")
    io.open = originalOpen

    local host, u = newHost()
    table.save = function() return true end
    _G.lfs = {}
    eq(savePrefs("bez_lfs", true), true, "zapis bez API katalogow")
    _G.lfs = nil
    eq(savePrefs("bez_lfs", true), true, "zapis bez modulu lfs")
    stub.install()
    host = newHost()
    table.save = function() return true end
    _G.getMudletHomeDir = nil
    local madeDir = nil
    lfs.mkdir = function(path) madeDir = path return true end
    eq(savePrefs("katalog", true), true)
    eq(madeDir, "./arkszept", "fallback katalogu domowego przy zapisie")

    host, u = openedHost()
    local c = { name = "Alfa", history = {} }
    u.activeContact, u.contacts = c, { c }
    local banners = {
      { kind = "offer", text = "Oferta", action = "Tak", action2 = "Nie" },
      { kind = "offer", text = "Druga", title = "Tytul", action = "Tak",
        action2 = "Nie", action2Tooltip = "Odrzuc" },
    }
    for _, banner in ipairs(banners) do
      c.banner = banner
      host.repaint()
      yes(stub.click("arkszeptPanel/ban/reject"))
    end

    u.activeContact = nil
    u.contacts = {}
    for i = 1, 20 do
      u.contacts[i] = { name = string.format("K%02d", i), bearer = "szept",
        machine = { state = "sparowany" }, encryptOut = true, history = {} }
    end
    installModule("arkszept.logic", {})
    host.repaint()
    yes(stub.state().widgets.byName["arkszeptPanel/list/1/name"], "lista bez TTL")
    package.loaded["arkszept.logic"] = nil
    package.preload["arkszept.logic"] = function() error("brak logiki") end
    host.repaint()

    _G.loadPrefs = function(key)
      if key == "arkszept.width_mode" then return "szeroka" end
      return nil
    end
    u.activeContact = u.contacts[1]
    u.view.contacts = u.contacts
    host.repaint()
    no(stub.state().widgets.byName["arkszeptPanel/list/1/badge"], "aktywny kontakt bez badge")
  end)
end)

test("historia domyka negatywy sesji, reakcji i puste statusy", function()
  isolated(function()
    local host, u = openedHost({ logic = richLogic() })
    local c = { name = "Alfa", bearer = "szept", encryptOut = true,
      machine = { state = "sparowany", session = { active = true } }, history = {} }
    u.activeContact, u.contacts = c, { c }
    local function setLogic(value)
      package.loaded["arkszept.logic"] = nil
      if value == "error" then
        package.preload["arkszept.logic"] = function() error("brak logiki") end
      else
        package.preload["arkszept.logic"] = function() return value end
      end
    end
    local function renderConfirm(h, logic)
      setLogic(logic)
      c.history, u.view.delConfirmEntry = { h }, h
      host.repaint()
    end

    c.machine = nil
    renderConfirm({ dir = "out", recipients = {} }, richLogic())
    c.machine = { state = "sparowany", session = { active = true } }
    c.encryptOut = false
    renderConfirm({ dir = "out", recipients = {} }, richLogic())
    c.encryptOut = true
    renderConfirm({ dir = "out", recipients = {} }, "error")
    renderConfirm({ dir = "out", recipients = {} }, {})
    renderConfirm({ dir = "out", counter = 1, epoch = 77 }, "error")
    renderConfirm({ dir = "out", counter = 1, epoch = 77 }, {})

    local remoteCases = {
      { h = { dir = "out", epoch = 77 } },
      { h = { dir = "out", counter = 1 } },
      { h = { dir = "out", counter = 1, epoch = 77 }, noEpoch = true },
      { h = { dir = "out", counter = 1, epoch = 76 } },
      { h = { dir = "out", counter = 1, epoch = 77 }, inactive = true },
    }
    for _, case in ipairs(remoteCases) do
      local logic = richLogic()
      if case.noEpoch then logic.epochOf = nil end
      if case.inactive then logic.sessionActive = function() return false end end
      renderConfirm(case.h, logic)
    end

    u.view.delConfirmEntry = nil
    setLogic({})
    local image = { dir = "out", image = { width = 1, height = 2 }, text = "obraz" }
    local info = { dir = "info", kind = "info", text = nil }
    c.history = { image, info }
    host.repaint()
    local noReactions = richLogic()
    noReactions.canReact = function() return false end
    setLogic(noReactions)
    host.repaint()

    setLogic(richLogic())
    local voice = { dir = "in", voice = {}, text = "glos" }
    c.history = { voice }
    u.replayOk, u.replayErr = false, "blad lancucha"
    host.repaint()
    yes(stub.clickLink("arkszeptPanel/hist/console", "Odtwórz ponownie"))
    eq(called(u, "setStatus")[#called(u, "setStatus")].args[1], "blad lancucha")

    noReactions = richLogic()
    noReactions.canReact = function() return false end
    setLogic(noReactions)
    local reacted = { dir = "in", text = "reakcja",
      reactions = { { emoji = 99, from = "Beta" } } }
    c.history = { reacted }
    installModule("arkszept.wire", { REACTION_EMOJIS = {} })
    host.repaint()
    package.loaded["arkszept.wire"] = nil
    package.preload["arkszept.wire"] = function() error("brak wire") end
    host.repaint()
    u.view.reactPickerFor = reacted
    host.repaint()
    u.view.reactPickerFor = nil

    local statuses = {
      {},
      { { name = "A", status = "wyslano" } },
      { { name = "B", status = "pending" } },
      { { name = "C", status = "nie-wyslano" } },
      { { name = "D", status = "wyslano-czesciowo" } },
    }
    for _, recipients in ipairs(statuses) do
      local entry = { dir = "out", text = "grupa", recipients = recipients,
        mcExpanded = true }
      c.history = { entry }
      host.repaint()
      entry.mcExpanded = false
      host.repaint()
      yes(stub.clickLink("arkszeptPanel/hist/console", "rozwiń"))
    end
  end)
end)

test("kompozer obsluguje braki preferencji, tekstow i nietekstowy Enter", function()
  isolated(function()
    local host, u = newHost()
    u.loadEnterSends = nil
    u.UI_TEXTS = nil
    local c = { name = "Alfa", bearer = "szept", history = {}, machine = {} }
    u.activeContact, u.contacts = c, { c }
    host.open()
    yes(stub.state().widgets.byName["arkszeptPanel/comp/enter"], "Enter bez API preferencji")

    _G.getCmdLine = nil
    local sends = #called(u, "sendText")
    yes(stub.click("arkszeptPanel/comp/send"))
    eq(#called(u, "sendText"), sends + 1, "wysylka bez getCmdLine")
    yes(stub.pressCmdLine("arkszeptPanel/composer/input", 123))
    eq(#called(u, "sendText"), sends + 2, "nietekstowy argument uzywa mirrora")

    u.UI_TEXTS = {}
    host.repaint()
    yes(stub.click("arkszeptPanel/comp/enter"))
    eq(called(u, "saveEnterSends")[1].args[1], true, "przelaczenie bez loadEnterSends")
  end)
end)

test("VoS domyka waski uklad, puste wyniki i bezczynny timer", function()
  isolated(function()
    local host, u = newHost({ logic = {} })
    stub.state().config.mainW = 700
    _G.loadPrefs = function(key)
      if key == "arkszept.width_mode" then return "szeroka" end
      return nil
    end
    local c = { name = "Alfa", bearer = "szept", history = {}, machine = {} }
    u.activeContact, u.contacts = c, { c }
    u.view.vosPreview = {}
    host.open()
    eq(stub.state().widgets.byName["arkszeptPanel/comp/mic"].w, 78,
      "mikrofon w waskiej kolumnie")
    eq(stub.state().widgets.byName["arkszeptPanel/comp/audio"].w, 72,
      "plik audio w waskiej kolumnie")

    _G.invokeFileDialog = function() return nil end
    local files = #called(u, "vosProcessFile")
    yes(stub.click("arkszeptPanel/comp/audio"))
    eq(#called(u, "vosProcessFile"), files, "anulowany dialog nie przetwarza pliku")

    u.vosSetCaption = function() return false, "blad podpisu lancucha" end
    yes(stub.pressCmdLine("arkszeptPanel/vos/caption", "opis"))
    eq(called(u, "setStatus")[#called(u, "setStatus")].args[1], "blad podpisu lancucha")
    u.replayOk, u.replayErr = false, "blad odsłuchu lancucha"
    yes(stub.click("arkszeptPanel/vos/play"))
    eq(called(u, "setStatus")[#called(u, "setStatus")].args[1], "blad odsłuchu lancucha")
    u.replayOk, u.replayErr = false, { message = "blad odsłuchu tabeli" }
    yes(stub.click("arkszeptPanel/vos/play"))
    eq(called(u, "setStatus")[#called(u, "setStatus")].args[1], "blad odsłuchu tabeli")
    u.replayOk, u.replayErr = true, nil
    yes(stub.click("arkszeptPanel/vos/play"))
    eq(#called(u, "vosPreviewPlay"), 3, "udany odsłuch")
    installModule("arkszept.logic", function() error("brak logiki VoS") end)
    host.repaint()

    u.status = nil
    host.repaint()
    u.status = {}
    host.repaint()
    u.view.vosPreview = nil
    u.view.vosRecording = true
    host.repaint()
    yes(#stub.state().widgets.timers > 0, "nagrywanie tworzy timer")
    u.view.vosRecording = false
    u.view.vosPreparing = false
    u.view.vosCooldownLeft = nil
    -- MP-06/5: obserwator scrolla rearma sie zawsze przy otwartym panelu,
    -- wiec kolejka po runTimers spada o jeden (tylko watchdog VoS wygasa)
    local timersBeforeIdle = #stub.state().widgets.timers
    stub.runTimers()
    eq(#stub.state().widgets.timers, timersBeforeIdle - 1,
      "bezczynny timer nie planuje kolejnego")
    u.view.vosCooldownLeft = 1000
    host.repaint()
    stub.runTimers()
    yes(#stub.state().widgets.timers > 0, "sam cooldown podtrzymuje odswiezanie")
  end)
end)

test("tooltip cooldownu mic i pliku uzywa kanonicznego tekstu z modelu UI", function()
  isolated(function()
    local host, u = openedHost({})
    local c = { name = "Alfa", history = {}, machine = {} }
    u.activeContact, u.contacts = c, { c }
    u.view.vosCooldownLeft = 65000
    host.repaint()
    local tooltips = stub.state().widgets.tooltips
    eq(tooltips["arkszeptPanel/comp/mic"], "CDTIP:65000",
      "tooltip mic z modelu UI i surowymi milisekundami")
    eq(tooltips["arkszeptPanel/comp/audio"], "CDTIP:65000",
      "tooltip pliku z modelu UI i surowymi milisekundami")
    u.view.vosCooldownLeft = 0
    host.repaint()
    eq(called(u, "vosCooldownTip")[1].args[1], 65000,
      "model dostaje surowe milisekundy")
  end)
end)

test("menu i TTL obsluguja puste listy, przepelnienie i brak logiki", function()
  isolated(function()
    local host, u = newHost({ logic = {} })
    local c = { name = "Alfa", history = {}, machine = {} }
    u.activeContact, u.contacts = c, { c }
    u.view.menuOpen = true
    u.MENU_TOOLTIPS = nil
    u.MENU_ITEMS = {
      { action = "wipe", label = "Wipe", confirm = true },
      { action = "nieznana", label = "Nieznana" },
    }
    host.open()
    yes(stub.click("arkszeptPanel/menu/wipe"))
    yes(stub.click("arkszeptPanel/menu/yes"))
    yes(stub.click("arkszeptPanel/menu/nieznana"), "nieznana akcja przechodzi przez dispatcher")

    installModule("arkszept.logic", function() error("brak logiki menu") end)
    yes(stub.click("arkszeptPanel/menu/wipe"))
    yes(stub.click("arkszeptPanel/menu/yes"))
    u.MENU_ITEMS = {}
    host.repaint()
    no(stub.state().widgets.byName["arkszeptPanel/menu/wipe"].visible,
      "puste menu chowa poprzednie pozycje")
    u.MENU_ITEMS = {}
    for i = 1, 40 do u.MENU_ITEMS[i] = { action = "a" .. i, label = "A" .. i } end
    host.repaint()

    u.view.menuOpen = false
    u.view.ttlMenuOpen = true
    u.TTL_PRESETS = {}
    installModule("arkszept.logic", {})
    host.repaint()
    installModule("arkszept.logic", function() error("brak logiki TTL") end)
    host.repaint()
    u.view.ttlMenuOpen = false
    u.view.bearerMenuOpen = true
    host.repaint()
    yes(stub.click("arkszeptPanel/bearer/szept"), "domyslny nosnik bez pola bearer")
  end)
end)

test("ustawienia i SAS maja fallbacki bez opcjonalnych API", function()
  isolated(function()
    local host, u = newHost()
    local c = { name = "Alfa", history = {}, machine = { fp8 = { 1, 2 } } }
    u.activeContact, u.contacts = c, { c }
    u.view.settingsOpen = true
    u.voiceBindCapture = nil
    u.UI_TEXTS = nil
    u.voiceAutoplay = nil
    u.voicePtt = false
    u.voiceBind = { label = "V" }
    host.open()
    yes(stub.click("arkszeptPanel/settings/autoplay"))
    eq(called(u, "onVoiceAutoplayChange")[1].args[1], true,
      "wlaczenie autoplay ze stanu pustego")
    u.UI_TEXTS = {}
    host.repaint()

    u.view.settingsOpen = false
    u.view.sasViewOpen = true
    local wireCases = {
      function() error("brak wire SAS") end,
      "nie tabela",
      {},
      { sasFromFp8 = nil },
    }
    for _, value in ipairs(wireCases) do
      installModule("arkszept.wire", value)
      host.repaint()
      local echoes = stub.echoesOf("arkszeptPanel/sas/fp")
      eq(echoes[#echoes], "........", "fallback odcisku SAS")
    end
  end)
end)

test("edycja bez kontaktu i puste akcje formularza sa bezpieczne", function()
  isolated(function()
    local host, u = newHost()
    u.view.inlineMode = "edit"
    u.editOk, u.editErr = true, nil
    host.open()
    yes(stub.state().widgets.byName["arkszeptPanel/form/gen"], "edycja bez aktywnego kontaktu")
    eq(called(u, "setInlineValues")[1].args[2].genitive, "", "pusty dopelniacz")

    u.guardActiveValue, u.guardActionValue = true, nil
    host.repaint()
    yes(stub.click("arkszeptPanel/form/guard-save"))
    eq(#called(u, "submitEditForm"), 1, "zapis bez odlozonej akcji")
    u.guardActiveValue, u.guardActionValue = true, nil
    host.repaint()
    yes(stub.click("arkszeptPanel/form/guard-discard"))
    eq(#called(u, "discardInlineChanges"), 1, "odrzucenie bez odlozonej akcji")
  end)
end)

test("emoji domyka puste dane, pelny wiersz i granice wysokosci", function()
  isolated(function()
    local host, u = newHost()
    stub.state().config.mainW = 700
    stub.state().config.mainH = 300
    local c = { name = "Alfa", history = {}, machine = {} }
    u.activeContact, u.contacts = c, { c }
    u.view.emojiOpen = true
    _G.loadPrefs = nil
    local emoji = { EMOJI_SECTIONS = {} }
    installModule("arkszept.emoji", emoji)
    _G.getCmdLine = function(name) return stub.cmdText(name) end
    host.open()

    _G.loadPrefs = function() return "nie tabela" end
    host.repaint()
    _G.loadPrefs = function() return {} end
    host.repaint()

    local thirteen = {}
    for i = 1, 13 do thirteen[i] = { ch = "x", name = "pelny wiersz" } end
    emoji.EMOJI_SECTIONS = { { name = "Pelny", items = thirteen } }
    host.repaint()
    yes(stub.state().widgets.byName["arkszeptPanel/emoji/Pelny/12"],
      "trzynasty element zamyka pelny wiersz")

    local many = {}
    for i = 1, 100 do many[i] = { ch = "x", name = "przepelnienie" } end
    emoji.EMOJI_SECTIONS = {
      { name = "Pierwsza", items = many },
      { name = "Druga", items = many },
    }
    host.repaint()

    emoji.EMOJI_SECTIONS = { { name = "Pusta", items = {} } }
    yes(stub.pressCmdLine("arkszeptPanel/emoji/query", "brak"))
    local search = called(u, "onComposerEvent")[#called(u, "onComposerEvent")]
    eq(search.args[2].q, "brak", "wyszukiwanie w pustej sekcji")
  end)
end)

-- MP-09 F2 (#4): norma W29 to okno 360px = 13 kolumn siatki emoji;
-- przy sekcji dluzszej niz wiersz stara nazwa komorki "/<kolumna>"
-- nadpisywala pierwszy wiersz i klik w "/0" wstawial zly glyph.
test("emoji wielowierszowy ma unikalne komorki i klik /0 daje pierwszy element", function()
  isolated(function()
    local host, u = newHost()
    stub.state().config.mainW = 1200
    stub.state().config.mainH = 800
    local c = { name = "Alfa", history = {}, machine = {} }
    u.activeContact, u.contacts = c, { c }
    u.view.emojiOpen = true
    _G.loadPrefs = nil
    local items = {}
    for i = 1, 20 do items[i] = { ch = "E" .. i, name = "emoji " .. i } end
    installModule("arkszept.emoji",
      { EMOJI_SECTIONS = { { name = "Szeroka", items = items } } })
    _G.getCmdLine = function(name) return stub.cmdText(name) end
    host.open()
    host.repaint()
    yes(stub.state().widgets.byName["arkszeptPanel/emoji/Szeroka/0"],
      "pierwsza komorka pierwszego wiersza")
    yes(stub.state().widgets.byName["arkszeptPanel/emoji/Szeroka/13"],
      "pierwsza komorka drugiego wiersza nie jest nadpisana")
    yes(stub.click("arkszeptPanel/emoji/Szeroka/0"))
    eq(stub.cmdText("arkszeptPanel/composer/input"), "E1",
      "klik /0 wstawia pierwszy element sekcji")
  end)
end)

test("multicast obsluguje pusta i przepelniona liste bez maszyny", function()
  isolated(function()
    local host, u = newHost()
    stub.state().config.mainW = 700
    stub.state().config.mainH = 300
    local c = { name = "Alfa", history = {}, machine = {} }
    u.activeContact = c
    u.contacts = {}
    u.view.pickerOpen = true
    u.view.mcMode = "picked"
    u.view.mcAutoNote = nil
    host.open()
    yes(stub.state().widgets.byName["arkszeptPanel/mc/team"],
      "pusta lista zostawia miejsce na akcje zbiorcze")

    u.contacts = { { name = "Bez maszyny" } }
    for i = 1, 30 do
      u.contacts[#u.contacts + 1] = { name = "K" .. i,
        machine = { state = "sparowany" } }
    end
    host.repaint()
    eq(stub.state().widgets.byName["arkszeptPanel/mc/team"].visible, true,
      "przepelnienie zachowuje zarezerwowane akcje zbiorcze")
    yes(stub.state().widgets.byName["arkszeptPanel/mc/pick/Bez maszyny"],
      "kontakt bez maszyny ma wiersz")

    u.contacts = {}
    u.view.imgPathOpen = true
    u.view.iosPreparing = true
    host.repaint()
    eq(stub.state().widgets.byName["arkszeptPanel/mc/team"].visible, false,
      "wysoki podglad obrazu nie zostawia miejsca na akcje zbiorcze")
  end)
end)

-- MP-09 #7: checklista przewijana 1:1 z dg (dolne wiersze zawsze
-- osiagalne). Sortowanie alfabetyczne, strzalki i kolo myszy przesuwaja
-- offset, licznik "wybrano: N" widoczny.
test("picker multicast przewija dluga liste zamiast ucinac", function()
  isolated(function()
    local host, u = newHost()
    stub.state().config.mainW = 700
    stub.state().config.mainH = 300
    local c = { name = "Zulu", history = {}, bearer = "szept",
      machine = { state = "sparowany", session = { active = true } } }
    u.activeContact = c
    u.contacts = { c }
    for i = 1, 15 do
      u.contacts[#u.contacts + 1] = { name = string.format("K%02d", i),
        machine = { state = "sparowany", session = { active = true } } }
    end
    -- niealfabetyczna kolejnosc wejsciowa: posortowana ma stac na czele
    u.view.pickerOpen = true
    u.view.mcMode = "picked"
    host.open()
    -- sortowanie: Zulu jest ostatni alfabetycznie, K01 pierwszy
    local bg = stub.state().widgets.byName["arkszeptPanel/mc/listbg"]
    yes(bg, "tlo listy istnieje")
    local function hidden(name)
      local r = stub.state().widgets.byName[name]
      return r == nil or r.visible == false
    end
    local first = stub.state().widgets.byName["arkszeptPanel/mc/pick/K01"]
    local last = stub.state().widgets.byName["arkszeptPanel/mc/pick/Zulu"]
    yes(first, "pierwszy alfabetycznie (K01) widoczny od razu")
    yes(first.visible ~= false, "K01 widoczny")
    yes(hidden("arkszeptPanel/mc/pick/Zulu"), "ostatni (Zulu) poza pierwszym widokiem")
    eq(first.y < bg.y + bg.h, true, "widoczne wiersze w obrebie listy")
    -- kolo myszy w dol: lista przesuwa sie, dolne wiersze osiagalne
    local wheel = stub.state().widgets.wheels["arkszeptPanel/mc/listbg"]
    yes(wheel and wheel.fn, "kolo myszy podpiete pod liste")
    for i = 1, 30 do wheel.fn({ angleDeltaY = -120 }) end
    local zulu = stub.state().widgets.byName["arkszeptPanel/mc/pick/Zulu"]
    yes(zulu and zulu.visible ~= false, "po scrollu w dol Zulu osiagalny")
    yes(hidden("arkszeptPanel/mc/pick/K01"),
      "po scrollu w dol K01 poza widokiem")
    -- clamp: dalszy scroll nie wyjezdza poza zakres
    for i = 1, 30 do wheel.fn({ angleDeltaY = -120 }) end
    zulu = stub.state().widgets.byName["arkszeptPanel/mc/pick/Zulu"]
    yes(zulu and zulu.visible ~= false,
      "clamp: ostatni wiersz trzyma sie konca")
    -- strzalka w gore krok po kroku dochodzi do poczatku (offset=0:
    -- klik nieklikalny, wiec petla sama staje)
    for i = 1, 40 do
      if not stub.click("arkszeptPanel/mc/up") then break end
    end
    first = stub.state().widgets.byName["arkszeptPanel/mc/pick/K01"]
    yes(first and first.visible ~= false,
      "po przewinieniu w gore K01 z powrotem widoczny")
    yes(hidden("arkszeptPanel/mc/pick/Zulu"),
      "na poczatku Zulu poza widokiem")
    -- licznik 1:1 z dg pick-count
    u.view.mcPicked = { Zulu = true }
    host.repaint()
    local echoes = stub.echoesOf("arkszeptPanel/mc/count")
    eq(echoes[#echoes], "wybrano: 1 — sparowani", "licznik zaznaczonych")
    -- brak miejsca (wysoki podglad obrazu): lista i CTA znikaja
    u.view.imgPathOpen = true
    u.view.iosPreparing = true
    host.repaint()
    local t = stub.state().widgets.byName["arkszeptPanel/mc/team"]
    eq(t and t.visible, false,
      "wysoki podglad zabiera miejsce na akcje zbiorcze")
  end)
end)

test("picker multicast brzegi kola, strzalki i klamp przy kurczeniu listy", function()
  isolated(function()
    local host, u = newHost()
    stub.state().config.mainW = 700
    stub.state().config.mainH = 300
    local mk = function(name)
      return { name = name, history = {}, bearer = "szept",
        machine = { state = "sparowany", session = { active = true } } }
    end
    local c = mk("Zulu")
    u.activeContact = c
    u.contacts = { c }
    for i = 1, 15 do u.contacts[#u.contacts + 1] = mk(string.format("K%02d", i)) end
    u.view.pickerOpen = true
    u.view.mcMode = "picked"
    host.open()
    local function hidden(name)
      local r = stub.state().widgets.byName[name]
      return r == nil or r.visible == false
    end
    local wheel = stub.state().widgets.wheels["arkszeptPanel/mc/listbg"]
    yes(wheel and wheel.fn, "kolo podpiete pod liste")
    -- zdarzenia spoza kontraktu: brak zwiechy, offset bez zmian
    wheel.fn(nil)
    wheel.fn("x")
    wheel.fn({})
    wheel.fn({ angleDeltaY = 0 })
    local first = stub.state().widgets.byName["arkszeptPanel/mc/pick/K01"]
    yes(first and first.visible ~= false,
      "puste zdarzenia kola nie ruszaja offsetu")
    -- scroll w gore kolem (delta > 0): sciezka odwrotna, bez wyjazdu < 0
    for i = 1, 3 do wheel.fn({ angleDeltaY = 120 }) end
    first = stub.state().widgets.byName["arkszeptPanel/mc/pick/K01"]
    yes(first and first.visible ~= false, "scroll w gore trzyma poczatek")
    -- strzalka w dol: klikalna przy scrollowalnej liscie, przesuwa liste
    yes(stub.click("arkszeptPanel/mc/down"), "strzalka w dol klikalna")
    yes(hidden("arkszeptPanel/mc/pick/K01"),
      "po strzalce w dol K01 poza widokiem")
    -- kurczenie listy: klamp offsetu do nowego maxOffset przy malowaniu
    u.contacts = { c, mk("K01") }
    host.repaint()
    first = stub.state().widgets.byName["arkszeptPanel/mc/pick/K01"]
    yes(first and first.visible ~= false,
      "klamp po kurczeniu listy przywraca poczatek")
    -- brak API kola w srodowisku: wiersze maluja sie bez rejestracji
    _G.setLabelWheelCallback = nil
    host.repaint()
    first = stub.state().widgets.byName["arkszeptPanel/mc/pick/K01"]
    yes(first and first.visible ~= false, "lista maluje sie bez API kola")
  end)
end)

test("lista kontaktow znosi maszyne bez sesji i z pusta sesja", function()
  isolated(function()
    local host, u = newHost()
    local noSession = { name = "BezSesji", history = {},
      machine = { state = "sparowany" } }
    local emptySession = { name = "PustaSesja", history = {},
      machine = { state = "sparowany", session = {} } }
    local plain = { name = "Jawny", history = {} }
    -- bez aktywnego kontaktu lista jest widoczna tez w trybie 1-panelu
    u.activeContact = nil
    u.contacts = { noSession, emptySession, plain }
    host.open()
    host.repaint()
    -- brak wyjatku + wszystkie trzy wiersze namalowane; brak sesji
    -- (nie tylko brak aktywnosci) = brak pigulki "sparowany"
    for i = 1, 3 do
      local row = stub.state().widgets.byName["arkszeptPanel/list/" .. i .. "/name"]
      yes(row and row.visible ~= false, "wiersz " .. i .. " namalowany")
    end
    -- brak sesji (nie tylko brak aktywnosci) = pigulka "sparuj",
    -- nie wyjatek ani zawieszenie wiersza
    for i = 1, 3 do
      local sp = stub.state().widgets.byName["arkszeptPanel/list/" .. i .. "/sparuj"]
      yes(sp and sp.visible ~= false, "wiersz " .. i .. " dalej sparowalny")
    end
  end)
end)

test("lista i kompozer znosi brak logiki TTL oraz brak openTtlView", function()
  isolated(function()
    local host, u = newHost()
    local logic = richLogic()
    -- Alfa: brak presetu (nil), Beta: preset 30 s — dowodzi, ze stub
    -- pracuje w paintList, a brak loadTtlSec w ogole nie jest
    -- mylony z pustym wynikiem funkcji
    logic.loadTtlSec = function(name)
      if name == "Beta" then return 30 end
      return nil
    end
    installModule("arkszept.logic", logic)
    local mk = function(name)
      return { name = name, history = {}, encryptOut = true,
        machine = { state = "sparowany", session = { active = true } } }
    end
    local c = mk("Alfa")
    u.activeContact = nil
    u.contacts = { c, mk("Beta") }
    host.open()
    host.repaint()
    eq(stub.state().widgets.byName["arkszeptPanel/list/1/ttlclk"], nil,
      "Alfa bez presetu: brak zegarka na liscie")
    local betaClk = stub.state().widgets.byName["arkszeptPanel/list/2/ttlclk"]
    yes(betaClk and betaClk.visible ~= false,
      "Beta z presetem: zegarek namalowany (stub pracuje)")
    -- faza 2: logika calkowicie bez loadTtlSec — straznik lg.loadTtlSec
    -- zamyka sie bez wywolania funkcji
    installModule("arkszept.logic", richLogic())
    host.repaint()
    local betaClk2 = stub.state().widgets.byName["arkszeptPanel/list/2/ttlclk"]
    eq(betaClk2 == nil or betaClk2.visible == false, true,
      "bez loadTtlSec zegarki znikaja")
    -- faza 3: modul logiki niedostepny w ogole (require zglasza blad) —
    -- malowanie listy sparowanej nadal bez wyjatku, bez zegarkow
    installModule("arkszept.logic", function() error("brak logiki") end)
    host.repaint()
    local alfaRow = stub.state().widgets.byName["arkszeptPanel/list/1/name"]
    yes(alfaRow and alfaRow.visible ~= false,
      "lista maluje sie przy niedostepnej logice")
    -- kompozer: brak openTtlView w UI — klik ikony TTL bez wyjatku
    u.activeContact = c
    host.repaint()
    u.openTtlView = nil
    yes(stub.click("arkszeptPanel/comp/ttl"),
      "klik TTL bez openTtlView w UI")
    eq(#called(u, "openTtlView"), 0, "niezdefiniowane openTtlView nie wywolane")
  end)
end)

test("obraz obsluguje szarosc, braki notatek i podpis jako lancuch", function()
  isolated(function()
    local host, u = newHost()
    local c = { name = "Alfa", history = {}, machine = {} }
    u.activeContact, u.contacts = c, { c }
    u.view.imgPathOpen = true
    u.view.iosStatus = "pending"
    u.view.iosEncoding = false
    u.view.iosGrayRecalc = false
    u.view.iosPreview = { decodedPath = "/tmp/obraz.png", gray = true,
      provisional = false }
    u.captionOk, u.captionErr = false, "blad podpisu obrazu"
    host.open()
    local info = stub.echoesOf("arkszeptPanel/ios/info")
    yes(string.find(info[#info], "ETA 1 s", 1, true), "fallback ETA")
    yes(string.find(info[#info], "szarość", 1, true), "opis szarosci")
    yes(stub.pressCmdLine("arkszeptPanel/ios/caption", "opis"))
    eq(called(u, "setStatus")[#called(u, "setStatus")].args[1], "blad podpisu obrazu")

    u.view.iosPreview.provisional = true
    host.repaint()
    u.view.iosGrayRecalc = true
    host.repaint()
    yes(stub.click("arkszeptPanel/ios/send"))
    local events = called(u, "onComposerEvent")
    eq(events[#events].args[1], "img-send-preview", "zdarzenie przy niegotowym obrazie")
  end)
end)

test("historia i metryki domykaja puste kontakty oraz bledne API", function()
  isolated(function()
    local host, u = newHost({ logic = richLogic() })
    eq(host.historyViewState().newBelow, false, "brak metryk i aktywnego kontaktu")
    local voice = { dir = "in", channel = "grupa", text = "glos", voice = {} }
    local system = { dir = "info", kind = "system", text = "system" }
    local c = { name = "Alfa", history = { voice, system }, machine = {},
      scrollTop = "nieznana pozycja", shieldIcon = "shield-check" }
    u.activeContact, u.contacts = c, { c }
    u.replayOk, u.replayErr = true, nil
    u.status = { text = "status niepusty" }
    _G.getScroll = function() return 5 end
    _G.getLineCount = function() return 10 end
    _G.getRowCount = function() return 5 end
    _G.scrollTo = function() return true end
    host.open()
    yes(stub.clickLink("arkszeptPanel/hist/console", "Odtwórz ponownie"))
    eq(#called(u, "vosReplay"), 1, "udane odtwarzanie z historii")
    eq(host.historyViewState().newBelow, false, "dol historii bez nowych wpisow")

    u.activeContact = nil
    eq(host.historyViewState().contact, nil, "metryki bez kontaktu przy braku konsoli")
    u.activeContact = c
    _G.getScroll = function() return 2 end
    host.historyViewState()
    u.activeContact = nil
    eq(host.historyViewState().newBelow, false, "przewinieta historia bez kontaktu")
    u.activeContact = c
    eq(host.historyViewState().newBelow, true,
      "odsuniecie od dolu bez licznika: pasek widoczny (norma 1c)")
    _G.getScroll = function() error("brak pozycji") end
    eq(host.historyViewState().lineCount, 0, "blad getScroll uniewaznia metryki")

    installModule("arkszept.logic", function() error("brak logiki historii") end)
    c.history = {
      { dir = "out", image = { width = 1, height = 1 } },
      { dir = "in", text = nil },
    }
    host.repaint()
  end)
end)

test("podglad obrazu sprzata istniejaca kopie po awarii storage", function()
  isolated(function()
    local host = newHost()
    installModule("arkszept.storage", {
      saveImagePreview = function() return "/tmp/kopia.png" end,
      removeImageFiles = function() return true end,
    })
    host.previewImage({ image = { path = "/tmp/zrodlo.png" } })
    installModule("arkszept.storage", function() error("brak storage przy zamknieciu") end)
    host.closeImagePreview()

    installModule("arkszept.storage", {
      saveImagePreview = function() return "/tmp/kopia.png" end,
    })
    host.previewImage({ image = { path = "/tmp/zrodlo.png" } })
    host.closeImagePreview()
  end)
end)

test("klawiatura domyka braki API i odrzucone rejestracje", function()
  isolated(function()
    local host, u = newHost()
    host.open()
    u.voiceBind = { code = "V" }
    u.voicePtt = false
    eq(host.applyVoiceBind(), true)
    u.voiceBindCapture, u.modalBlock = nil, nil
    eq(stub.fireKey(mudlet.key.V, 0), 1)
    eq(#called(u, "vosToggleRecording"), 1, "dispatch bez opcjonalnych strażników")
    u.loadVoiceBind = nil
    eq(host.applyVoiceBind(), false, "brak API odczytu bindu")
    u.openZoom = nil
    host.previewImage({ image = { path = "/tmp/brak-api.png" } })
    eq(stub.state().widgets.byName["arkszeptPanel/imgprev/preview"], nil,
      "brak API zoomu: podglad odpuszczony bez bledu")
    u.closeZoom = nil
    host.closeImagePreview()
    yes(true, "brak API closeZoom: zamkniecie odpuszczone bez bledu")

    for _, mode in ipairs({ "error", "nil" }) do
      host, u = newHost()
      u.voiceBind = { code = "V" }
      if mode == "error" then
        _G.tempKey = function() error("rejestracja odrzucona") end
      else
        _G.tempKey = function() return nil end
      end
      eq(host.applyVoiceBind(), false, "tempKey: " .. mode)
    end

    host, u = newHost()
    _G.mudlet.key = {}
    eq(host.startVoiceBindCapture(), true, "capture bez klawiszy")
    eq(host.startVoiceBindCapture(), false)

    for _, mode in ipairs({ "error", "nil" }) do
      host, u = newHost()
      _G.mudlet.key = { V = 65 }
      if mode == "error" then
        _G.tempKey = function() error("capture odrzucony") end
      else
        _G.tempKey = function() return nil end
      end
      eq(host.startVoiceBindCapture(), true, "capture tempKey: " .. mode)
    end

    host, u = newHost()
    _G.mudlet.key = { V = 65 }
    eq(host.startVoiceBindCapture(), true)
    _G.killKey = nil
    eq(host.startVoiceBindCapture(), false, "zamkniecie capture bez killKey")

    host, u = newHost()
    _G.mudlet.key = { V = 65 }
    _G.mudlet.keymodifier = {}
    eq(host.startVoiceBindCapture(), true, "capture z pusta mapa modyfikatorow")
    eq(stub.fireKey(65, 67108864), 1)
    local saved = called(u, "saveVoiceBind")
    local bind = saved[#saved].args[1]
    eq(bind.ctrl, true, "Control ze stalej fallbackowej")
    eq(bind.alt, false)
    eq(bind.shift, false)
  end)
end)

test("watchdog obsluguje brak bindu i pojedyncze modyfikatory", function()
  isolated(function()
    local function fixture(bind)
      local u = newUi()
      u.voiceBind, u.voicePtt, u.pttStart = bind, true, true
      u.view.vosPttActive = true
      local host = newHost({ ui = u })
      host.open()
      local modifier = (bind.ctrl and 67108864 or 0)
        + (bind.alt and 134217728 or 0) + (bind.shift and 33554432 or 0)
      stub.setModifiers(modifier)
      stub.fireKey(mudlet.key.V, modifier)
      return host, u
    end

    local host, u = fixture({ code = "V" })
    stub.runTimers()
    eq(#called(u, "vosPttUp"), 0, "bind bez modyfikatorow pozostaje aktywny")

    host, u = fixture({ code = "V" })
    u.voiceBind = nil
    stub.runTimers()
    eq(#called(u, "vosPttUp"), 0, "usuniety bind jest traktowany jako bez modyfikatorow")

    for _, bind in ipairs({
      { code = "V", ctrl = true },
      { code = "V", alt = true },
      { code = "V", shift = true },
    }) do
      host, u = fixture(bind)
      _G.mudlet.keymodifier = {}
      stub.setModifiers(0)
      stub.runTimers()
      eq(#called(u, "vosPttUp"), 1, "zwolniony pojedynczy modyfikator")
    end

    host, u = fixture({ code = "V", ctrl = true })
    _G.mudlet = nil
    stub.setModifiers(67108864)
    stub.runTimers()
    eq(#called(u, "vosPttUp"), 0, "watchdog uzywa stalych bez tabeli mudlet")
  end)
end)

test("transport i cykl zycia maja wykonawcze wejscia przed otwarciem", function()
  isolated(function()
    for _, value in ipairs({
      function() error("brak transportu") end,
      false,
    }) do
      stub.install()
      _G.arkszept = { crypto = {} }
      local u = newUi()
      local host = loadHost(u)
      installModule("arkszept.transport", value)
      eq(host.attach(), true, "attach bez handlerow transportu")
      stub.emitEvent("sysWindowResizeEvent")
      no(host.isOpen(), "resize przed otwarciem nie otwiera panelu")
    end

    local host = newHost({ attach = false })
    host.open()
    no(host.isOpen(), "open bez attach jest pusty")
    host.close()
    host.teardown()
    no(host.isAttached(), "teardown przed utworzeniem okna")
  end)
end)

-- MP-04/3: binding Escape nie konsumuje klawisza przy izolowanym ui bez
-- interfejsu onRootKeydown, a zamknięcie omija brakujący windowCloseOrder.
test("binding Escape z izolowanym ui bez interfejsow zamyka normalnie", function()
  isolated(function()
    local u = newUi()
    u.onRootKeydown = nil
    u.windowCloseOrder = nil
    local host = newHost({ ui = u })
    host.open()
    yes(host.isOpen(), "panel otwarty")
    local escRecs = 0
    for _, rec in ipairs(stub.keys().registered) do
      if rec.keycode == mudlet.key.Escape then escRecs = escRecs + 1 end
    end
    eq(escRecs, 1, "bind Escape zarejestrowany przy otwarciu")
    local fired = stub.fireKey(mudlet.key.Escape, 0)
    eq(fired, 1, "binding odpalony, ale handler zwraca false")
    yes(host.isOpen(), "klawisz niekonsumowany bez interfejsu")
    host.close()
    no(host.isOpen(), "zamknięcie bez windowCloseOrder przechodzi")
    no(#called(u, "windowCloseOrder") > 0,
      "windowCloseOrder nie wywołany (brak interfejsu)")
  end)
end)

-- MP-04/3: rejestracja Escape odporna na brak/odmowę tempKey — każdy
-- składnik łańcucha or w ensureEscapeKey osiągalny z testu.
test("rejestracja Escape odporna na awarie tempKey", function()
  isolated(function()
    local variants = {
      { label = "tempKey rzuca", fn = function() error("brak tempKey") end },
      { label = "tempKey zwraca nil", fn = function() return nil end },
      { label = "tempKey zwraca false", fn = function() return false end },
    }
    for _, variant in ipairs(variants) do
      local host = newHost()
      local savedTempKey = tempKey
      _G.tempKey = variant.fn
      host.open()
      _G.tempKey = savedTempKey
      yes(host.isOpen(), variant.label .. ": panel otwarty")
      local escRecs = 0
      for _, rec in ipairs(stub.keys().registered) do
        if rec.keycode == mudlet.key.Escape then escRecs = escRecs + 1 end
      end
      eq(escRecs, 0, variant.label .. ": brak bindu Escape")
      host.teardown()
    end
  end)
end)

-- MP-06/1: pill „nowe poniżej" wg normy 1c (rp renderNewBelowFn
-- L3310-3317): widoczny też po zwykłym odsunięciu od dołu bez
-- nieprzeczytanych (wtedy sama strzalka, bez licznika); modale historii
-- w tym podglad glosowki i obrazu (rp historyModalOpenFn L3300-3305)
-- chowaja pill; klik = dol + zerowanie + spojny repaint
-- (rp onHistoryScrollFn L3747-3761).
test("pill „nowe poniżej” wg normy 1c: strzałka bez licznika po odsunięciu od dołu", function()
  isolated(function()
    local host, u = openedHost({ logic = richLogic() })
    local c = { name = "Alfa", history = { { dir = "in", text = "wpis" } },
      machine = {}, unseenCount = 3 }
    u.activeContact = c
    local top = 2
    _G.getScroll = function() return top end
    _G.getLineCount = function() return 10 end
    _G.getRowCount = function() return 5 end
    _G.scrollTo = function() return true end
    _G.enableScrollBar = function() return true end
    local function pillText()
      local echoes = stub.echoesOf("arkszeptPanel/hist/newbelow")
      return echoes[#echoes]
    end
    local function pillVisible()
      local w = stub.state().widgets.byName["arkszeptPanel/hist/newbelow"]
      return w ~= nil and w.visible ~= false
    end
    host.repaint()
    eq(pillText(), "v nowe poniżej 3", "nieprzeczytane: pelny tekst z licznikiem")

    c.unseenCount = 0
    host.repaint()
    eq(pillText(), "v nowe poniżej",
      "1c: odsuniecie od dolu bez nieprzeczytanych — sama strzalka")
    c.unseenCount = nil
    host.repaint()
    eq(pillText(), "v nowe poniżej",
      "1c: brak licznika (nil) — sama strzalka")
    eq(host.historyViewState().newBelow, true,
      "metryki 1c: widocznosc takze bez nieprzeczytanych")

    top = 5
    host.repaint()
    no(pillVisible(), "na dole bez nieprzeczytanych: brak paska")
    eq(host.historyViewState().newBelow, false,
      "na dole: metryki wylaczaja pasek")

    top = 2
    c.unseenCount = 2
    host.repaint()
    eq(pillText(), "v nowe poniżej 2", "pelny tekst przed podgladem")
    u.view.vosPreview = { duration = 1 }
    host.repaint()
    no(pillVisible(), "podglad glosowki: pasek schowany (norma modal)")
    u.view.vosPreview = nil
    u.view.iosPreview = { provisional = false }
    host.repaint()
    no(pillVisible(), "podglad obrazu: pasek schowany (norma modal)")
    u.view.iosPreview = nil
    host.repaint()
    eq(pillText(), "v nowe poniżej 2", "po zamknieciu podgladu pasek wraca")

    -- mock markRead odzwierciedla semantyke modelu (rp: scroll na dol
    -- przez adapter + zerowanie licznika); sam record() nie zeruje.
    function u.markRead(contact)
      u.calls[#u.calls + 1] = { name = "markRead", args = { contact } }
      if contact then contact.unseenCount = 0 end
      return true
    end
    c.unseenCount = 4
    top = 1
    host.repaint()
    yes(stub.click("arkszeptPanel/hist/newbelow"), "klik paska")
    eq(called(u, "markRead")[#called(u, "markRead")].args[1], c,
      "klik przechodzi przez model markRead")
    eq(c.unseenCount, 0, "klik zeruje nieprzeczytane")
    top = 5
    host.repaint()
    no(pillVisible(), "po kliku i zejsciu na dol: brak paska")
  end)
end)

-- MP-06/2: pozycja scrolla 1:1 z norma (rp atBottomFn L3253-3255 —
-- próg 48 px tlumaczony na jednostki natywne przez wysokosc wiersza
-- z geometrii konsoli; onHistoryScrollFn L3322-3331 — zejscie na dol
-- zeruje nieprzeczytane na granicy repaint, bo minikonsole nie ma
-- zdarzen scrolla, guard modala jak rp L3323; applyScrollForActive
-- L3276-3278 — przywrocona pozycja wyzej nowego dna domyka sie do
-- dolu i trwale zapisuje -1; W28-B2/W31.7 — powrot z modala nie gubi
-- recznej pozycji, w porcie strukturalnie: overlay nie podmienia
-- minikonsoli).
test("MP-06/2: scroll 48px, zero unseen na dole i powrót z modala", function()
  isolated(function()
    local host, u = openedHost({ logic = richLogic() })
    local c = { name = "Alfa", history = {}, machine = {}, unseenCount = 0 }
    u.activeContact = c
    local top, rows = 0, 100
    local stubLines = 1000
    _G.getScroll = function() return top end
    _G.getLineCount = function() return stubLines end
    _G.getRowCount = function() return rows end
    _G.scrollTo = function(_, target)
      if target then
        top = math.min(target, math.max(0, stubLines - rows))
      end
      return true
    end
    _G.enableScrollBar = function() return true end
    host.repaint()

    -- (a) próg 48 px: jeden drobny wiersz ponizej dna (~4 px) to dol
    top = 899 -- maxTop = 900
    eq(host.historyViewState().atBottom, true,
      "48px: odleglosc jednego wiersza ponizej progu liczy sie jako dol")

    -- (b) powyzej progu: jeden pelny wiersz wysokosci konsoli (>48 px)
    rows = 1
    top = 998 -- maxTop = 999
    eq(host.historyViewState().atBottom, false,
      "48px: odleglosc jednego wiersza konsoli (>48px) NIE jest dolem")
    rows = 100
    top = 0

    -- (c) zejscie na dol zeruje nieprzeczytane na granicy repaint
    c.unseenCount = 3
    top = 900
    host.repaint()
    eq(c.unseenCount, 0,
      "repaint przy dole zeruje nieprzeczytane (rp onHistoryScrollFn)")

    -- (d) guard modala: modal zastepujacy historie blokuje zerowanie
    c.unseenCount = 2
    top = 900
    u.view.settingsOpen = true
    host.repaint()
    eq(c.unseenCount, 2, "modal blokuje zerowanie (rp guard L3323)")
    u.view.settingsOpen = false
    host.repaint()
    eq(c.unseenCount, 0,
      "po zamknieciu modala zerowanie na dole znow dziala")

    -- (e) przywrocona pozycja wyzej nowego dna: domkniecie + zerowanie.
    -- Pierwszy odczyt liczby linii (capture) widzi szeroka historie,
    -- odczyt po przywroceniu juz waska — stub symuluje spadek maxTop
    -- w trakcie przemalowania.
    local lineReads = 0
    _G.getLineCount = function()
      lineReads = lineReads + 1
      if lineReads == 1 then return 1000 end
      stubLines = 500
      return 500
    end
    top = 700
    c.scrollTop = nil
    c.unseenCount = 4
    host.repaint()
    eq(c.scrollTop, -1,
      "przywrocenie ponad dno domyka sie i trwa jako -1 (rp L3276-3277)")
    eq(c.unseenCount, 0,
      "przywrocone zejscie na dol zeruje licznik (rp L3278)")
    _G.getLineCount = function() return stubLines end

    -- (f) powrot z modala nie gubi recznej pozycji (W28-B2/W31.7)
    stubLines = 1000
    rows = 100
    top = 300
    c.scrollTop = nil
    c.unseenCount = 0
    host.repaint()
    eq(c.scrollTop, 300, "pozycja poza dolem zapisana przed modalami")
    u.view.settingsOpen = true
    host.repaint()
    eq(c.scrollTop, 300, "podczas modala pozycja kontaktu zostaje")
    eq(top, 300, "overlay nie przewija minikonsoli")
    u.view.settingsOpen = false
    host.repaint()
    eq(top, 300, "powrot z modala nie przewija na dol")
    eq(c.scrollTop, 300, "powrot z modala przywraca reczna pozycje")

    -- (g) zamkniecie przy dole zeruje licznik bez repaint (capture w
    -- M.close) — observowalne dopiero bez przemalowania historii
    c.unseenCount = 5
    top = 900
    host.close()
    eq(c.unseenCount, 0,
      "zamkniecie przy dole zeruje licznik (capture w M.close)")

    -- (h) defensywne wejscie viewState: nil albo wynik nil daje pusty
    -- stan, ktory niczego nie blokuje — zerowanie na dole dziala dalej.
    -- Wywolanie przez M.close, bo repaint czyta viewState() jawnie.
    stubLines = 1000
    _G.getLineCount = function() return stubLines end
    rows = 100
    top = 900
    u.viewState = function() return nil end
    c.unseenCount = 6
    host.close()
    eq(c.unseenCount, 0,
      "viewState zwracajace nil: pusty stan nie blokuje zerowania")
    u.viewState = function() return u.view end
    host.open()
    u.viewState = nil
    c.unseenCount = 7
    host.close()
    eq(c.unseenCount, 0,
      "brak viewState: pusty stan nie blokuje zerowania")
    u.viewState = function() return u.view end
  end)
end)

test("martwy identyfikator dawnego PTT zostal usuniety strukturalnie", function()
  local file = assert(io.open(HOST_SOURCE, "rb"))
  local source = file:read("*a")
  file:close()
  no(string.find(source, "pttKeyId", 1, true),
    "osierocony identyfikator pttKeyId nadal istnieje")
end)

-- MP-06/3: dispatch bindu wg normy W3e — bramka otwarcia (rp panel.js:4452),
-- ignorowanie auto-powtórzeń (rp G2 ev.repeat; przesuwne okno 0,6 s, watchdog
-- D5 karmiony powtórzeniami), Escape podczas capture nie zamyka stosu warstw
-- (rp W2c), polityka zastrzeżonych klawiszy (rp voiceBindPolicyError
-- L4293-4303) w capture (status, capture trwa) i w applyVoiceBind (stare
-- bindy z prefs). Meta/AltGraph niewejściowe strukturalnie — dokumentacja
-- w WERYFIKACJACH.
test("MP-06/3: dispatch bindu — bramka otwarcia, debounce, Escape w capture, polityka", function()
  isolated(function()
    -- (a) zamkniety panel nie odpala bindu (rp if(!isOpen) return)
    local host, u = openedHost()
    u.voiceBind = { code = "V" }
    u.voicePtt = false
    eq(host.applyVoiceBind(), true)
    host.close()
    no(host.isOpen(), "panel zamkniety")
    stub.setClock(2000.0)
    eq(stub.fireKey(mudlet.key.V, 0), 1)
    eq(#called(u, "vosToggleRecording"), 0, "zamkniety panel blokuje bind")

    -- (b) tryb przełącznika: strumień auto-powtórzeń nie przełącza wielokrotnie
    host, u = openedHost()
    u.voiceBind = { code = "V" }
    u.voicePtt = false
    eq(host.applyVoiceBind(), true)
    stub.setClock(3000.0)
    stub.fireKey(mudlet.key.V, 0)
    eq(#called(u, "vosToggleRecording"), 1)
    for _ = 1, 16 do
      stub.advanceClock(0.03)
      stub.fireKey(mudlet.key.V, 0)
    end
    eq(#called(u, "vosToggleRecording"), 1,
      "auto-powtórzenia trzymanego klawisza bez efektu")
    stub.advanceClock(0.7)
    stub.fireKey(mudlet.key.V, 0)
    eq(#called(u, "vosToggleRecording"), 2,
      "swieze wcisniecie po oknie 0,6 s dziala")

    -- (b2) PTT: zjedzone powtórzenie nadal odświeża pttLastPress —
    -- cisza 0,45 s po ostatnim powtórzeniu nie zabija nagrania (D5)
    local function pttHost()
      local ui2 = newUi()
      ui2.voiceBind = { code = "V" }
      ui2.voicePtt, ui2.pttStart = true, true
      ui2.view.vosPttActive = true
      local h = newHost({ ui = ui2 })
      h.open()
      return h, ui2
    end
    host, u = pttHost()
    stub.setClock(4000.0)
    stub.fireKey(mudlet.key.V, 0)
    eq(#called(u, "vosPttDown"), 1)
    for _ = 1, 10 do
      stub.advanceClock(0.04)
      stub.fireKey(mudlet.key.V, 0)
    end
    stub.advanceClock(0.45)
    stub.runTimers()
    eq(#called(u, "vosPttUp"), 0,
      "powtórzenia żywią watchdog: cisza 0,45 s nie kończy PTT")
    stub.advanceClock(0.2)
    stub.runTimers()
    eq(#called(u, "vosPttUp"), 1, "cisza >0,5 s po ostatnim zdarzeniu kończy PTT")

    -- (c) Escape podczas capture: anuluje wyłącznie capture, stos nietknięty
    host, u = openedHost()
    u.voiceBind = { code = "V" }
    u.voicePtt = false
    eq(host.applyVoiceBind(), true)
    -- mock odzwierciedla stan capture za setVoiceBindCapture (jak model)
    u.setVoiceBindCapture = function(on)
      u.calls[#u.calls + 1] = { name = "setVoiceBindCapture", args = { on } }
      u.captureOn = on
      return true
    end
    local rootCalls = 0
    u.onRootKeydown = function()
      rootCalls = rootCalls + 1
      return false
    end
    eq(host.startVoiceBindCapture(), true)
    yes(u.voiceBindCapture(), "capture aktywny")
    eq(stub.fireKey(mudlet.key.Escape, 0), 2,
      "escape: handler MP-04/3 + slot wachlarza capture")
    no(u.voiceBindCapture(), "capture anulowany")
    eq(#called(u, "saveVoiceBind"), 0, "anulowanie bez zapisu")
    eq(rootCalls, 0, "Escape nie schodzi do stosu warstw podczas capture")
    stub.fireKey(mudlet.key.Escape, 0)
    eq(rootCalls, 1, "poza capture Escape przechodzi do stosu")

    -- (d) polityka interfejsu: zastrzeżone klawisze odrzucane ze statusem,
    -- capture trwa; dozwolony klawisz zapisuje normalnie
    _G.mudlet.key.Tab = 9
    _G.mudlet.key.Enter = 13
    _G.mudlet.key.NumpadEnter = 609
    _G.mudlet.key.Space = 32
    eq(host.startVoiceBindCapture(), true)
    local baseStatuses = #called(u, "setStatus")
    for _, name in ipairs({ "Tab", "Enter", "NumpadEnter", "Space" }) do
      eq(stub.fireKey(mudlet.key[name], 0), 1)
    end
    eq(#called(u, "saveVoiceBind"), 0, "zastrzeżone klawisze nie zapisują bindu")
    yes(u.voiceBindCapture(), "capture trwa po odrzuceniach")
    local statuses = called(u, "setStatus")
    eq(#statuses - baseStatuses, 4, "status dla każdego odrzucenia")
    eq(statuses[#statuses].args[1], "BIND_POLICY_INTERFACE",
      "tekst kanoniczny z UI_TEXTS")
    eq(stub.fireKey(mudlet.key.B, 0), 1)
    local saved = called(u, "saveVoiceBind")
    eq(saved[#saved].args[1].code, "B", "dozwolony klawisz zapisuje bind")
    no(u.voiceBindCapture(), "akceptacja kończy capture")

    -- (e) applyVoiceBind odmawia zastrzeżonego kodu z prefs (stare bindy)
    u.voiceBind = { code = "Tab" }
    eq(host.applyVoiceBind(), false, "polityka odrzuca zapisany zastrzeżony kod")
    u.voiceBind = { code = "V" }
    eq(host.applyVoiceBind(), true, "dozwolony kod przechodzi")

    -- (f) strażnik G-C short-circuit bez interfejsu voiceBindCapture
    -- (konwencja strażników opcjonalnych, jak dispatch MP-06/1): Escape
    -- normalnie schodzi do stosu warstw
    u.voiceBindCapture = nil
    stub.fireKey(mudlet.key.Escape, 0)
    eq(rootCalls, 2, "bez strażnika capture Escape schodzi do stosu")
  end)
end)

-- MP-06/4: fokus, klik poza oknem i geometria okna wg normy — blur zamyka
-- nagrywanie tylko przy otwartym panelu (rp onWinBlur L4699-4705,
-- bramka isOpen), outside-click (rp onDocPointerDown L4647) strukturalnie
-- niewykonalny w kliencie natywnym (klik w tlo nie generuje zdarzenia
-- dla okna userowego — ograniczenie fizyczne, dokumentacja w WERYFIKACJACH),
-- geometria 1:1 z W29 (rp L709-777): restore z prefs przed otwarciem,
-- clamp do viewportu na resize okna glownego, persist przy resize okna
-- uzytkownika i przy zamknieciu (odczyt getWindowGeometry, Mudlet 5.0+).
test("MP-06/4: blur bramkowany otwarciem i geometria okna 1:1 z norma", function()
  local WIN = "arkszeptPanel"
  local GEOM_KEY = "arkszept.win_geom"
  local function wipeGeom()
    if type(savePrefs) == "function" then savePrefs(GEOM_KEY, nil) end
  end
  local function geom()
    return type(loadPrefs) == "function" and loadPrefs(GEOM_KEY) or nil
  end
  local function lastWinCall(fn)
    local log = stub.state().widgets.log
    for i = #log, 1, -1 do
      local rec = log[i]
      if rec.fn == fn and rec.name == WIN then return rec end
    end
    return nil
  end
  local function countWinCalls(fn)
    local n = 0
    for _, rec in ipairs(stub.state().widgets.log) do
      if rec.fn == fn and rec.name == WIN then n = n + 1 end
    end
    return n
  end

  isolated(function()
    wipeGeom()

    -- (a) G-H1: blur przy zamknietym panelu bez efektu, przy otwartym
    -- konczy nagrywanie (rp bramka isOpen przed onWinBlur)
    local host, u = newHost()
    stub.emitEvent("sysProfileFocusChangeEvent", "profil", false)
    stub.emitEvent("sysApplicationFocusChangeEvent", "profil", false)
    eq(#called(u, "onWindowBlur"), 0, "blur przy zamknietym panelu bez efektu")
    host.open()
    stub.emitEvent("sysProfileFocusChangeEvent", "profil", false)
    eq(#called(u, "onWindowBlur"), 1, "blur przy otwartym panelu konczy nagrywanie")

    -- (b) G-J1: restore geometrii z prefs przed otwarciem okna
    -- (rp restore w buildzie, PRZED pierwszym layoutem)
    wipeGeom()
    savePrefs(GEOM_KEY, { w = 500, h = 400, x = 30, y = 50 })
    host, u = newHost()
    host.open()
    local rz = lastWinCall("resizeWindow")
    yes(rz, "resizeWindow dla okna panelu")
    eq(rz.w, 500, "restore: szerokosc z prefs")
    eq(rz.h, 400, "restore: wysokosc z prefs")
    local mv = lastWinCall("moveWindow")
    yes(mv, "moveWindow dla okna panelu")
    eq(mv.x, 30, "restore: x z prefs")
    eq(mv.y, 50, "restore: y z prefs")
    wipeGeom()

    -- (c) G-J1 strażnik: uszkodzony zapis (brak liczb) = fallback
    -- MP-09 F2 (#5): fallback = domyslny rozmiar normy W29 360x560
    -- (rp WIN_DEFAULT_W/H), wycentrowanie jak w porcie
    wipeGeom()
    savePrefs(GEOM_KEY, { w = "x" })
    host, u = newHost()
    host.open()
    rz = lastWinCall("resizeWindow")
    eq(rz.w, 360, "fallback: szerokosc domyslna normy")
    eq(rz.h, 560, "fallback: wysokosc domyslna normy")
    mv = lastWinCall("moveWindow")
    eq(mv.x, 420, "fallback: wycentrowanie")
    eq(mv.y, 40, "fallback: y normy")
    wipeGeom()

    -- (d) G-J2: clamp do viewportu na resize okna glownego
    -- (rp clampWindowToViewport na resize); ruch API tylko przy zmianie.
    -- MP-09 F2 (#5): domyslne okno normy 360x560 na (420,40); viewport
    -- 500x400 daje w=min(500,360)=360, h=400, x=min(420,500-360)=140,
    -- y=min(40,400-400)=0
    host, u = openedHost()
    local cfg = stub.state().config
    cfg.mainW, cfg.mainH = 500, 400
    stub.emitEvent("sysWindowResizeEvent")
    rz = lastWinCall("resizeWindow")
    eq(rz.w, 360, "clamp: szerokosc do viewportu")
    eq(rz.h, 400, "clamp: wysokosc do viewportu")
    mv = lastWinCall("moveWindow")
    eq(mv.x, 140, "clamp: x do viewportu")
    eq(mv.y, 0, "clamp: y do viewportu")
    local moves = countWinCalls("moveWindow")
    cfg.mainW, cfg.mainH = 2000, 1200
    stub.emitEvent("sysWindowResizeEvent")
    eq(countWinCalls("moveWindow"), moves, "resize bez zmiany geometrii bez ruchu API")
    -- MP-09 F2: zawezenie viewportu ponizej szerokosci okna zmienia
    -- wylacznie szerokosc — wewnetrzny or w clampie wykonuje
    -- short-circuit (pokrycie galezi; wysokosc i y nietknięte)
    -- (stan geometrii po krokach powyzej: 360x400@(140,0) — h=400 z
    -- viewportu 500x400; zwężenie do 300 zmienia wylacznie szerokosc)
    cfg.mainW, cfg.mainH = 300, 800
    stub.emitEvent("sysWindowResizeEvent")
    rz = lastWinCall("resizeWindow")
    eq(rz.w, 300, "clamp: szerokosc ponizej okna")
    eq(rz.h, 400, "wysokosc bez zmiany przy zwężeniu")
    mv = lastWinCall("moveWindow")
    eq(mv.x, 0, "clamp: x przy zerowym luzie viewportu")
    eq(mv.y, 0, "y nietkniety przy zwężeniu")
    cfg.mainW, cfg.mainH = 1200, 800

    -- (e) G-J4: resize okna uzytkownika aktualizuje stan i persistuje;
    -- guard innego okna oraz momentu przed utworzeniem okna
    wipeGeom()
    host, u = newHost()
    stub.emitEvent("sysUserWindowResizeEvent", "ev", 700, 600, WIN)
    eq(geom(), nil, "resize przed utworzeniem okna ignorowany")
    host.open()
    wipeGeom()
    stub.emitEvent("sysUserWindowResizeEvent", "ev", 700, 600, WIN)
    local g = geom()
    yes(type(g) == "table", "persist po resize okna uzytkownika")
    eq(g.w, 700, "persist: szerokosc")
    eq(g.h, 600, "persist: wysokosc")
    stub.emitEvent("sysUserWindowResizeEvent", "ev", 800, 700, "inneOkno")
    g = geom()
    eq(g.w, 700, "resize innego okna bez wplywu")
    wipeGeom()

    -- (f) G-J3: persist geometrii odczytanej getWindowGeometry przy
    -- zamknieciu (rp saveWinGeom po dragu); guard braku API i odmowy
    host, u = openedHost()
    _G.getWindowGeometry = function(name)
      if name == WIN then return 45, 55, 640, 480 end
    end
    wipeGeom()
    host.close()
    g = geom()
    yes(type(g) == "table", "persist geometrii przy zamknieciu")
    eq(g.x, 45, "persist: x z geometrii")
    eq(g.y, 55, "persist: y z geometrii")
    eq(g.w, 640, "persist: szerokosc z geometrii")
    eq(g.h, 480, "persist: wysokosc z geometrii")

    host, u = openedHost()
    _G.getWindowGeometry = nil
    wipeGeom()
    host.close()
    eq(geom(), nil, "brak getWindowGeometry: zamkniecie bez zapisu")

    host, u = openedHost()
    _G.getWindowGeometry = function() return nil, "brak okna" end
    wipeGeom()
    host.close()
    eq(geom(), nil, "odmowa odczytu: zamkniecie bez zapisu")
    wipeGeom()

    -- (g) strażniki G-J4: nie-liczbowe wymiary (short-circuit), wymiary
    -- niepozytywne (false), brak savePrefs (bez zapisu, bez bledu) oraz
    -- resize przy zamknietym panelu (repaint tylko przy otwartym)
    host, u = openedHost()
    stub.emitEvent("sysUserWindowResizeEvent", "ev", 700, 600, WIN)
    local g2 = geom()
    yes(type(g2) == "table", "stan bazowy persistu")
    eq(g2.w, 700, "stan bazowy: szerokosc")
    eq(g2.h, 600, "stan bazowy: wysokosc")
    stub.emitEvent("sysUserWindowResizeEvent", "ev", "x", "y", WIN)
    g2 = geom()
    eq(g2.w, 700, "nie-liczbowe wymiary: stan bez zmian (w)")
    eq(g2.h, 600, "nie-liczbowe wymiary: stan bez zmian (h)")
    stub.emitEvent("sysUserWindowResizeEvent", "ev", -5, -3, WIN)
    g2 = geom()
    eq(g2.w, 700, "wymiary niepozytywne: stan bez zmian (w)")
    eq(g2.h, 600, "wymiary niepozytywne: stan bez zmian (h)")
    local savedSavePrefs = savePrefs
    _G.savePrefs = nil
    stub.emitEvent("sysUserWindowResizeEvent", "ev", 650, 550, WIN)
    _G.savePrefs = savedSavePrefs
    g2 = geom()
    eq(g2.w, 700, "brak savePrefs: persist pominiety")
    eq(g2.h, 600, "brak savePrefs: wysokosc bez zmian")
    host.close()
    local logCount = #stub.state().widgets.log
    stub.emitEvent("sysUserWindowResizeEvent", "ev", 640, 480, WIN)
    eq(#stub.state().widgets.log, logCount,
      "resize przy zamknietym panelu: repaint pominiety")
    wipeGeom()
  end)
end)

-- MP-06/5: zdarzenia scrolla historii w czasie rzeczywistym. Norma rp
-- onHistoryScrollFn L3322-3331 wykonuje kontrakt przy KAZDYM evencie
-- scrolla: zapis pozycji kontaktu, zejscie na dol zeruje nieprzeczytane,
-- guard modala L3323. Minikonsole nie ma zdarzen scrolla — plan
-- PLAN-FALE.md przewiduje wlasna natywna warstwe zdarzeniowa: wheel
-- callback na konsoli (wiki Mudleta: setLabelWheelCallback dziala na
-- label/console, event.angleDeltaY) plus obserwator pollingowy dla
-- pozostalych zrodel pozycji (pasek scrolla). Pill odswieza repaintem
-- przy zmianie stanu dolka.
test("MP-06/5: zdarzenia scrolla historii na wheelu i obserwatorze", function()
  isolated(function()
    local host, u = openedHost({ logic = richLogic() })
    local WIN = "arkszeptPanel"
    local CONS = WIN .. "/hist/console"

    -- (a) otwarcie uruchamia obserwatora, zamkniecie zabija, ponowne
    -- otwarcie restartuje; tik bez konsoli historii jest bezbolesny
    eq(#stub.state().widgets.timers, 1,
      "otwarcie panelu uruchamia obserwatora scrolla")
    stub.runTimers()
    eq(#stub.state().widgets.timers, 1,
      "tik bez konsoli historii: obserwator rearowany bez bledu")
    host.open()
    eq(#stub.state().widgets.timers, 1,
      "ponowne otwarcie z zywym obserwatorem: bez duplikatu")
    local killedTimers = {}
    _G.killTimer = function(id)
      killedTimers[#killedTimers + 1] = id
      stub.state().widgets.timers[id] = nil
    end
    host.close()
    eq(#killedTimers, 1, "zamkniecie zabija obserwatora")
    eq(#stub.state().widgets.timers, 0, "kolejka timerow pusta po zamknieciu")
    host.open()
    eq(#stub.state().widgets.timers, 1, "ponowne otwarcie restartuje obserwatora")

    -- powierzchnia natywna historii (wzorzec mockow MP-06/2)
    local c = { name = "Alfa", history = {}, machine = {}, unseenCount = 0 }
    u.activeContact = c
    -- rows=10: wiersz ~30 px, wiec krok kola 3 linie (~90 px) wyraznie
    -- przekracza prog 48 px — odjazd od dolu jest wykrywalny (rp atBottom)
    local top, rows, lines = 0, 10, 1000
    local maxTop = function() return math.max(0, lines - rows) end
    _G.getScroll = function() return top end
    _G.getLineCount = function() return lines end
    _G.getRowCount = function() return rows end
    _G.scrollTo = function(_, target)
      if target then
        top = math.min(target, maxTop())
      else
        -- natywne scrollTo(cons) bez celu = dol bufora
        top = maxTop()
      end
      return true
    end
    local ups, downs = 0, 0
    _G.scrollUp = function(_, step)
      ups = ups + 1
      top = math.max(0, top - (step or 1))
    end
    _G.scrollDown = function(_, step)
      downs = downs + 1
      top = math.min(maxTop(), top + (step or 1))
    end
    _G.enableScrollBar = function() return true end
    host.repaint()
    eq(top, maxTop(), "przywrocenie pustej pozycji staje na dole bufora")

    local function consClears()
      local n = 0
      for _, entry in ipairs(stub.state().widgets.log) do
        if entry.fn == "clearWindow" and entry.name == CONS then
          n = n + 1
        end
      end
      return n
    end

    -- (b) wheel callback na konsoli: kierunek, krok 3 linie, odrzucenie
    -- pustego/nie-liczbowego delty
    local rec = stub.state().widgets.wheels[CONS]
    yes(rec and rec.fn, "wheel callback zarejestrowany na konsoli historii")
    rec.fn({ angleDeltaY = 120 })
    eq(ups, 1, "kolo w gore: przewiniecie w gore")
    eq(top, maxTop() - 3, "krok kola: 3 linie w gore")
    rec.fn({ angleDeltaY = -120 })
    eq(downs, 1, "kolo w dol: przewiniecie w dol")
    eq(top, maxTop(), "krok kola: 3 linie w dol")
    ups, downs = 0, 0
    rec.fn({ angleDeltaY = 0 })
    rec.fn({})
    rec.fn(nil)
    eq(ups + downs, 0, "pusta delta i brak eventu: bez przewijania")

    -- (c) kontrakt evencia 1:1 z norma: zapis pozycji, zejscie na dol
    -- zeruje nieprzeczytane, bez zmiany stanu dolka bez repaintu (pill)
    local clearsBefore = consClears()
    c.unseenCount = 3
    top = maxTop()
    rec.fn({ angleDeltaY = -120 })
    eq(top, maxTop(), "wheel w dol na dole: bufor stoi")
    eq(c.unseenCount, 0,
      "event na dole zeruje nieprzeczytane (rp onHistoryScrollFn)")
    eq(c.scrollTop, -1, "pozycja na dole utrwalana jako -1")
    eq(consClears(), clearsBefore,
      "event bez zmiany stanu dolka: bez repaintu")
    -- norma zeruje licznik przy kazdym evencie na dole — takze gdy
    -- pozycja sie nie zmienila (wheel w dol siedzac na dole)
    c.unseenCount = 3
    rec.fn({ angleDeltaY = -120 })
    eq(c.unseenCount, 0,
      "event na dole zeruje licznik takze bez zmiany pozycji")
    rec.fn({ angleDeltaY = -120 })
    eq(c.unseenCount, 0, "event na dole z pustym licznikiem: bez zmian")
    -- licznik nil: fallback normy liczy zero bez zerowania (rp L3328)
    c.unseenCount = nil
    rec.fn({ angleDeltaY = -120 })
    eq(c.unseenCount, nil, "event na dole z nil licznikiem: fallback bez zerowania")
    eq(c.scrollTop, -1, "event na dole z nil licznikiem: pozycja utrwalona")
    c.unseenCount = 0

    -- (d) kazdy event zapisuje pozycje; zmiana stanu dolka odpala
    -- repaint (odswiezenie pilla)
    clearsBefore = consClears()
    rec.fn({ angleDeltaY = 120 })
    eq(top, maxTop() - 3, "odjazd od dolu o krok kola")
    eq(c.scrollTop, maxTop() - 3,
      "kazdy event zapisuje pozycje kontaktu (rp L3326)")
    yes(consClears() > clearsBefore,
      "zmiana stanu dolka: repaint odswieza pill")
    -- schodki kola w gore skladaja sie na zapis bez konca bufora
    rec.fn({ angleDeltaY = 120 })
    eq(c.scrollTop, maxTop() - 6, "kolejny event: pozycja skumulowana")

    -- (e) guard modala: jak rp L3323 event scrolla nie zapisuje pozycji
    c.scrollTop = 984
    u.view.settingsOpen = true
    rec.fn({ angleDeltaY = 120 })
    eq(c.scrollTop, 984, "modal: event scrolla nie zapisuje pozycji")
    u.view.settingsOpen = false

    -- (f) obserwator pollingowy wykrywa zmiane pozycji bez wheela
    -- (np. przeciagniecie paska scrolla); rearma sie; bez zmiany
    -- stanu dolka bez repaintu
    top = 500
    local clearsPoll = consClears()
    stub.runTimers()
    eq(c.scrollTop, 500,
      "obserwator wykrywa zmiane pozycji i zapisuje ja")
    eq(consClears(), clearsPoll,
      "tik bez zmiany stanu dolka: bez repaintu")
    eq(#stub.state().widgets.timers, 1, "obserwator rearowany po tiku")
    stub.runTimers()
    eq(consClears(), clearsPoll, "drugi tik bez zmiany: nadal bez repaintu")

    -- (g) zamkniecie zatrzymuje obserwatora; wheel przy zamknietym
    -- panelu nie przewija (w www zdarzen nie ma przy ukrytym oknie)
    _G.killTimer = nil
    top = 500
    host.close()
    local posClosed = c.scrollTop
    top = 400
    stub.runTimers()
    eq(c.scrollTop, posClosed, "martwy obserwator nie obsluguje zdarzen po zamknieciu")
    eq(#stub.state().widgets.timers, 0, "martwy tik nie rearma: kolejka pusta")
    local upsBeforeClose = ups
    stub.state().widgets.wheels[CONS].fn({ angleDeltaY = 120 })
    eq(ups, upsBeforeClose, "zamkniety panel: wheel bez przewijania")
    _G.killTimer = function(id)
      killedTimers[#killedTimers + 1] = id
      stub.state().widgets.timers[id] = nil
    end

    -- (h) strazniki defensywne warstwy zdarzeniowej
    host.open()
    u.activeContact = c
    -- repaint w open utrwalil pozycje z (g) — dalsze asercje sa wzgledne
    local posAfterOpen = c.scrollTop
    local savedGetScroll = _G.getScroll
    _G.getScroll = nil
    host.historyScrollEvent()
    eq(c.scrollTop, posAfterOpen, "event bez metryk: bez zmian")
    _G.getScroll = savedGetScroll
    u.activeContact = nil
    top = 600
    host.historyScrollEvent()
    u.activeContact = c
    eq(c.scrollTop, posAfterOpen, "event bez aktywnego kontaktu: zapis pominiety")
    _G.getScroll = function() return "zle" end
    stub.runTimers()
    eq(#stub.state().widgets.timers, 1,
      "tik z nieczytelnymi metrykami: rearowany, bez bledu")
    _G.getScroll = savedGetScroll
    local savedTempTimer = _G.tempTimer
    _G.tempTimer = nil
    host.close()
    host.open()
    eq(#stub.state().widgets.timers, 0,
      "brak tempTimer: obserwator nie startuje, bez bledu")
    _G.tempTimer = savedTempTimer
    host.close()
    host.open()
    local savedWheelCb = _G.setLabelWheelCallback
    _G.setLabelWheelCallback = nil
    host.repaint()
    _G.setLabelWheelCallback = savedWheelCb
    local savedUp, savedDown = _G.scrollUp, _G.scrollDown
    _G.scrollUp, _G.scrollDown = nil, nil
    top = 700
    stub.state().widgets.wheels[CONS].fn({ angleDeltaY = 120 })
    eq(c.scrollTop, 700,
      "brak API przewijania: event zapisuje biezaca pozycje")
    stub.state().widgets.wheels[CONS].fn({ angleDeltaY = -120 })
    _G.scrollUp, _G.scrollDown = savedUp, savedDown
    eq(c.scrollTop, 700, "brak scrollDown: kolo w dol bez bledu")

    -- (i) swiezy host: pierwsze malowanie bez odczytu scrolla zostawia
    -- kalibracje pusta — pierwszy tik z metrykami wykonuje kontrakt
    -- (galaz bez poprzedniego stanu) i zapisuje pozycje kontaktu
    _G.getScroll = nil
    local host2, u2 = openedHost({ logic = richLogic() })
    local c2 = { name = "Beta", history = {}, machine = {}, unseenCount = 0 }
    u2.activeContact = c2
    host2.repaint()
    _G.getScroll = savedGetScroll
    top = 0
    stub.runTimers()
    eq(c2.scrollTop, 0,
      "tik bez kalibracji: kontrakt wykonany, pozycja zapisana")
    eq(c2.unseenCount, 0, "tik bez kalibracji: stan dolka bez zmian")
    host2.close()
    host.close()
  end)
end)

test("hook odliczania IoS: repaint przy otwartym, spokoj przy zamknietym, brak logiki nie blokuje attach", function()
  -- (1) attach uzbraja logic.onIosCooldownChanged na instancji logiki;
  -- wywolanie hooka przy otwartym panelu robi repaint (galaz true),
  -- przy zamknietym jest bezczynne (galaz false)
  isolated(function()
    local logic = { loadTtlSec = function() return nil end }
    local host = openedHost({ logic = logic })
    eq(type(logic.onIosCooldownChanged), "function",
      "attach uzbraja hook onIosCooldownChanged na instancji logiki")
    yes(host.isOpen(), "panel otwarty przed hookiem")
    logic.onIosCooldownChanged()
    yes(host.isOpen(), "hook przy otwartym: repaint bez zmiany stanu")
    host.close()
    no(host.isOpen(), "panel zamkniety")
    logic.onIosCooldownChanged()
    no(host.isOpen(), "hook przy zamknietym nie otwiera panelu")
  end)
  -- (2) brak modulu logiki: attach przechodzi, hook nieuzbrajany
  -- (galaz lgCd == nil nie zglasza bledu)
  isolated(function()
    stub.install()
    _G.arkszept = { crypto = {} }
    local u = newUi()
    package.loaded["arkszept.ui"] = nil
    package.loaded["arkszept.host"] = nil
    package.loaded["arkszept.logic"] = nil
    package.preload["arkszept.ui"] = function() return u end
    package.preload["arkszept.logic"] = function() error("brak logiki") end
    package.preload["arkszept.transport"] = function() return {} end
    package.preload["arkszept.ios_preview"] = function()
      return { IOS_TEXTS = u.IOS_TEXTS }
    end
    local host = assert(loadfile(HOST_SOURCE))()
    eq(host.attach(), true, "attach bez logiki przechodzi (hook opcjonalny)")
  end)
end)

return function()
  for _, item in ipairs(tests) do item.fn() end
  print("HOST BOUNDARIES OK: " .. #tests .. " grup")
end
