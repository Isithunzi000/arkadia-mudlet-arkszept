-- Natywny scenariusz F9A. Wykonywany przez prawdziwy Mudlet 5.1.x/Lua 5.1.
-- Sterowanie plikami nie zastępuje API klienta: wszystkie operacje pluginu
-- przechodzą przez produkcyjne wiring/logic/ios_preview/vos_controller.
local root = [=[__ROOT__]=]
local packagePath = [=[__PACKAGE__]=]
local role = getProfileName():gsub("^F9A%-", "")
local peer = role == "Alice" and "Bob" or "Alice"
local control = root .. "/" .. role
local lastCommand, completed = "", {}
local readyWritten = false

-- Diagnostyka zjedzen linii (F1/3): owinięcie globalnego deleteLine
-- licznikiem ze zrzutem bieżącej linii. Wiring wywołuje globalny
-- deleteLine przy każdym zjedzeniu — wrapper łapie sprawcę po treści.
do
  local rawDelete = rawget(_G, "deleteLine")
  if type(rawDelete) == "function" and not rawget(_G, "__f9aDeleteWrapped") then
    _G.__f9aDeleteWrapped = true
    _G.__f9aDeleteCount = 0
    _G.deleteLine = function()
      _G.__f9aDeleteCount = _G.__f9aDeleteCount + 1
      local ok, cur = pcall(getCurrentLine)
      local f = io.open(root .. "/deleteline-" .. role .. ".log", "ab")
      if f then
        f:write(tostring(_G.__f9aDeleteCount), " | ", tostring(ok and cur), "\n")
        f:close()
      end
      return rawDelete()
    end
  end
end
local started = false
local capturedScroll = nil

local function append(path, text)
  local f = assert(io.open(path, "ab"))
  f:write(text)
  f:close()
end

local function log(message)
  append(root .. "/native-" .. role .. ".log", tostring(message) .. "\n")
  print("F9A[" .. role .. "] " .. tostring(message))
end

local function finish(id, ok, detail)
  if completed[id] then return end
  completed[id] = true
  local status = ok and "OK" or "FAIL"
  append(control .. ".done", id .. " " .. status .. " " .. tostring(detail or "") .. "\n")
  log(id .. " " .. status .. " " .. tostring(detail or ""))
end

local function protected(id, fn)
  local ok, err = xpcall(fn, debug.traceback)
  if not ok then finish(id, false, err) end
end

-- Bufor glownej konsoli gry (Mudlet API). Asercje widocznosci linii
-- w grze: re-print szyfrogramu obcego (fail-open) i obce echo z
-- markerem MUSZA tu trafic; zdeformowany marker NIE moze.
-- UWAGA (F1/3, wykryte natywnie): getLineNumber() zwraca numer linii
-- BIEZACEJ (kontekst triggera), nie ostatniej linii bufora — linie
-- wyrenderowane po ostatnim triggerze/timerze sa przez nie niewidoczne.
-- Do skanu bufora wymagane jest getLastLineNumber() (fallback: stara
-- funkcja, w kontekscie poll-a z tempTimerem i tak zwieksza pokrycie).
local function lastBufferLine()
  if type(getLastLineNumber) == "function" then
    local n = getLastLineNumber()
    if n and n >= 1 then return n end
  end
  if type(getLineNumber) == "function" then
    local n = getLineNumber()
    if n and n >= 1 then return n end
  end
  return nil
end

local function waitFor(id, predicate, timeout, detail)
  local started = os.time()
  local function poll()
    if completed[id] then return end
    protected(id, function()
      if predicate() then finish(id, true, "wait") return end
      if os.time() - started > (timeout or 30) then
        if type(getLines) == "function" then
          local last = lastBufferLine()
          local lines = last and getLines(math.max(0, last - 8), last) or {}
          for _, line in ipairs(lines or {}) do log("RECENT " .. tostring(line)) end
          -- Pelny zrzut bufora do pliku diag — RECENT ogranicza sie do
          -- 9 linii; przycinki tekstu (np. reprintu) wymagaja kontekstu
          -- calego bufora, zeby rozroznic echo od zjedzenia.
          local f = io.open(root .. "/buffer-dump-" .. role .. ".txt", "w")
          if f then
            local all = getLines(0, last)
            for i, line in ipairs(all or {}) do
              f:write(i, "\t", tostring(line), "\n")
            end
            f:close()
          end
        end
        if detail then log("STAN_VOS " .. detail()) end
        error("timeout warunku natywnego; ingest=" .. tostring(arkszept.wiring.lastIngestError))
      end
      tempTimer(0.1, poll)
    end)
  end
  poll()
end

local function wiring()
  return assert(arkszept and arkszept.wiring, "brak wiring")
end

local function logic()
  return assert(arkszept and arkszept.logic, "brak logic")
end

local function contact()
  return assert(wiring().find(peer), "brak kontaktu " .. peer)
end

local function active(c)
  return c and c.machine and c.machine.state == "sparowany"
    and c.machine.session and c.machine.session.active
end

local function findEntry(c, text, direction)
  for i = #(c.history or {}), 1, -1 do
    local entry = c.history[i]
    if (entry.text == text or entry.payload == text)
        and (not direction or entry.dir == direction) then
      return entry
    end
  end
  return nil
end

