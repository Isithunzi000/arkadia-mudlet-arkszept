-- MP-04/3: natywny Escape — jedna najwyższa warstwa + audio przed
-- zamknięciem. Kolejność stosu 1:1 z normą (www panel.js onDocKeydown,
-- commit 22035f5d): emoji > menu > bearer > picker > warstwy wiadomości
-- (picker reakcji / potwierdzenie usunięcia) > guard formy (Escape = Wróć)
-- > iosEncoding (abort + status) > vosProcessFile (abort + status) >
-- iosPreview (cancel) > audio VoS (pending-encode dokącza się, nagrywanie
-- i podgląd = abort) > sas > help > ttl > settings > inline add/edit
-- (brudno = guard). Zoom wchodzi w MP-04/4. Statusy kanoniczne z normy:
-- "Przetwarzanie obrazu przerwane", "Przetwarzanie pliku audio przerwane",
-- "Nagrywanie przerwane" (voiceAbort, www logic). Zamknięcie okna
-- (host.close) przechodzi przez windowCloseOrder modelu: brudna forma
-- blokuje zamknięcie (guard), nagrywanie domyka się do podglądu,
-- dekodowanie pliku jest przerywane, podglądy IoS/VoS zostają zachowane,
-- warstwy ulotne są zamykane. Norma: MP-HOST-003, MP-PARITY-118
-- (konsumpcja klawisza po obsłużeniu), docs/PLAN-FALE.md MP-04 pkt 3.
-- Runner: tests/lua/run.lua.

local stub = assert(loadfile("tests/lua/mudlet_stub.lua"))()
stub.install()
_G.arkszept = { crypto = {} }
os.execute('rm -rf "' .. stub.state().config.home .. '"')

local function loadCrypto(name)
  return assert(loadfile("src/arkszept/crypto_lua/" .. name))()
end
_G.arkszept.crypto.sha256 = loadCrypto("sha256.lua")
_G.SHA256_MODULE = setmetatable({}, { __index = function(_, k)
  return _G.arkszept.crypto.sha256[k] end })
_G.arkszept.crypto.hmac = loadCrypto("hmac.lua")
_G.HMAC_MODULE = setmetatable({}, { __index = function(_, k)
  return _G.arkszept.crypto.hmac[k] end })
_G.arkszept.crypto.hkdf = loadCrypto("hkdf.lua")
_G.arkszept.crypto.aes_gcm = loadCrypto("aes_gcm.lua")
_G.arkszept.crypto.x25519 = loadCrypto("x25519.lua")

package.preload["arkszept.audio.runtime"] = function()
  return { new = function() return {} end }
end
package.loaded["arkszept.audio.runtime"] = nil

local MODULES = { "version", "base32", "utf8", "caps", "emoji",
  "gmcp_objects", "ios", "storage", "timers", "wire", "vos", "webm",
  "transport", "wav", "vos_io", "vos_controller", "vos_receiver", "logic",
  "ui", "host", "updater", "wiring" }
for _, name in ipairs(MODULES) do
  package.loaded["arkszept." .. name] = nil
end
for _, name in ipairs(MODULES) do
  package.preload["arkszept." .. name] = function()
    return assert(loadfile("src/arkszept/" .. name .. ".lua"))()
  end
end
local loaded = {}
for _, name in ipairs(MODULES) do
  local m = require("arkszept." .. name)
  assert(m ~= nil, "modul " .. name .. " zwrocil nil")
  loaded[name] = m
  _G.arkszept[name] = m
end

local ui = loaded.ui
local host = loaded.host

local KK = _G.mudlet.key

local function K() return stub.keys() end
local function esc() return stub.fireKey(KK.Escape, 0) end
local function vs() return ui.viewState() end

local function openPanel()
  if not host.isOpen() then host.open() end
  local c = { name = "Esk", genitive = "esk", dative = "eskowi",
    bearer = "szept", history = { { text = "czesc", dir = "in" } },
    encryptOut = false }
  ui.activeContact = c
  ui.contacts = { c }
  host.repaint()
  return c
end

