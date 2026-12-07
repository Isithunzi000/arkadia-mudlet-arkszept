-- Testy MP-05/2 — wskaźnik nagrywania VoS i etykieta bindu PTT (host.lua).
-- MP-HOST-005: natywny wskaźnik ma czerwoną kropkę i czas bez dodatkowej
-- etykiety (norma: www panel recBar = rec-dot + rec-time "m:ss";
-- UI-MUDLET.md UI-D11: elapsed-time label odświeżany tempTimerem).
-- MP-HOST-006: natywny przycisk PTT pokazuje aktualny bind z prefów
-- (formatVoiceBind(loadVoiceBind()), "brak" gdy brak zapisu), nie sztywne
-- F5 (norma: www panel openSettings "Aktualny: " + formatVoiceBind(...)).
-- Runner: tests/lua/run.lua.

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
  function u.renderShield(c) return c.shieldIcon or "lock-open", c.shieldTip or "tarcza" end
  function u.renderBanner(c) return c.banner end
  function u.contactPreview(c) return c.preview or "" end
  function u.isSessionActive(c) return c.sessionActive == true end
  function u.loadVoiceBind() return u.voiceBind end
  function u.loadVoicePtt() return u.voicePtt end
  function u.loadVoiceAutoplay() return u.voiceAutoplay end
  function u.loadEnterSends() return u.enterSends end
  -- kontrakt produkcyjny ui.lua: nil -> "brak"; etykieta z testu inaczej
  function u.formatVoiceBind(b) return b and (b.label or b.code) or "brak" end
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

local function openedHost(options)
  options = options or {}
  stub.install()
  _G.arkszept = { crypto = {} }
  local u = options.ui or newUi()
  local host = loadHost(u, options.logic)
  if options.attach ~= false then eq(host.attach(), true, "attach") end
  host.open()
  yes(host.isOpen(), "panel otwarty")
  return host, u
end

local MIC = "arkszeptPanel/comp/mic"
local STATUS = "arkszeptPanel/vos/status"

-- biezacy tekst labela: host maluje przez echo(), stub zbiera wpisy
local function labelText(name)
  local echoes = stub.echoesOf(name)
  return echoes[#echoes]
end

-- --- MP-HOST-006: przycisk PTT pokazuje aktualny bind ---
test("MP-HOST-006: etykieta i tooltip przycisku pokazuja aktualny bind", function()
  isolated(function()
    local host, u = openedHost()
    local c = { name = "Alfa", bearer = "szept", history = {}, machine = {} }
    u.activeContact, u.contacts = c, { c }

    u.voicePtt = true
    u.voiceBind = { code = "KeyG", ctrl = true, label = "CTRL+G" }
    host.repaint()
    eq(labelText(MIC), "PTT CTRL+G",
      "etykieta z biezacego bindu")
    eq(stub.state().widgets.tooltips[MIC],
      "Mysz przełącza nagrywanie; CTRL+G działa jako push-to-talk",
      "tooltip z biezacego bindu")

    u.voiceBind = { code = "KeyF5", label = "F5" }
    host.repaint()
    eq(labelText(MIC), "PTT F5",
      "F5 tylko gdy taki jest zapisany bind")

    u.voiceBind = { code = "Digit5", label = "5" }
    host.repaint()
    eq(labelText(MIC), "PTT 5",
      "etykieta bez sztywnego F5")
    no(string.find(labelText(MIC), "F5", 1, true),
      "brak sztywnego F5 przy innym bindzie")
    eq(stub.state().widgets.tooltips[MIC],
      "Mysz przełącza nagrywanie; 5 działa jako push-to-talk",
      "tooltip bez sztywnego F5")

    u.voiceBind = nil
    host.repaint()
    eq(labelText(MIC), "PTT brak",
      "brak bindu jak w normie: brak")

    u.voicePtt = false
    host.repaint()
    eq(labelText(MIC), "🎙 Mikrofon",
      "tryb przełącznika bez zmian")
  end)
end)

-- --- MP-HOST-005: wskaźnik = kropka + czas, bez etykiety ---
test("MP-HOST-005: wskaznik nagrywania to kropka i czas bez etykiety", function()
  isolated(function()
    local host, u = openedHost()
    local c = { name = "Alfa", bearer = "szept", history = {}, machine = {} }
    u.activeContact, u.contacts = c, { c }
    host.repaint()

    eq(labelText(STATUS),
      "VoS: podgląd przed wysyłką", "status spoczynkowy bez nagrywania")

    u.view.vosRecording = true
    host.repaint()
    local text = labelText(STATUS)
    yes(string.match(text, "^● %d+:%d%d$"),
      "wskaźnik to kropka i czas m:ss, jest: " .. tostring(text))
    no(string.find(text, "Nagrywanie", 1, true),
      "wskaźnik bez dodatkowej etykiety")
    eq(stub.state().widgets.tooltips[STATUS], text,
      "tooltip wskaźnika bez etykiety")

    local timerCount = #stub.state().widgets.timers
    host.repaint()
    eq(#stub.state().widgets.timers, timerCount,
      "timer odświeżania nie jest duplikowany")
    stub.runTimers()
    local after = labelText(STATUS)
    yes(string.match(after, "^● %d+:%d%d$"),
      "odświeżenie przez timer zachowuje format, jest: " .. tostring(after))
    yes(#stub.state().widgets.timers > 0,
      "aktywne nagrywanie planuje kolejny odczyt")

    u.view.vosRecording = false
    host.repaint()
    eq(labelText(STATUS),
      "VoS: podgląd przed wysyłką", "status wraca po zakończeniu")
  end)
end)

-- --- Negatywna strukturalna: źródło bez sztywnych napisów ---
test("MP-HOST-005/006: zrodlo hosta bez sztywnego F5 i etykiety nagrywania",
  function()
    local f = assert(io.open(HOST_SOURCE, "rb"))
    local source = f:read("*a")
    f:close()
    no(string.find(source, '"PTT F5"', 1, true),
      "osierocony literal PTT F5 nadal istnieje")
    no(string.find(source, "F5 działa jako push-to-talk", 1, true),
      "osierocony tooltip ze sztywnym F5 nadal istnieje")
    no(string.find(source, "● Nagrywanie", 1, true),
      "osierocona etykieta wskaznika nadal istnieje")
  end)

return function()
  for _, item in ipairs(tests) do item.fn() end
  print("HOST VOS BIND OK: " .. #tests .. " grup")
end