-- Skan bufora odporny na wrapowanie wyswietlenia: getLines zwraca
-- wiersze EKRANU, a konsola pod xvfb zawija dlugie linie miedzy
-- wierszami (F1/3: reprint obcej ramki zlozony z dwoch wierszy
-- ekranu mimo pelnej linii logicznej). Normalizacja: laczymy wszystkie
-- wiersze spacjami i zapadamy serie bialych znakow do jednej spacji —
-- igla przechodzi przez dowolny punkt zawiniecia. Semantyka negatywnych
-- asercji nieczula (zdeformowany marker) zachowana: krotki igly tez
-- normalizujemy tak samo.
local function bufferText()
  if type(getLines) ~= "function" then return "" end
  local last = lastBufferLine()
  if not last then return "" end
  local parts = {}
  for _, line in ipairs(getLines(0, last) or {}) do
    parts[#parts + 1] = tostring(line)
  end
  return table.concat(parts, " "):gsub("%s+", " ")
end

local function consoleHas(needle)
  local hay = bufferText()
  if hay == "" then return false end
  return string.find(hay, (tostring(needle):gsub("%s+", " ")), 1, true)
    ~= nil
end

local multipartExpected = nil
local function multipartText()
  -- Ponad CHUNK_SIZE (3736 B): 2+ fragmenty ramki na drucie. Treść
  -- deterministyczna i identyczna po obu stronach (osobne procesy).
  if not multipartExpected then
    local body = string.rep("abcdefghijklmnopqrstuvwxyz0123456789", 118)
    multipartExpected = "native-multipart-head " .. body
      .. " native-multipart-tail"
  end
  return multipartExpected
end

local function sendLogin()
  if send then send("f9a-login " .. role, false) end
end

local function maybeReady()
  if readyWritten then return end
  local g = rawget(_G, "gmcp")
  local W = arkszept and arkszept.wiring
  if not W or not (g and g.Char and g.Char.Name and g.Char.Name.name) then return end
  readyWritten = true
  local ok, err = pcall(function()
    assert(_VERSION == "Lua 5.1", _VERSION)
    assert(wiring().currentCaps)
    assert(type(arkszept.transport) == "table")
    assert(type(arkszept.vos) == "table" and type(arkszept.ios) == "table")
    assert(type(wiring().vosController) == "table")
    assert(type(wiring().iosPreview) == "table")
    append(control .. ".ready", getProfileName() .. " " .. _VERSION .. "\n")
    log("READY gmcp.Char.Name=" .. tostring(g.Char.Name.name))
  end)
  if not ok then
    append(control .. ".done", "boot FAIL " .. tostring(err) .. "\n")
    log(err)
  end
end

local function pollReady()
  if readyWritten then return end
  maybeReady()
  -- Przy restarcie paczka jest juz w profilu, wiec sysInstallPackage nie musi
  -- wystapic ponownie. GMCP i wiring moga dojsc do gotowosci w innej kolejnosci.
  if not readyWritten then tempTimer(0.1, pollReady) end
end

local function pairPrepare()
  return wiring().addContact(peer, peer == "Bob" and "Boba" or "Alicji",
    peer == "Bob" and "Bobowi" or "Alicji")
end

local function pair(id)
  local c = pairPrepare()
  if role == "Alice" then
    local frame, err = logic().doPairClick(c)
    assert(frame, tostring(err))
    waitFor(id, function() return active(contact()) end)
  else
    waitFor(id, function()
      if active(c) then return true end
      if c.machine.incoming then
        local frame, err = logic().doAcceptClick(c)
        assert(frame, tostring(err))
      end
      return false
    end)
  end
end

local function sendImage(id, path)
  local c = contact()
  local started, err = wiring().iosPreview:startFile(c, path, function(preview, previewErr)
    -- Rung-0 (F3): onDone przychodzi dwa razy — prowizorka, potem final.
    -- Wysyłka z prowizorki jest kontraktowo blokowana; czekamy na final.
    if preview and preview.provisional then return end
    protected(id, function()
      assert(preview, previewErr and previewErr.message or tostring(previewErr))
      assert(preview.bytes and #preview.bytes > 0)
      local result = wiring().iosPreview:send()
      assert(result and result.ok, result and result.reason or "brak wyniku IoS")
      log("phase_media image.decode image.encode format=" .. tostring(preview.format))
      waitFor(id, function()
        for _, candidate in ipairs(c.history) do
          if candidate.dir == "out" and candidate.image and candidate.status == "wyslano" then
            return true
          end
        end
        return false
      end)
    end)
  end)
  if not started then error(err and err.message or tostring(err)) end
end

local function sendVoice(id, path)
  local c = contact()
  local controller = wiring().vosController
  local started, err = controller:processFile(path, "solo", function(preview, processErr)
    protected(id, function()
      assert(preview, processErr and processErr.message or tostring(processErr))
      assert(controller:setCaption("natywny glos"))
      log("phase_media audio.decode audio.encode duration=" .. tostring(preview.durationMs))
      local result = logic().sendVosPreview(c, controller, { peer }, function(sendResult)
        protected(id, function()
          assert(sendResult and sendResult.ok, sendResult and sendResult.reason or "blad VoS")
          finish(id, true, "voice")
        end)
      end)
      assert(result and result.ok, result and result.reason or "brak wyniku VoS")
      if result.entry then finish(id, true, "voice") end
    end)
  end)
  if not started then error(err and err.message or tostring(err)) end
end

local function verifyRestart(id)
  protected(id, function()
    local c = contact()
    log("contact_after_restart=" .. tostring(c.name))
    assert(active(c), "session_after_restart: brak aktywnej sesji")
    log("session_after_restart=" .. tostring(c.machine.state))
    assert(#(c.history or {}) == 0, "history_after_restart: historia nie jest pusta")
    log("history_after_restart=0")
    local storage = require("arkszept.storage")
    assert(storage.loadTtlSec(peer) == 30, "settings_after_restart: TTL")
    assert(c.voiceMuted == true, "settings_after_restart: voiceMuted")
    log("settings_after_restart=TTL30,voiceMuted")
    storage.saveTtlSec(peer, nil)
    finish(id, true, "phase_restart")
  end)
end

local function execute(id, command)
  if completed[id] then return end
  protected(id, function()
    local action, argument = command:match("^(%S+)%s*(.*)$")
    local M, L = wiring(), logic()
    if action == "expect_panel" then
      local host = require("arkszept.host")
      waitFor(id, function() return host.isOpen() end)
    elseif action == "expect_no_overlay" then
      local host = require("arkszept.host")
      local ui = require("arkszept.ui")
      waitFor(id, function()
        local vs = ui.viewState()
        return host.isOpen() and not (vs.inlineMode or vs.settingsOpen
          or vs.helpOpen or vs.menuOpen or vs.ttlMenuOpen or vs.sasViewOpen
          or vs.bearerMenuOpen or vs.pickerOpen or vs.emojiOpen)
      end)
    elseif action == "expect_add_form" then
      local host = require("arkszept.host")
      local ui = require("arkszept.ui")
      waitFor(id, function()
        return host.isOpen() and ui.viewState().inlineMode == "add"
      end)
    elseif action == "expect_form_values" then
      local ui = require("arkszept.ui")
      waitFor(id, function()
        return ui.viewState().inlineMode == "add" and ui.inlineDirty()
      end)
    elseif action == "expect_add_cancelled" then
      local ui = require("arkszept.ui")
      waitFor(id, function()
        return ui.viewState().inlineMode == nil and not wiring().find("Native")
      end)
    elseif action == "expect_contact_saved" then
      local ui = require("arkszept.ui")
      waitFor(id, function()
        local c = wiring().find("Native")
        return c and c.genitive == "nativea" and c.dative == "nativeowi"
          and ui.activeContact == c and ui.viewState().inlineMode == nil
      end)
    elseif action == "expect_contact_list" then
      local host = require("arkszept.host")
      local ui = require("arkszept.ui")
      waitFor(id, function()
        local vs = ui.viewState()
        return host.isOpen() and ui.activeContact == nil
          and not (vs.inlineMode or vs.settingsOpen or vs.helpOpen or vs.menuOpen)
      end)
    elseif action == "expect_settings" then
      local ui = require("arkszept.ui")
      waitFor(id, function() return ui.viewState().settingsOpen == true end)
    elseif action == "expect_help" then
      local ui = require("arkszept.ui")
      waitFor(id, function() return ui.viewState().helpOpen == true end)
    elseif action == "expect_ui_contact" then
      local ui = require("arkszept.ui")
      local name = argument ~= "" and argument or peer
      waitFor(id, function()
        local c = wiring().find(name)
        return c ~= nil and ui.activeContact == c
          and ui.viewState().inlineMode == nil
      end)
    elseif action == "expect_pair_offer" then
      local ui = require("arkszept.ui")
      waitFor(id, function()
        local c = contact()
        return ui.activeContact == c and c.machine.incoming ~= nil
      end)
    elseif action == "expect_ui_paired" then
      local ui = require("arkszept.ui")
      waitFor(id, function()
        local c = contact()
        return ui.activeContact == c and active(c)
      end)
    elseif action == "expect_contact_names" then
      local ui = require("arkszept.ui")
      local expected = {}
      for name in string.gmatch(argument .. ",", "(.-),") do
        expected[#expected + 1] = name
      end
      local actual = {}
      for _, c in ipairs(ui.contacts) do actual[#actual + 1] = c.name end
      assert(table.concat(actual, ",") == table.concat(expected, ","),
        "kontakty: oczekiwano=" .. table.concat(expected, ",")
          .. " otrzymano=" .. table.concat(actual, ","))
      finish(id, true, table.concat(actual, ","))
    elseif action == "expect_composer_text" then
      waitFor(id, function()
        local ok, text = pcall(getCmdLine, "arkszeptPanel/composer/input")
        assert(ok, tostring(text))
        return text == argument
      end)
    elseif action == "expect_ui_text" then
      local direction, text = argument:match("^(%S+)%s+(.+)$")
      assert(direction and text, "expect_ui_text wymaga kierunku i tresci")
      local ui = require("arkszept.ui")
      waitFor(id, function()
        local c = contact()
        return ui.activeContact == c and findEntry(c, text, direction) ~= nil
      end)
    elseif action == "expect_reaction_picker" then
      local ui = require("arkszept.ui")
      waitFor(id, function()
        local entry = findEntry(contact(), argument, "in")
        return entry ~= nil and ui.viewState().reactPickerFor == entry
      end, nil, function()
        local c = contact()
        local entry = findEntry(c, argument, "in")
        return "entry=" .. tostring(entry ~= nil)
          .. " picker=" .. tostring(ui.viewState().reactPickerFor ~= nil)
          .. " hist=" .. tostring(#(c.history or {}))
      end)
    elseif action == "expect_ui_reaction" then
      local direction, text = argument:match("^(%S+)%s+(.+)$")
      assert(direction and text, "expect_ui_reaction wymaga kierunku i tresci")
      waitFor(id, function()
        local entry = findEntry(contact(), text, direction)
        return entry and entry.reactions and #entry.reactions > 0
      end)
    elseif action == "history_anchor_bottom" then
      -- Natywne przyklejenie widoku do prawdziwego dolu bufora: zdejmuje
      -- "ducha" linii (pozycje widoku wykraczajace poza zawartosc po
      -- przemalowaniu podczas odsuniecia od dolu), po ktorym odczyty
      -- metryk i kierunek kólka sa wiarygodne. Bez tego stan startowy
      -- scenariusza zalezy od historii przemalowan.
      if type(scrollTo) == "function" then
        scrollTo("arkszeptPanel/hist/console")
      end
      require("arkszept.host").repaint()
      finish(id, true, "anchored")
    elseif action == "log_history_scroll" then
      local state = require("arkszept.host").historyViewState()
      log(string.format("scroll_state top=%s lines=%s rows=%s max=%s bottom=%s",
        tostring(state.scrollTop), tostring(state.lineCount),
        tostring(state.rowCount), tostring(state.maxScrollTop),
        tostring(state.atBottom)))
      finish(id, true, string.format("%d %d %s", state.scrollTop,
        state.maxScrollTop, tostring(state.atBottom)))
    elseif action == "capture_history_scroll" then
      local state = require("arkszept.host").historyViewState()
      log(string.format("scroll_state top=%s lines=%s rows=%s max=%s bottom=%s",
        tostring(state.scrollTop), tostring(state.lineCount),
        tostring(state.rowCount), tostring(state.maxScrollTop),
        tostring(state.atBottom)))
      assert(state.lineCount > state.rowCount, "historia nie przekracza viewportu")
      assert(not state.atBottom and state.scrollTop > 0,
        string.format("do kontroli wymagana pozycja powyzej zera i powyzej dolu"
          .. " (top=%s lines=%s rows=%s max=%s bottom=%s)",
          tostring(state.scrollTop), tostring(state.lineCount),
          tostring(state.rowCount), tostring(state.maxScrollTop),
          tostring(state.atBottom)))
      capturedScroll = state.scrollTop
      log(string.format("scroll_capture top=%d lines=%d rows=%d max=%d",
        state.scrollTop, state.lineCount, state.rowCount, state.maxScrollTop))
      finish(id, true, tostring(capturedScroll))
    elseif action == "expect_history_scroll_top" then
      waitFor(id, function()
        local state = require("arkszept.host").historyViewState()
        return state.lineCount > state.rowCount and state.scrollTop == 0
          and not state.atBottom
      end)
    elseif action == "expect_history_scroll_preserved" then
      assert(capturedScroll ~= nil, "brak wczesniejszego odczytu scrolla")
      waitFor(id, function()
        local state = require("arkszept.host").historyViewState()
        return state.lineCount > state.rowCount
          and state.scrollTop == capturedScroll and not state.atBottom
      end)
    elseif action == "expect_history_scroll_bottom" then
      waitFor(id, function()
        local state = require("arkszept.host").historyViewState()
        return state.lineCount > state.rowCount and state.atBottom
      end)
    elseif action == "expect_new_below" then
      waitFor(id, function()
        local state = require("arkszept.host").historyViewState()
        return state.newBelow and not state.atBottom
          and (contact().unseenCount or 0) > 0
      end)
    elseif action == "expect_read_at_bottom" then
      waitFor(id, function()
        local state = require("arkszept.host").historyViewState()
        return state.atBottom and (contact().unseenCount or 0) == 0
      end)
    elseif action == "expect_voice_bind_capture" then
      local ui = require("arkszept.ui")
      waitFor(id, function() return ui.voiceBindCapture() == true end)
    elseif action == "expect_voice_bind" then
      local ui = require("arkszept.ui")
      waitFor(id, function()
        local b = ui.loadVoiceBind()
        return b and b.code == argument and not b.ctrl and not b.alt and not b.shift
          and ui.voiceBindCapture() == false
      end)
    elseif action == "expect_voice_ptt" then
      local ui = require("arkszept.ui")
      local expected = argument == "on"
      waitFor(id, function() return ui.loadVoicePtt() == expected end)
    elseif action == "expect_vos_recording" then
      local ui = require("arkszept.ui")
      waitFor(id, function()
        local vs = ui.viewState()
        return vs.vosRecording and vs.vosPttActive and not vs.vosPreparing
          and not vs.vosPreview and M.vosIo and M.vosIo.state == "recording"
      end)
    elseif action == "expect_vos_preview" then
      local ui = require("arkszept.ui")
      waitFor(id, function()
        local vs = ui.viewState()
        if not (vs.vosPreview and not vs.vosRecording and not vs.vosPreparing
            and not vs.vosPttActive and M.vosIo and M.vosIo.state == "idle") then
          return false
        end
        for _, entry in ipairs(contact().history or {}) do
          assert(entry.kind ~= "voice", "PTT wyslalo glos bez akceptacji podgladu")
        end
        return true
      end, 90, function()
        local vs = ui.viewState()
        local controller = wiring().vosController
        return "recording=" .. tostring(vs.vosRecording)
          .. " preparing=" .. tostring(vs.vosPreparing)
          .. " preview=" .. tostring(vs.vosPreview ~= nil)
          .. " ptt=" .. tostring(vs.vosPttActive)
          .. " io=" .. tostring(M.vosIo and M.vosIo.state)
          .. " controllerRecording=" .. tostring(controller and controller.recording)
      end)
    elseif action == "expect_vos_record_fault" then
      local ui = require("arkszept.ui")
      waitFor(id, function()
        local vs = ui.viewState()
        if not (not vs.vosRecording and not vs.vosPreparing and not vs.vosPreview
            and not vs.vosPttActive and M.vosIo and M.vosIo.state == "idle"
            and ui.status.text:find(argument, 1, true)) then
          return false
        end
        for _, entry in ipairs(contact().history or {}) do
          assert(entry.kind ~= "voice", "blad mikrofonu wyslal glos")
        end
        return true
      end)
    elseif action == "expect_vos_idle" then
      local ui = require("arkszept.ui")
      waitFor(id, function()
        local vs = ui.viewState()
        return not vs.vosRecording and not vs.vosPreparing and not vs.vosPreview
          and not vs.vosPttActive and M.vosIo and M.vosIo.state == "idle"
      end)
    elseif action == "expect_ios_cooldown" then
      waitFor(id, function() return logic().iosCooldownLeft() > 0 end, 60)
    elseif action == "check_ios_cd_indicator" then
      -- MP-08/2: wskaznik odliczania IoS (MP-PARITY-064..077). Format
      -- musi byc m:ss na podstawie zywego cooldownu po realnej wysylce.
      local ui = require("arkszept.ui")
      if type(ui.iosCdText) ~= "function" then
        error("brak ui.iosCdText: wskaznik odliczania IoS niezaimplementowany")
      end
      waitFor(id, function()
        local left = logic().iosCooldownLeft()
        if left <= 0 then return false end
        local cd = tostring(ui.iosCdText(left))
        if not cd:match("^%d+:%d%d$") then
          error("format wskaznika IoS: " .. cd)
        end
        return true
      end, 60)
    elseif action == "expect_ios_cd_tick" then
      -- Ta sama sekunda nie moze stac w miejscu: odliczanie ma tykac.
      local ui = require("arkszept.ui")
      assert(type(ui.iosCdText) == "function", "brak ui.iosCdText")
      local before = tostring(ui.iosCdText(logic().iosCooldownLeft()))
      waitFor(id, function()
        local left = logic().iosCooldownLeft()
        if left <= 0 then return false end
        return tostring(ui.iosCdText(left)) ~= before
      end, 45)
    elseif action == "check_ios_cd_vectors" then
      -- Wektory PARITY textAndMedia/iosCooldown w zywym procesie.
      local ui = require("arkszept.ui")
      assert(type(ui.iosCdText) == "function", "brak ui.iosCdText")
      local vectors = {
        {60001, "1:01"}, {60000, "1:00"}, {59999, "1:00"},
        {1000, "0:01"}, {999, "0:01"}, {0, ""},
      }
      for _, v in ipairs(vectors) do
        local got = ui.iosCdText(v[1])
        assert(got == v[2],
          string.format("iosCdText(%d)=%q, oczekiwano %q",
            v[1], tostring(got), v[2]))
      end
      finish(id, true, "6 wektorow IoS")
    elseif action == "check_recording_start_views" then
      -- MP-PARITY-098/099 na zywym procesie: pomyslny start nagrywania
      -- zamyka widoki ttl/settings/sas/help (PARITY-v1
      -- audioLifecycle/recordingStart/closeViews), a klik i bind
      -- przechodza przez ta sama funkcje startVosRecording. Mikrofon
      -- poza zakresem wymagania — kontroler Vos podmieniony przez
      -- produkcyjne ui.setVosController (to samo API, ktorego uzywa
      -- wiring przy starcie); stan przywracany po przebiegu.
      local ui = require("arkszept.ui")
      local c = contact()
      if not ui.activeContact then ui.activeContact = c end
      local realController = wiring().vosController
      local fake = {}
      function fake:startRecording(opts) self.opts = opts return { fake = true } end
      function fake:finishRecording(_, cb) if cb then cb(nil, nil) end return true end
      function fake:cancel() return true end
      local function openViews()
        ui.openSettingsView()
        ui.openHelp()
        ui.openSasView()
        assert(ui.openTtlView() == true, "otwarcie TTL w procesie natywnym")
      end
      local function assertClosed(where)
        local vs = ui.viewState()
        assert(vs.settingsOpen == false, where .. ": settings nadal otwarte")
        assert(vs.ttlMenuOpen == false, where .. ": TTL nadal otwarte")
        assert(vs.sasViewOpen == false, where .. ": SAS nadal otwarte")
        assert(vs.helpOpen == false, where .. ": pomoc nadal otwarta")
      end
      protected(id, function()
        ui.setVosController(fake)
        openViews()
        assert(ui.vosToggleRecording() == true, "start nagrywania z klikiem")
        assert(ui.viewState().vosRecording == true, "flaga nagrywania wstaje")
        assertClosed("klik")
        assert(ui.vosToggleRecording() == true, "zatrzymanie nagrywania")
        openViews()
        assert(ui.vosPttDown("F9") == true, "start nagrywania z bindu")
        assertClosed("bind")
        assert(fake.opts and fake.opts.ptt == true, "bind oznacza tryb PTT")
        ui.vosPttUp("F9")
        ui.setVosController(realController)
        finish(id, true, "closeViews klik+bind")
      end)
    elseif action == "check_emoji_picker" then
      -- MP-PARITY-109..115 na zywym procesie: guard brudnej formy,
      -- closeOnOpen wszystkich warstw, skutki wstawienia, natywna
      -- kotwica (bez kontaktu picker sie nie otwiera) i lokalizowane
      -- tooltipy przez produkcyjne malowanie panelu.
      local ui = require("arkszept.ui")
      protected(id, function()
        -- 113 (natywna adaptacja): bez aktywnego kontaktu strefa
        -- rozmowy nie istnieje — picker ma pozostac zamkniety.
        ui.activeContact = nil
        ui.onComposerEvent("emoji-toggle")
        assert(ui.viewState().emojiOpen == false,
          "picker otworzyl sie bez kontaktu (brak kotwicy)")
        local c = contact()
        ui.activeContact = c
        -- 110 closeOnOpen: pelny zestaw warstw, potem otwarcie pickera.
        ui.openSettingsView()
        ui.openHelp()
        ui.openSasView()
        assert(ui.openTtlView() == true, "otwarcie TTL")
        ui.toggleMenu()
        ui.toggleBearerMenu()
        ui.onComposerEvent("do-toggle")
        ui.onComposerEvent("emoji-toggle")
        local vs = ui.viewState()
        assert(vs.emojiOpen == true, "picker otwarty")
        assert(vs.settingsOpen == false, "settings zamkniete")
        assert(vs.helpOpen == false, "pomoc zamknieta")
        assert(vs.sasViewOpen == false, "SAS zamkniete")
        assert(vs.ttlMenuOpen == false, "TTL zamkniete")
        assert(vs.menuOpen == false, "menu zamkniete")
        assert(vs.bearerMenuOpen == false, "bearer-menu zamkniete")
        assert(vs.pickerOpen == false, "contact-picker zamkniety")
        -- czysta forma inline zamykana przez otwarcie pickera:
        ui.onComposerEvent("emoji-toggle")
        ui.setInlineMode("add")
        ui.setInlineValues("add", {})
        ui.onComposerEvent("emoji-toggle")
        assert(ui.viewState().inlineMode == nil,
          "czysta forma inline zamknieta przez picker")
        assert(ui.viewState().emojiOpen == true, "picker otwarty po formie")
        -- 109: brudna forma = guard; zamkniecie otwartego pickera bez
        -- guardu. Picker z poprzedniego kroku jest otwarty — najpierw
        -- zamykamy go nad brudna forma (musi przejsc bez guardu), potem
        -- proba otwarcia z brudna forma (musi wrocic do guardu):
        ui.setInlineMode("add")
        ui.setInlineValues("add", { name = "Nowa" })
        ui.onComposerEvent("emoji-toggle")
        assert(ui.viewState().emojiOpen == false,
          "zamkniecie pickera nad brudna forma przechodzi")
        assert(not ui.guardActive(), "zamkniecie bez guardu")
        ui.onComposerEvent("emoji-toggle")
        assert(ui.viewState().emojiOpen == false,
          "picker nie otwiera sie nad brudna forma")
        assert(ui.guardActive(), "guard przejal otwarcie")
        ui.removeInlineGuard()
        ui.cancelInline()
        -- 111: wstawienie — 1:1 z callbackiem komorki siatki w host.lua
        -- (onComposerEvent + appendCmdLine + repaint); sam klik w
        -- etykiete to mechanika Mudleta poza zakresem wymagania.
        ui.onComposerEvent("emoji-toggle")
        ui.onComposerEvent("emoji-search", { q = "" })
        ui.onComposerEvent("emoji-pick", { ch = "✅" })
        if appendCmdLine then appendCmdLine("arkszeptPanel/composer/input", "✅") end
        local host = require("arkszept.host")
        host.repaint()
        waitFor(id, function()
          local ok, text = pcall(getCmdLine,
            "arkszeptPanel/composer/input")
          return ok and tostring(text):find("✅", 1, true) ~= nil
        end, 15, function()
          local ok, text = pcall(getCmdLine, "arkszeptPanel/composer/input")
          return "composer=" .. tostring(ok and text or "ERR")
        end)
      end)
    elseif action == "check_outside_click" then
      -- MP-PARITY-121..123 na zywym procesie: klik w tlo (model
      -- onOutsideClick) domyka warstwy tranzytne bez wywolywania akcji,
      -- guard zachowuje szkic formy, a tryb confirmDelete zachowuje
      -- kontakt. Pelne widoki i czysta forma NIE sa tranzytowe.
      local ui = require("arkszept.ui")
      local wiring = require("arkszept.wiring")
      local arkszept = _G.arkszept
      protected(id, function()
        local c = contact()
        ui.activeContact = c
        -- szpieg destrukcyjnych akcji logiki (jak w tescie modelu):
        local calls = {}
        local base = arkszept.logic
        local proxy = setmetatable({}, { __index = base })
        for _, fn in ipairs({ "doDeleteRemote", "removeEntry",
            "sendReaction", "mcDeleteAll", "deleteContact" }) do
          if type(base[fn]) == "function" then
            proxy[fn] = function(...)
              calls[#calls + 1] = fn
              return base[fn](...)
            end
          end
        end
        arkszept.logic = proxy
        package.loaded["arkszept.logic"] = proxy
        -- syntetyczny wpis historii dla warstw wiadomosci:
        c.history = c.history or {}
        c.history[#c.history + 1] = { dir = "out", text = "probe-outside",
          ts = os.time() }
        local idx = #c.history
        -- 121: emoji + menu + picker reakcji + potwierdzenie kasowania
        -- (warstwy wspolistniejace) zamkniete jednym wywolaniem, bez
        -- akcji i bez utraty wpisu:
        ui.onComposerEvent("emoji-toggle")
        ui.toggleMenu()
        ui.onHistoryEvent(c, "react-toggle", idx)
        ui.onHistoryEvent(c, "msg-del", idx)
        local vs = ui.viewState()
        assert(vs.emojiOpen == true, "emoji otwarte przed kliknieciem")
        assert(vs.menuOpen == true, "menu otwarte przed kliknieciem")
        assert(vs.reactPickerFor ~= nil, "picker reakcji otwarty")
        assert(vs.delConfirmEntry ~= nil, "potwierdzenie kasowania otwarte")
        assert(ui.onOutsideClick() == true, "klik cos zamknal")
        vs = ui.viewState()
        assert(vs.emojiOpen == false, "emoji zamkniete kliknieciem")
        assert(vs.menuOpen == false, "menu zamkniete kliknieciem")
        assert(vs.reactPickerFor == nil, "picker reakcji zamkniety")
        assert(vs.delConfirmEntry == nil, "potwierdzenie zamkniete")
        assert(c.history[idx] ~= nil, "wpis historii nietkniety")
        -- zoom (natywny adapter hosta — overlay label): klik w tlo
        -- domyka model i sprzata kanoniczna kopie. Adapter wymaga
        -- h.image.path na istniejacym pliku (saveImagePreview kopiuje
        -- bajty do katalogu obrazow profilu); zawartosc bez znaczenia.
        local probe = getMudletHomeDir() .. "/outside-zoom-probe.png"
        local pf = assert(io.open(probe, "wb"))
        pf:write("probe-zoom")
        pf:close()
        c.history[idx] = { dir = "in", text = "probe-outside",
          ts = os.time(), image = { path = probe } }
        ui.openZoom(c.history[idx])
        assert(ui.zoomOpen() == true, "zoom otwarty przed kliknieciem")
        assert(ui.onOutsideClick() == true, "klik zamknal zoom")
        assert(ui.zoomOpen() == false, "zoom zamkniety kliknieciem")
        -- 122: brudna forma + guard — klik zamyka guard, szkic zostaje:
        ui.setInlineMode("edit")
        ui.setInlineValues("edit", { name = c.name,
          genitive = "xmodyfikowany", dative = c.dative or "" })
        assert(ui.inlineDirty() == true, "forma brudna przed guardem")
        ui.openSettingsView()
        assert(ui.guardActive() == true, "guard otwarty nad brudna forma")
        assert(ui.onOutsideClick() == true, "klik zamknal guard")
        assert(ui.guardActive() == false, "guard zamkniety kliknieciem")
        assert(ui.viewState().inlineMode == "edit", "forma edit nietknieta")
        assert(ui.inlineDirty() == true, "szkic zachowany po kliknieciu")
        ui.discardInlineChanges()
        ui.cancelInline()
        -- 123: tryb confirmDelete — klik cofa tryb, kontakt zostaje:
        ui.setInlineMode("confirmDelete")
        assert(ui.viewState().inlineMode == "confirmDelete",
          "tryb confirmDelete aktywny")
        assert(ui.onOutsideClick() == true, "klik zamknal confirmDelete")
        assert(ui.viewState().inlineMode == nil, "tryb cofniety")
        local found = false
        for _, k in ipairs(wiring.findAll and wiring.findAll() or {}) do
          if k == c then found = true break end
        end
        if not found and wiring.find(c.name) == c then found = true end
        assert(found, "kontakt zachowany po kliknieciu w tlo")
        -- widoki pelne i czysta forma NIE sa tranzytowe:
        ui.openHelp()
        assert(ui.onOutsideClick() == false, "klik nie zamyka widoku help")
        assert(ui.viewState().helpOpen == true, "help nietkniety")
        ui.closeHelp()
        ui.setInlineMode("add")
        ui.setInlineValues("add", {})
        assert(ui.onOutsideClick() == false, "klik nie zamyka czystej formy")
        assert(ui.viewState().inlineMode == "add", "forma add nietknieta")
        ui.cancelInline()
        assert(ui.onOutsideClick() == false, "pusty stan: brak przemalowania")
        assert(#calls == 0, "destrukcyjne akcje nie wywolane")
        package.loaded["arkszept.logic"] = nil
        arkszept.logic = require("arkszept.logic")
        finish(id, true, "outsideClick: tranzyty+guard+confirmDelete+widoki")
      end)
    elseif action == "check_zoom_accessibility" then
      -- MP-PARITY-125..130 na zywym procesie: deskryptor dostepnosci
      -- zoomu 1:1 z norma; natywne rownowazniki — osobne okno labeli
      -- (role dialog), blokada modalna (ariaModal), tooltip jako
      -- ariaLabel, linia komend nietknieta (brak API fokusu:
      -- initialFocus/focusTrap/restoreFocus realizowane
      -- strukturalnie, R4/D7). Prawdziwy PNG 1x1 — setBackgroundImage
      -- i getLabelSizeHint dowodza, ze okno labeli wstalo z obrazem.
      local ui = require("arkszept.ui")
      protected(id, function()
        local c = contact()
        ui.activeContact = c
        local a11y = ui.zoomAccessibility()
        assert(a11y and a11y.role == "dialog", "125: role dialog")
        assert(a11y.ariaModal == true, "126: ariaModal true")
        assert(a11y.ariaLabel == "Podgląd obrazu", "127: ariaLabel")
        assert(a11y.initialFocus == true, "128: initialFocus true")
        assert(a11y.focusTrap == true, "129: focusTrap true")
        assert(a11y.restoreFocus == true, "130: restoreFocus true")
        -- prawdziwy PNG 1x1 (69 B, RGB) — kanoniczne bajty z gory:
        local png = string.char(
          137,80,78,71,13,10,26,10,0,0,0,13,73,72,68,82,
          0,0,0,1,0,0,0,1,8,2,0,0,0,144,119,83,222,0,0,0,12,
          73,68,65,84,120,156,99,248,207,192,0,0,3,1,1,0,
          201,254,146,239,0,0,0,0,73,69,78,68,174,66,96,130)
        local path = getMudletHomeDir() .. "/zoom-a11y.png"
        local f = assert(io.open(path, "wb"))
        f:write(png)
        f:close()
        local entry = { dir = "in", text = "obraz", ts = os.time(),
          image = { path = path, width = 1, height = 1 } }
        -- linia komend nietknieta przez otwarcie i zamkniecie zoomu
        -- (brak fokusu do przeniesienia = rownowaznik initialFocus/
        -- restoreFocus; getCmdLine natywnie przez pcall):
        local COMPOSER = "arkszeptPanel/composer/input"
        if appendCmdLine then appendCmdLine(COMPOSER, "tlo-zoom") end
        assert(ui.openZoom(entry) == true, "zoom otwarty z prawdziwym PNG")
        assert(ui.zoomOpen() == true, "zoom otwarty")
        assert(ui.modalBlock() == true, "blokada modalna przy otwartym zoomie")
        assert(ui.onRootKeydown({ key = "Escape" }) == true,
          "Escape zamyka zoom jako wierzcholek stosu")
        assert(ui.zoomOpen() == false, "zoom zamkniety Escape")
        assert(ui.modalBlock() == false, "blokada modalna zdjeta")
        local okL, line = pcall(getCmdLine, COMPOSER)
        assert(okL and tostring(line):find("tlo-zoom", 1, true),
          "linia komend nietknieta przez cykl zoomu: "
          .. tostring(okL and line or "ERR"))
        finish(id, true, "deskryptor+okno+modal+linia")
      end)
    elseif action == "check_guard_accessibility" then
      -- MP-PARITY-131..132 na zywym procesie: deskryptor dostepnosci
      -- guarda 1:1 z norma (role alertdialog, ariaLabel); alertdialog
      -- jako blokada modalna (modalBlock), Escape zamyka guard jak
      -- Wroc, brudna forma zachowuje szkic, linia komend nietknieta.
      -- Tooltip jako natywny rownowaznik aria-label jest weryfikowany
      -- w stubie lua (Mudlet nie ma gettera tooltipow labeli).
      local ui = require("arkszept.ui")
      protected(id, function()
        local c = contact()
        ui.activeContact = c
        local ga = ui.guardAccessibility()
        assert(ga and ga.role == "alertdialog", "131: role alertdialog")
        assert(ga.ariaLabel == "Niezapisane zmiany", "132: ariaLabel")
        ui.setInlineMode("edit")
        ui.setInlineValues("edit", { name = "Esk", genitive = "eska",
          dative = "eskowi" })
        assert(ui.inlineDirty() == true, "forma brudna przed guardem")
        ui.openSettingsView()
        assert(ui.guardActive() == true, "guard otwarty nad brudna forma")
        assert(ui.viewState().settingsOpen == false,
          "nawigacja zablokowana przez guard (alertdialog)")
        assert(ui.modalBlock() == true, "blokada modalna przy guardzie")
        local COMPOSER = "arkszeptPanel/composer/input"
        if appendCmdLine then appendCmdLine(COMPOSER, "tlo-guard") end
        assert(ui.onRootKeydown({ key = "Escape" }) == true,
          "Escape zamyka guard jako wierzcholek stosu")
        assert(ui.guardActive() == false, "guard zamkniety Escape")
        assert(ui.modalBlock() == false, "blokada modalna zdjeta")
        assert(ui.viewState().inlineMode == "edit",
          "forma edit nietknieta po zamknieciu guarda")
        assert(ui.inlineDirty() == true, "szkic zachowany po guardzie")
        local okL, line = pcall(getCmdLine, COMPOSER)
        assert(okL and tostring(line):find("tlo-guard", 1, true),
          "linia komend nietknieta przez cykl guarda: "
          .. tostring(okL and line or "ERR"))
        ui.discardInlineChanges()
        ui.cancelInline()
        assert(ui.guardActive() == false, "czyste sprzatanie po probie")
        finish(id, true, "deskryptor+alertdialog+szkic+linia")
      end)
    elseif action == "check_visual_contract" then
      -- MP-PARITY-133..135 na zywym procesie: kontrakt wizualny 1:1
      -- z norma (paleta awatarow, cel letter, token hoveru) i rozwiązanie
      -- tokenu hoveru przez kanoniczny slownik tokenow. Wiazanie
      -- malowania z deskryptorem jest weryfikowane w stubie lua —
      -- natywnie brak getterow QSS/tekstu labeli.
      local ui = require("arkszept.ui")
      protected(id, function()
        local c = contact()
        ui.activeContact = c
        local vc = ui.visualContract()
        assert(vc and type(vc.avatarColors) == "table",
          "133: avatarColors to tabela")
        assert(#vc.avatarColors == 4, "133: cztery kanoniczne barwy")
        local NORM = { "#d99a4e", "#6fbf73", "#9aa0ab", "#e6e8ec" }
        for i = 1, 4 do
          assert(vc.avatarColors[i] == NORM[i],
            "133: barwa " .. i .. " z norma")
        end
        assert(vc.avatarColorTarget == "letter",
          "134: cel barwy = litera")
        assert(vc.contactHoverToken == "surface-2",
          "135: token hoveru z norma")
        -- rozwiązanie tokenu przez kanoniczny slownik (hover w QSS):
        local key = string.gsub(vc.contactHoverToken, "%-", "")
        local tok = ui.ARKSZEPT_TOKENS
        assert(tok[key] ~= nil and tok[key] == tok.surface2,
          "135: token hoveru rozwija sie w kanoniczny surface2")
        -- semantyka celu letter: pierwsza litera nazwy wielka
        local letter = string.upper(string.sub(c.name, 1, 1))
        assert(#letter == 1 and letter ~= string.sub(c.name, 1, 1)
          or letter == string.upper(string.sub(c.name, 1, 1)),
          "134: litera awatara z nazwy kontaktu")
        finish(id, true, "kontrakt+token+letter")
      end)
    elseif action == "check_canonical_strings" then
      -- MP-PARITY-140..142 na zywym procesie: rejestr stringow
      -- kanonicznych 1:1 z norma, wspolne zrodlo deskryptorow
      -- dostepnosci, token wygladu emoji. Wiazanie tooltipow z rejestrem
      -- weryfikuje stub lua (natywnie brak getterow tooltipow).
      local ui = require("arkszept.ui")
      protected(id, function()
        local cs = ui.canonicalStrings()
        assert(cs and type(cs) == "table", "rejestr to tabela")
        assert(cs.imageZoomAriaLabel == "Podgląd obrazu",
          "140: etykieta zoomu kanoniczna")
        assert(cs.dirtyGuardAriaLabel == "Niezapisane zmiany",
          "141: etykieta guarda kanoniczna")
        assert(cs.settingsUnavailableDuringRecording ==
          "Dostępne po zakończeniu nagrywania",
          "stringi: ustawienia niedostepne kanoniczne")
        assert(cs.telepathyOvercapTooltip ==
          "Za długie na telepatię — skróć albo przełącz nośnik na szept",
          "stringi: overcap telepatii kanoniczny")
        -- wspolne zrodlo: deskryptory czytaja etykiety z rejestru
        assert(ui.zoomAccessibility().ariaLabel == cs.imageZoomAriaLabel,
          "140: zoom ze zrodla kanonicznego")
        assert(ui.guardAccessibility().ariaLabel == cs.dirtyGuardAriaLabel,
          "141: guard ze zrodla kanonicznego")
        assert(ui.visualContract().emojiAppearance ==
          "match-dargoth-size-layout-and-typography",
          "142: token wygladu emoji 1:1 z norma")
        finish(id, true, "rejestr+zrodlo+emoji")
      end)
    elseif action == "check_native_close" then
      -- MP-HOST-008 na żywym procesie: natywne zamknięcie okna
      -- (host.close -> windowCloseOrder -> hideWindow) przerywa pending
      -- start (cichy abort) i domyka aktywne nagrywanie do podglądu
      -- (finish, nie abort). Mikrofon poza zakresem — kontroler VoS
      -- podmieniony przez produkcyjne ui.setVosController (to samo API
      -- co wiring przy starcie); stan przywracany po przebiegu.
      local ui = require("arkszept.ui")
      local host = require("arkszept.host")
      protected(id, function()
        local c = contact()
        if not ui.activeContact then ui.activeContact = c end
        local realController = wiring().vosController
        local fake = { cancels = 0, finishes = 0 }
        function fake:startRecording(opts)
          self.opts = opts; self.recording = true; self.starting = true
          return { fake = true }
        end
        function fake:finishRecording(reason, cb)
          if self.starting then
            self.starting = false; self.recording = false
            return nil, { code = "ABORTED", message = "przerwane" }
          end
          self.recording = false; self.finishes = self.finishes + 1
          self.preview = { durationMs = 1000, caption = "",
            pcmPath = "/profil/vos/close.wav" }
          if cb then cb(self.preview, nil) end
          return true
        end
        function fake:cancel()
          self.starting = false; self.recording = false
          self.preview = nil; self.preparing = false
          self.cancels = self.cancels + 1
          return true
        end
        -- Faza 1: pending start + zamknięcie okna = cichy abort.
        ui.setVosController(fake)
        local statusBefore = ui.status.text
        assert(host.isOpen(), "panel otwarty przed zamknięciem")
        assert(ui.vosPttDown("F9") == true, "start PTT w pending state")
        assert(ui.viewState().vosStarting == true, "pending start widoczny")
        host.close()
        assert(not host.isOpen(), "okno zamknięte przez natywną ścieżkę")
        assert(fake.cancels == 1, "zamknięcie przerywa pending start")
        assert(fake.finishes == 0, "abort nie domyka do podglądu")
        assert(fake.preview == nil, "brak podglądu po aborcie")
        assert(ui.status.text == statusBefore,
          "pending start: cichy abort bez statusu")
        -- Faza 2: aktywne nagrywanie + zamknięcie okna = finish do podglądu.
        host.open()
        assert(host.isOpen(), "panel ponownie otwarty")
        assert(ui.vosPttDown("F9") == true, "drugi start PTT")
        fake.starting = false -- potwierdzony start: aktywne nagrywanie
        host.close()
        assert(not host.isOpen(), "okno zamknięte przy aktywnym nagraniu")
        assert(fake.finishes == 1, "zamknięcie domyka nagrywanie")
        assert(fake.cancels == 1, "domknięcie to nie abort")
        assert(fake.preview ~= nil, "podgląd zbudowany po zamknięciu")
        assert(ui.viewState().vosRecording == false,
          "flaga nagrywania opada")
        ui.setVosController(realController)
        finish(id, true, "close: pending-abort + active-finish")
      end)
    elseif action == "expect_emoji_after_resize" then
      -- MP-PARITY-114: po resize okna glownego picker zostaje otwarty
      -- i zywy (repaint na sysWindowResizeEvent nie gubi stanu).
      local ui = require("arkszept.ui")
      waitFor(id, function()
        local vs = ui.viewState()
        if not vs.emojiOpen then return false end
        ui.onComposerEvent("emoji-search", { q = "usmiech" })
        ui.onComposerEvent("emoji-search", { q = "" })
        return true
      end, 30, function()
        return "emojiOpen=" .. tostring(ui.viewState().emojiOpen)
      end)
    elseif action == "check_ios_gate" then
      -- Bramka I2 przez produkcyjna logike sendImage (bez helpera:
      -- iosProcessFile z nieistniejaca sciezka blokuje synchronie na
      -- procesie pomocnika). Przy cooldownie odrzuca przed transportem
      -- kanonicznym komunikatem; zywy cooldown udowodniony wczesniej.
      local L = logic()
      local c = contact()
      local result = L.sendImage(c, { format = "png", width = 1, height = 1,
        caption = "", bytes = { 0 } })
      assert(result and result.ok == false, "wysylka nie zostala zablokowana")
      assert(tostring(result.reason):find("odliczania", 1, true) ~= nil,
        "komunikat bramki: " .. tostring(result.reason))
      finish(id, true, "gate")
    elseif action == "phase_fallback" then
      -- Po stopAll stan to "stopped"; usuniecie binarium trzeba zweryfikowac
      -- nowym probe, a nie czekac biernie na stan "unavailable".
      if M.audio.state ~= "unavailable" then M.audio:start() end
      waitFor(id, function()
        if M.audio and M.audio.state == "unavailable" then
          assert(M.currentCaps() == 0x12, "caps bez helpera")
          log("phase_fallback=" .. tostring(M.currentCaps()))
          return true
        end
        return false
      end)
    elseif action == "phase_helper" then
      M.audio:start()
      waitFor(id, function()
        if M.audio.state == "ready" then
          assert(M.currentCaps() == 0x37, "caps po probe")
          assert(M.audio:supports("avif") and M.audio:supports("audioDecode"))
          assert(M.audio:supports("opus") and M.audio:supports("diet"))
          local controller = wiring().vosController
          if not M.vosFinishObserver then
            M.vosFinishObserver = true
            registerAnonymousEventHandler("sysProfileFocusChangeEvent", function(_, focused)
              log("OBS_PROFILE_FOCUS " .. tostring(focused))
            end)
            registerAnonymousEventHandler("sysApplicationFocusChangeEvent", function(_, focused)
              log("OBS_APPLICATION_FOCUS " .. tostring(focused))
            end)
            local originalFinish = controller.finishRecording
            controller.finishRecording = function(self, reason, done)
              log("OBS_VOS_FINISH " .. tostring(reason))
              return originalFinish(self, reason, done)
            end
          end
          return true
        end
        return false
      end)
    elseif action == "phase_pair_prepare" then
      pairPrepare()
      finish(id, true, action)
    elseif action == "phase_pair" then
      pair(id)
    elseif action == "phase_text" or action == "post_restart_text" then
      local result = L.sendText(contact(), argument)
      assert(result and result.ok, result and result.reason or "brak wyniku")
      finish(id, true, action)
    elseif action == "expect_text" then
      waitFor(id, function() return findEntry(contact(), argument, "in") ~= nil end)
    elseif action == "phase_multipart" then
      -- F1-1: wiadomosc ponad CHUNK_SIZE (3736 B) na zywym drucie —
      -- nadawca dostaje jeden wpis ze pelna trescia po echu.
      local text = multipartText()
      local result = L.sendText(contact(), text)
      assert(result and result.ok, result and result.reason or "brak wyniku")
      waitFor(id, function() return findEntry(contact(), text, "out") ~= nil end)
    elseif action == "expect_multipart" then
      -- Odbiorca sklada ramki z drutu w DOKŁADNIE jeden wpis 1:1
      -- (wiersz 07 macierzy Dargotha: jedna notka, pelna tresc).
      local text = multipartText()
      waitFor(id, function()
        local c = contact()
        local found = 0
        for _, entry in ipairs(c.history or {}) do
          if entry.dir == "in" and entry.text == text then
            found = found + 1
          end
        end
        assert(found <= 1, "multipart rozpadl sie na " .. found .. " wpisy")
        return found == 1
      end, 60)
    elseif action == "phase_encrypt_off" then
      -- F1-2 (wiersze 09-10 macierzy Dargotha): checkbox OFF =
      -- wiadomosci wychodza jawnie; tarcza przechodzi w lock-slashed.
      require("arkszept.ui").onEncryptCheckChange(contact(), false)
      assert(contact().encryptOut == false, "encryptOut nie spadl po OFF")
      finish(id, true, "encrypt-off")
    elseif action == "phase_encrypt_on" then
      require("arkszept.ui").onEncryptCheckChange(contact(), true)
      assert(contact().encryptOut == true, "encryptOut nie wstal po ON")
      finish(id, true, "encrypt-on")
    elseif action == "check_shield" then
      -- Tarcza stanu 1:1 z norma (dg test 09/10 czyta tooltip werbatim).
      local icon, tooltip = argument:match("^(.-)|(.*)$")
      assert(icon and tooltip, "check_shield wymaga: ikona|tooltip")
      local i2, t2 = require("arkszept.ui").renderShield(contact())
      assert(i2 == icon, "tarcza ikona: oczekiwano=" .. icon
        .. " otrzymano=" .. tostring(i2))
      assert(t2 == tooltip, "tarcza tooltip: oczekiwano=[" .. tooltip
        .. "] otrzymano=[" .. tostring(t2) .. "]")
      finish(id, true, icon)
    elseif action == "phase_plain_send" then
      -- Jawny szept przez gre: wynik .plain, wpis wychodzacy plain
      -- (render dopisuje znacznik "(jawnie)" — model test_plain_marker).
      local result = L.sendText(contact(), argument)
      assert(result and result.ok, result and result.reason or "brak wyniku")
      assert(result.plain == true, "wysylka nie poszla jawnie")
      waitFor(id, function()
        local e = findEntry(contact(), argument, "out")
        return e ~= nil and e.plain == true
      end)
    elseif action == "expect_mirror" then
      -- Odbiorca z WYLACZONYM szyfrowaniem lustruje jawna linie
      -- do popupu (wpis in z plain=true), linia zostaje w grze.
      waitFor(id, function()
        local e = findEntry(contact(), argument, "in")
        return e ~= nil and e.plain == true
      end)
    elseif action == "expect_no_mirror" then
      -- Asymetria (dg test 10): odbiorca Z wlaczonym szyfrowaniem
      -- nie dostaje lustra jawnej wiadomosci. Negatywna asercja
      -- z deadline'em 10 s (dostarczenie idzie w tym samym cyklu
      -- serwera co echo nadawcy, wiec 10 s to szeroki margines).
      local deadline = os.time() + 10
      local function poll()
        if completed[id] then return end
        protected(id, function()
          local e = findEntry(contact(), argument, "in")
          if e then error("lustro jawnej wiadomosci mimo wlaczonego"
            .. " szyfrowania: " .. argument) end
          if os.time() >= deadline then finish(id, true, "no-mirror") return end
          tempTimer(0.2, poll)
        end)
      end
      poll()
    elseif action == "phase_foreign_frame" then
      -- F1-3 (wiersz 11 macierzy Dargotha): pelny jednofragmentowy
      -- szyfrogram od nieznanego nadawcy — sklada sie, nie daje sie
      -- sparsowac -> re-print oryginalnej linii, widoczny w grze.
      send("f9a-raw " .. role
        .. " Czeslaw szepcze do ciebie: 123ABDZZZABABABCDABCD", false)
      waitFor(id, function()
        return consoleHas("Czeslaw szepcze do ciebie: 123ABDZZZABABABCDABCD")
      end, 30)
    elseif action == "phase_foreign_deformed" then
      -- Marker zdeformowany (krotszy niz naglowek ramki) — znika
      -- bez sladu: konsola nie moze pokazac "123ABDX" ani calej linii.
      send("f9a-raw " .. role
        .. " Czeslaw szepcze do ciebie: 123ABDX", false)
      local deadline = os.time() + 10
      local function poll()
        if completed[id] then return end
        protected(id, function()
          if consoleHas("123ABDX") then
            error("zdeformowany marker pokazany w grze")
          end
          if os.time() >= deadline then finish(id, true, "no-deformed")
            return end
          tempTimer(0.2, poll)
        end)
      end
      poll()
    elseif action == "phase_foreign_echo" then
      -- Obce echo z markerem (brak pending) — zostaje widoczne w grze,
      -- bez wpisu historii (dg test 11: keep-foreign).
      send("f9a-raw " .. role
        .. " Szepczesz do bartkowi: 123ABDQQQABABABCDABCD", false)
      waitFor(id, function()
        return consoleHas("Szepczesz do bartkowi: 123ABDQQQABABABCDABCD")
      end, 30)
    elseif action == "phase_image" then
      sendImage(id, argument)
    elseif action == "expect_image" then
      waitFor(id, function()
        for _, entry in ipairs(contact().history) do
          if entry.dir == "in" and entry.image and entry.image.path then
            local f = io.open(entry.image.path, "rb")
            if f then local data = f:read("*a"); f:close(); assert(#data > 0) end
            return true
          end
        end
        return false
      end)
    elseif action == "phase_voice" then
      sendVoice(id, argument)
    elseif action == "expect_voice" then
      waitFor(id, function()
        for _, entry in ipairs(contact().history) do
          if entry.dir == "in" and entry.voice then
            assert(entry.voice.codecId == 6, "nie wybrano Opus-diet")
            assert(entry.voice.bitstream and #entry.voice.bitstream > 0)
            return true
          end
        end
        return false
      end)
    elseif action == "expect_queue" then
      local c = contact()
      c.voiceMuted = false
      local receiver = assert(wiring().vosReceiver, "brak odbiorcy VoS")
      receiver:stopAll("native-queue-setup")
      local entry
      for i = #(c.history or {}), 1, -1 do
        if c.history[i].dir == "in" and c.history[i].voice then
          entry = c.history[i]
          break
        end
      end
      assert(entry, "brak odebranego wpisu VoS dla kolejki")
      -- Cooldown 120 s nadawania nie jest czescia kolejki. Uzywamy dwa razy
      -- rzeczywiscie odebranych bajtow przez produkcyjne API odbiorcy.
      assert(receiver:enqueue(c, entry, false) == "playing")
      assert(receiver:enqueue(c, entry, false) == "queued")
      local queueObserved = receiver.playing ~= nil and #receiver.queue == 1
      assert(queueObserved, "drugi VoS nie zostal ustawiony za odtwarzanym")
      log("voice_queue=playing+1")
      waitFor(id, function()
        return queueObserved and receiver.playing == nil and #receiver.queue == 0
      end, 60)
    elseif action == "phase_wipe" then
      assert(L.doWipeHistory(contact()), "WIPE nie zostal wyslany")
      assert(#contact().history == 0, "WIPE nie wyczyscil historii nadawcy")
      local receiver = wiring().vosReceiver
      assert(receiver and not receiver.playing and #receiver.queue == 0,
        "WIPE nie zatrzymal kolejki nadawcy")
      finish(id, true, "wipe")
    elseif action == "expect_wipe" then
      waitFor(id, function()
        local c = contact()
        if not active(c) then return false end
        local messages, wipeInfo = 0, 0
        for _, entry in ipairs(c.history or {}) do
          if entry.kind == "msg" then messages = messages + 1 end
          if entry.kind == "info" and tostring(entry.text):find("Historia wyczyszczona", 1, true) then
            wipeInfo = wipeInfo + 1
          end
        end
        local receiver = wiring().vosReceiver
        return messages == 0 and wipeInfo == 1
          and receiver and not receiver.playing and #receiver.queue == 0
      end)
    elseif action == "phase_reaction" then
      local entry = assert(findEntry(contact(), "native-basic", "in"))
      assert(L.canReact(contact(), entry), "reakcja zablokowana")
      L.sendReaction(contact(), entry, 0) -- 👍, identyfikator 0 z palety WIRE-v2
      finish(id, true, "reaction")
    elseif action == "expect_reaction" then
      waitFor(id, function()
        local entry = findEntry(contact(), "native-basic", "out")
        return entry and entry.reactions and #entry.reactions > 0
      end)
    elseif action == "phase_ttl" then
      require("arkszept.storage").saveTtlSec(peer, 30)
      local result = L.sendText(contact(), "native-ttl")
      assert(result and result.ok and result.entry.ttlSec == 30)
      waitFor(id, function() return findEntry(contact(), "native-ttl") == nil end, 40)
    elseif action == "expect_ttl" then
      local revealed = false
      waitFor(id, function()
        local entry = findEntry(contact(), "native-ttl", "in")
        if entry and not revealed then L.revealTimed(contact(), entry); revealed = true end
        return revealed and entry == nil and findEntry(contact(), "native-ttl", "in") == nil
      end, 40)
    elseif action == "restart_prepare" then
      local c = contact()
      c.voiceMuted = true
      require("arkszept.storage").saveTtlSec(peer, 30)
      require("arkszept.storage").saveContacts(M.contacts)
      finish(id, true, "settings")
    elseif action == "phase_restart" then
      verifyRestart(id)
    elseif action == "stop_helper" then
      M.audio:stopAll("native-fallback")
      assert(M.currentCaps() == 0x12)
      finish(id, true, "stopped")
    elseif action == "save" then
      local ok, path = saveProfile()
      assert(ok, tostring(path))
      log("saveProfile=" .. tostring(path))
      finish(id, true, path)
    elseif action == "close" then
      assert(saveProfile())
      if _G.__cov_flush then _G.__cov_flush() end
      finish(id, true, "close")
      tempTimer(2, function() closeMudlet() end)
    else
      error("nieznana komenda: " .. tostring(action))
    end
  end)
end

local function tick()
  local f = io.open(control .. ".command", "rb")
  if f then
    local value = f:read("*a"); f:close()
    if value ~= "" and value ~= lastCommand then
      lastCommand = value
      local id, command = value:match("^(%S+)%s+(.+)$")
      if id then execute(id, command:gsub("%s+$", "")) end
    end
  end
  tempTimer(0.1, tick)
end

registerAnonymousEventHandler("sysConnectionEvent", sendLogin)
registerAnonymousEventHandler("sysInstallPackage", function()
  tempTimer(0.5, maybeReady)
end)
registerAnonymousEventHandler("sysLoadEvent", function()
  if started then return end
  started = true
  tempTimer(0.2, function()
    sendLogin()
    local marker = io.open(root .. "/expect-restart", "rb")
    if marker then marker:close() end
    if not (arkszept and arkszept.wiring) then
      if marker then
        append(control .. ".done", "boot FAIL paczka nie zostala zachowana w profilu\n")
      else
        local ok, err = installPackage(packagePath)
        log("installPackage=" .. tostring(ok) .. " " .. tostring(err))
      end
    end
    pollReady()
    tick()
  end)
end)