local function fakeIos(opts)
  local c = { encoding = opts.encoding, preview = opts.preview,
    status = opts.status }
  c.cancels = {}
  function c:cancel(reason)
    c.cancels[#c.cancels + 1] = reason
    c.encoding = false
    c.preview = nil
    return true
  end
  return c
end

local function fakeVos(opts)
  local c = { preparing = opts.preparing,
    processingFile = opts.processingFile, preview = opts.preview }
  c.cancels = 0
  c.finishes = {}
  function c:startRecording()
    c.recording = true
    return { fake = true }
  end
  function c:finishRecording(reason, done)
    c.recording = false
    c.preparing = false
    c.finishes[#c.finishes + 1] = reason
    c.preview = { pcmPath = "x", durationMs = 50 }
    if done then done(c.preview, nil) end
    return true
  end
  function c:cancel()
    c.cancels = c.cancels + 1
    c.recording = false
    c.preparing = false
    c.processingFile = false
    c.preview = nil
    return true
  end
  return c
end

-- --- rejestracja natywnego binda Escape (leniwa: pierwsze otwarcie) ---
local function t_registration()
  K().registered = {}
  assert(host.attach(), "attach w stubie")
  host.open()
  local escRecs = 0
  for _, rec in ipairs(K().registered) do
    if rec.keycode == KK.Escape then
      escRecs = escRecs + 1
      assert(rec.modifier == 0, "goły Escape, bez modyfikatorów")
    end
  end
  assert(escRecs == 1, "dokładnie jedna rejestracja Escape, jest: "
    .. escRecs)
  host.close()
  assert(not host.isOpen(), "setup: panel zamknięty, bind zostaje")
end

-- --- zamknięty panel: adapter nie konsumuje klawisza ---
local function t_panel_closed_passes_through()
  ui.openHelp()
  assert(esc() == 1, "binding istnieje i odpala")
  assert(vs().helpOpen == true, "zamknięty panel: warstwa nietknięta")
  ui.closeHelp()
end

-- --- wierzch stosu: emoji nad menu (norma: emoji przed menu) ---
-- MP-08/2 (wer §195): po normie closeOnOpen otwarcie pickera emoji
-- zamyka menu, wiec stan obu warstw osiaga sie w kolejnosci odwrotnej:
-- najpierw emoji, potem menu (menu nie zamyka emoji). Kolejnosc stosu
-- Escape bez zmian: emoji to wierzch.
local function t_emoji_over_menu()
  openPanel()
  ui.onComposerEvent("emoji-toggle")
  ui.toggleMenu()
  assert(vs().menuOpen and vs().emojiOpen, "setup: emoji + menu")
  esc()
  assert(not vs().emojiOpen and vs().menuOpen,
    "Escape najpierw zamyka emoji (wierzch stosu)")
  esc()
  assert(not vs().menuOpen, "drugi Escape zamyka menu")
end

-- --- menu nad bearer (1:1 z normą) ---
local function t_menu_over_bearer()
  openPanel()
  ui.toggleBearerMenu()
  ui.toggleMenu()
  assert(vs().bearerMenuOpen and vs().menuOpen, "setup: bearer + menu")
  esc()
  assert(vs().bearerMenuOpen and not vs().menuOpen,
    "menu nad bearer: najpierw menu")
  esc()
  assert(not vs().bearerMenuOpen, "drugi Escape zamyka bearer")
end

-- --- picker nad warstwą wiadomości (picker reakcji) ---
local function t_picker_over_message_layer()
  local c = openPanel()
  ui.togglePicker()
  ui.onHistoryEvent(c, "react-toggle", "1")
  assert(vs().pickerOpen and vs().reactPickerFor ~= nil,
    "setup: picker + picker reakcji")
  esc()
  assert(not vs().pickerOpen and vs().reactPickerFor ~= nil,
    "najpierw zamyka się picker")
  esc()
  assert(vs().reactPickerFor == nil, "potem warstwa wiadomości")
end

-- --- potwierdzenie usunięcia wpisu jako warstwa ---
local function t_del_confirm_layer()
  local c = openPanel()
  ui.onHistoryEvent(c, "msg-del", "1")
  assert(vs().delConfirmEntry ~= nil, "setup: potwierdzenie usunięcia")
  esc()
  assert(vs().delConfirmEntry == nil,
    "Escape zamyka potwierdzenie usunięcia")
end

-- --- guard formy nad iosEncoding (Escape = Wróć, potem abort obrazu) ---
local function t_form_guard_over_ios_encoding()
  openPanel()
  local ios = fakeIos({ encoding = true })
  ui.setIosController(ios)
  -- Wartości dopiero po ostatnim repaincie: paintForm/reportFormValues
  -- synchronizuje model z polami okna (w stubie puste), więc ustawienie
  -- ich przed repaint-em skasowałoby je.
  ui.setInlineMode("add")
  ui.setInlineValues("add", { name = "Esk", genitive = "INNE",
    dative = "eskowi" })
  ui.guardDirtyForm(function() end)
  assert(ui.guardActive(), "setup: guard widoczny nad brudną formą")
  esc()
  assert(not ui.guardActive(), "Escape na guardzie = Wróć")
  assert(#ios.cancels == 0 and ios.encoding, "encoding nietknięty")
  assert(vs().inlineMode == "add", "forma zostaje otwarta")
  esc()
  assert(#ios.cancels == 1, "drugi Escape przerywa encoding")
  assert(ui.status.text == "Przetwarzanie obrazu przerwane",
    "kanoniczny status obrazu, jest: " .. tostring(ui.status.text))
  ui.cancelInline()
end

-- --- iosEncoding sam: abort + kanoniczny status ---
local function t_ios_encoding_abort()
  openPanel()
  local ios = fakeIos({ encoding = true })
  ui.setIosController(ios)
  assert(esc() == 1, "Escape obsłużony")
  assert(#ios.cancels == 1 and ios.cancels[1] == "user",
    "imageAbort 1:1 (cancel user)")
  assert(ui.status.text == "Przetwarzanie obrazu przerwane",
    "kanoniczny status obrazu")
end

-- --- vosProcessFile sam: abort + kanoniczny status ---
local function t_vos_processing_abort()
  openPanel()
  local v = fakeVos({ preparing = true, processingFile = true })
  ui.setVosController(v)
  esc()
  assert(v.cancels == 1, "voiceAbort przy przetwarzaniu pliku")
  assert(ui.status.text == "Przetwarzanie pliku audio przerwane",
    "kanoniczny status audio, jest: " .. tostring(ui.status.text))
end

-- --- podgląd IoS: cancel bez statusu (1:1 z normą) ---
local function t_ios_preview_cancel()
  openPanel()
  ui.setStatus("sentinel")
  local ios = fakeIos({ preview = { gray = false } })
  ui.setIosController(ios)
  esc()
  assert(#ios.cancels == 1, "podgląd obrazu: cancel")
  assert(ui.status.text == "sentinel", "bez statusu (1:1 z normą)")
end

-- --- nagrywanie VoS: abort + kanoniczny status ---
local function t_recording_abort()
  openPanel()
  local v = fakeVos({})
  ui.setVosController(v)
  assert(ui.vosToggleRecording() == true, "nagrywanie startuje")
  assert(vs().vosRecording == true, "setup: nagrywanie w toku")
  esc()
  assert(v.cancels == 1, "nagrywanie: cancel")
  assert(vs().vosRecording == false, "mirror nagrywania opada")
  assert(ui.status.text == "Nagrywanie przerwane",
    "kanoniczny status nagrywania, jest: " .. tostring(ui.status.text))
end

-- --- podgląd VoS: cancel bez statusu ---
local function t_preview_abort()
  openPanel()
  ui.setStatus("sentinel")
  local v = fakeVos({ preview = { pcmPath = "p", durationMs = 100 } })
  ui.setVosController(v)
  esc()
  assert(v.cancels == 1, "podgląd VoS: cancel")
  assert(v.preview == nil, "podgląd skasowany")
  assert(ui.status.text == "sentinel", "bez statusu (podgląd, nie nagrywanie)")
end

-- --- encode w locie: klawisz konsumowany, dokończenie nie przerywane ---
local function t_encode_in_flight_untouched()
  openPanel()
  local v = fakeVos({ preparing = true })
  ui.setVosController(v)
  assert(esc() == 1, "klawisz konsumowany")
  assert(v.cancels == 0, "dokodowywanie nagrania nie jest przerywane")
  assert(v.preparing == true, "encode w toku")
end

-- --- dekodowanie pliku nad nagrywaniem: jeden abort czyści oba ---
local function t_decode_over_recording()
  openPanel()
  local v = fakeVos({})
  ui.setVosController(v)
  ui.vosToggleRecording()
  v.processingFile = true
  v.preparing = true
  esc()
  assert(v.cancels == 1, "jeden abort")
  assert(ui.status.text == "Przetwarzanie pliku audio przerwane",
    "status dekodowania")
  assert(vs().vosRecording == false,
    "nagrywanie też czyszczone (1:1 z voiceAbort)")
end

-- --- inline: brudno = guard, Wróć, czysto = zamknięcie (regresja) ---
local function t_inline_guard_flow()
  openPanel()
  ui.setInlineMode("edit")
  ui.setInlineValues("edit", { name = "Esk", genitive = "INNE",
    dative = "eskowi" })
  esc()
  assert(vs().inlineMode == "edit" and ui.guardActive(),
    "brudno: guard zamiast zamykania")
  esc()
  assert(not ui.guardActive() and vs().inlineMode == "edit",
    "guard: Escape działa jak Wróć")
  esc()
  assert(vs().inlineMode == nil, "czysto: cancelInline")
end

-- --- widoki pełnoekranowe: sas > help > ttl > settings ---
local function t_view_close_order()
  openPanel()
  ui.openSasView(ui.activeContact)
  ui.openHelp()
  ui.openTtlView()
  ui.openSettingsView()
  local s = vs()
  assert(s.sasViewOpen and s.helpOpen and s.ttlMenuOpen and s.settingsOpen,
    "setup: cztery widoki otwarte")
  esc()
  s = vs()
  assert(not s.sasViewOpen and s.helpOpen and s.ttlMenuOpen
    and s.settingsOpen, "1: sas")
  esc()
  s = vs()
  assert(not s.helpOpen and s.ttlMenuOpen and s.settingsOpen, "2: help")
  esc()
  s = vs()
  assert(not s.ttlMenuOpen and s.settingsOpen, "3: ttl")
  esc()
  s = vs()
  assert(not s.settingsOpen, "4: settings")
end

-- --- zamknięcie okna: brudna forma blokuje ---
local function t_close_blocked_by_dirty_form()
  openPanel()
  ui.setInlineMode("edit")
  ui.setInlineValues("edit", { name = "Esk", genitive = "INNE",
    dative = "eskowi" })
  host.close()
  assert(host.isOpen(), "brudna forma blokuje zamknięcie")
  assert(ui.guardActive(), "guard pokazany przy próbie zamknięcia")
  ui.cancelInline()
end

-- --- zamknięcie okna: nagrywanie domyka się do podglądu ---
local function t_close_finishes_recording()
  openPanel()
  local v = fakeVos({})
  ui.setVosController(v)
  ui.vosToggleRecording()
  host.close()
  assert(not host.isOpen(), "panel zamknięty")
  assert(#v.finishes == 1 and v.finishes[1] == "close",
    "nagrywanie domknięte (reason=close)")
  assert(v.preview ~= nil, "podgląd zachowany")
  assert(vs().vosRecording == false, "mirror nagrywania opada")
end

-- --- zamknięcie okna: dekodowanie pliku przerywane ---
local function t_close_aborts_processing()
  openPanel()
  local v = fakeVos({ preparing = true, processingFile = true })
  ui.setVosController(v)
  host.close()
  assert(not host.isOpen(), "panel zamknięty")
  assert(v.cancels == 1, "dekodowanie przerwane przy zamknięciu")
end

-- --- zamknięcie okna: podglądy zachowane, warstwy ulotne czyszczone ---
local function t_close_preserves_previews_resets_layers()
  openPanel()
  ui.toggleMenu()
  ui.openHelp()
  ui.openSettingsView()
  ui.onComposerEvent("img-pick")
  local ios = fakeIos({ preview = { gray = false } })
  ui.setIosController(ios)
  host.close()
  assert(not host.isOpen(), "panel zamknięty")
  assert(#ios.cancels == 0, "podgląd IoS zachowany (cancel nie wywołany)")
  host.open()
  local s = vs()
  assert(not s.menuOpen and not s.helpOpen and not s.settingsOpen
    and not s.imgPathOpen, "warstwy ulotne zamknięte")
  assert(ios.preview ~= nil, "podgląd nietknięty po zamknięciu")
end

-- --- otwarty panel bez warstw: klawisz niekonsumowany (handled=false) ---
local function t_no_layer_passes_through()
  openPanel()
  esc()
  assert(host.isOpen(), "panel otwarty")
  local s = vs()
  assert(not s.menuOpen and not s.emojiOpen and not s.helpOpen,
    "żadna warstwa nieotwarta — klawisz przechodzi dalej")
end

-- --- picker reakcji bez aktywnego kontaktu: brak renderHistory ---
local function t_react_picker_no_contact()
  local c = openPanel()
  ui.onHistoryEvent(c, "react-toggle", "1")
  assert(vs().reactPickerFor ~= nil, "setup: picker reakcji")
  ui.activeContact = nil
  esc()
  assert(vs().reactPickerFor == nil, "warstwa zamknięta bez kontaktu")
end

-- --- zamknięcie zablokowane guardem wznawia się po odblokowaniu ---
local function t_close_blocked_then_resume()
  openPanel()
  ui.setInlineMode("edit")
  ui.setInlineValues("edit", { name = "Esk", genitive = "INNE",
    dative = "eskowi" })
  host.close()
  assert(host.isOpen() and ui.guardActive(), "zamknięcie zablokowane")
  local resume = ui.guardAction()
  assert(type(resume) == "function", "odłożona akcja zamknięcia")
  ui.cancelInline()
  resume()
  assert(not host.isOpen(), "zamknięcie do końca po odblokowaniu")
end

-- --- zamknięcie z czystą formą edycji: cancelInline w windowCloseOrder ---
local function t_close_clean_edit_form()
  openPanel()
  ui.setInlineMode("edit")
  ui.setInlineValues("edit", { name = "Esk", genitive = "esk",
    dative = "eskowi" })
  assert(not ui.inlineDirty(), "setup: forma zgodna z zapisanymi = czysta")
  host.close()
  assert(not host.isOpen(), "czysta forma nie blokuje zamknięcia")
end

-- --- windowCloseOrder bez kontrolerów VoS (gałąź vosController=false) ---
local function t_close_without_controllers()
  openPanel()
  ui.setVosController(nil)
  host.close()
  assert(not host.isOpen(), "zamknięcie bez kontrolerów")
end

-- --- windowCloseOrder z domyślną akcją (afterBlocked nil) ---
local function t_window_close_default_action()
  openPanel()
  ui.setInlineMode("add")
  ui.setInlineValues("add", { name = "Esk", genitive = "INNE",
    dative = "eskowi" })
  local canClose = ui.windowCloseOrder()
  assert(canClose == false and ui.guardActive(),
    "brudna forma blokuje (bez argumetu)")
  ui.cancelInline()
  local resume = ui.guardAction()
  assert(type(resume) == "function", "domyślna akcja no-op")
  resume()
end

return function()
  t_registration()
  t_panel_closed_passes_through()
  t_no_layer_passes_through()
  t_react_picker_no_contact()
  t_close_blocked_then_resume()
  t_close_clean_edit_form()
  t_close_without_controllers()
  t_window_close_default_action()
  t_emoji_over_menu()
  t_menu_over_bearer()
  t_picker_over_message_layer()
  t_del_confirm_layer()
  t_form_guard_over_ios_encoding()
  t_ios_encoding_abort()
  t_vos_processing_abort()
  t_ios_preview_cancel()
  t_recording_abort()
  t_preview_abort()
  t_encode_in_flight_untouched()
  t_decode_over_recording()
  t_inline_guard_flow()
  t_view_close_order()
  t_close_blocked_by_dirty_form()
  t_close_finishes_recording()
  t_close_aborts_processing()
  t_close_preserves_previews_resets_layers()
end
