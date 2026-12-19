-- MP-04/4: zoom obrazu jako najwyższa warstwa i blokada capture bindu.
-- Norma (www panel.js onDocKeydown, commit 22035f5d): zoomUrl jest
-- WIERZCHOŁKIEM stosu Escape (zamyka się pierwszy, klawisz konsumowany)
-- i PIERWSZĄ pozycją listy blokującej bind głosowy: zoomUrl || form-guard
-- || pendingMenuConfirm || reactPickerFor || delConfirmEntry (menu i
-- emoji są niemodalne — bind przy nich dostępny). openZoom w normie
-- uprzednio domyka warstwy przejściowe (closeTransientLayers: zoom,
-- emoji, menu, bearer, picker, warstwy wiadomości, guard formy).
-- Zoom otwiera kliknięcie w miniaturę historii; zamyka klik w overlay
-- albo Escape. Natywnie overlay jest labelką (klik na labelkę zamyka —
-- brak fullscreen-DOM, jak w UI-D10). Wymagania: MP-HOST-004, MP-PARITY-124.
-- Runner: tests/lua/run.lua.

local stub = assert(loadfile("tests/lua/mudlet_stub.lua"))()
stub.install()
_G.arkszept = { crypto = {} }
os.execute('rm -rf "' .. stub.state().config.home .. '"')
-- Higiena stanu wspoldzielonego: wczesniejsze pliki suite podmieniaja
-- _G.lfs na rekordujaca atrape bez przywrocenia (wiring), a stub
-- instaluje realne mkdir tylko gdy _G.lfs nie jest tablica. Natywna
-- kopia zoomu (storage.saveImagePreview -> io.open "wb") wymaga
-- prawdziwego katalogu profilu, wiec na czas tego pliku przywracamy
-- realne lfs ze stubu, a po zakończeniu oddajemy poprzednia wartosc.
local ORIG_LFS = _G.lfs
_G.lfs = {
  mkdir = function(path)
    os.execute('mkdir -p "' .. tostring(path) .. '"')
    return true
  end,
}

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

-- WIRING_LATE: wiring.lua na końcu main chunku sam wywołuje
-- M.bootstrap(), a bootstrap woła host.attach() — czyli rejestrację
-- natywnego adaptera zoomu. Ładujemy wiring DOPIERO w run(), po teście
-- modelu bez adaptera: wcześniej zoom.adapter jest nil (host.lua przy
-- ładowaniu nie wykonuje attach), więc gałęzie short-circuit warunków
-- adaptera w openZoom/closeZoom są faktycznie osiągalne. Bez tego
-- podziału adapter natywny istniałby od require'a i test nil-adaptera
-- milcząco biegłby po natywnym overlayu.
local MODULES = { "version", "base32", "utf8", "caps", "emoji",
  "gmcp_objects", "ios", "storage", "timers", "wire", "vos", "webm",
  "transport", "wav", "vos_io", "vos_controller", "vos_receiver", "logic",
  "ui", "host", "updater" }
local WIRING_LATE = "wiring"
for _, name in ipairs(MODULES) do
  package.loaded["arkszept." .. name] = nil
end
package.loaded["arkszept." .. WIRING_LATE] = nil
for _, name in ipairs(MODULES) do
  package.preload["arkszept." .. name] = function()
    return assert(loadfile("src/arkszept/" .. name .. ".lua"))()
  end
end
package.preload["arkszept." .. WIRING_LATE] = function()
  return assert(loadfile("src/arkszept/" .. WIRING_LATE .. ".lua"))()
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

local function yes(v, msg) assert(v, msg or "oczekiwano prawdy") end
local function eq(a, b, msg)
  assert(a == b, (msg or "rownosc") .. ": " .. tostring(a)
    .. " ~= " .. tostring(b))
end

local function K() return stub.keys() end
local function esc() return stub.fireKey(KK.Escape, 0) end
local function vs() return ui.viewState() end

local function fakeVos()
  local c = { starts = 0, finishes = {} }
  function c:startRecording(opts)
    c.starts = c.starts + 1
    c.lastOpts = opts
    c.recording = true
    return { fake = true }
  end
  function c:finishRecording(reason, cb)
    c.recording = false
    c.finishes[#c.finishes + 1] = reason
    if cb then cb(nil, nil) end
    return true
  end
  function c:cancel() c.recording = false return true end
  return c
end

local function openPanel()
  -- Bez attach host.open() jest no-op (attached=false) i natywny
  -- adapter zoomu nie zostaje zarejestrowany — wzorzec z
  -- test_escape_layers.lua / test_f4_kbd.lua.
  assert(host.attach(), "attach w stubie")
  if not host.isOpen() then host.open() end
  local c = { name = "Esk", genitive = "esk", dative = "eskowi",
    bearer = "szept", history = { { text = "czesc", dir = "in" } },
    encryptOut = false }
  ui.activeContact = c
  ui.contacts = { c }
  host.repaint()
  return c
end

local function closePanel()
  if host.isOpen() then host.close() end
  ui.activeContact = nil
end

-- Bind głosowy w trybie toggle (PTT domyślnie wyłączone): naciśnięcie
-- = start nagrania (wzorzec freshBindEnv z test_f4_kbd.lua).
local function armToggleBind()
  ui.saveVoiceBind(nil)
  ui.saveVoiceBind({ code = "V" })
  assert(host.applyVoiceBind(), "bind V zarejestrowany")
end

-- Plik wejściowy zoomu musi istnieć na dysku: natywny adapter otwarcia
-- (host.zoomOverlayOpen) kopiuje go przez storage.saveImagePreview
-- (io.open zwraca nil dla brakującego pliku = odmowa otwarcia). Ścieżka
-- w katalogu profilu stubu — bez śmieci poza sandboxem testu.
local ZOOM_FIXTURE = stub.state().config.home .. "/zoom-wejscie.png"
do
  os.execute('mkdir -p "' .. stub.state().config.home .. '"')
  local f = assert(io.open(ZOOM_FIXTURE, "wb"))
  f:write(string.rep("\0", 64))
  f:close()
end
local ENTRY = { image = { path = ZOOM_FIXTURE, width = 20,
  height = 10 } }

-- --- model bez adaptera: gałęzie short-circuit/evaluated warunków
-- --- adaptera w openZoom/closeZoom. Uruchamiany jako PIERWSZY test
-- --- run() — wiring (rejestrujący natywny adapter przez bootstrap)
-- --- ładuje się dopiero po nim, więc zoom.adapter jest tu faktycznie
-- --- nil. Atrapa {} (setZoomAdapter przyjmuje tylko tabelę) pokrywa
-- --- gałęzie evaluated: adapter istnieje, ale open/close nie są
-- --- funkcjami. Po tym teście nie ma powrotu do nil — kolejność
-- --- dalszych testów w run() to natywne adaptery przed atrapami. ---
local function t_zoom_model_bez_adaptera()
  assert(ui.openZoom(ENTRY) == true, "brak adaptera = otwarcie no-op modelu")
  assert(ui.zoomOpen(), "zoom otwarty bez adaptera")
  assert(ui.closeZoom() == true, "zamknięcie bez adaptera")
  assert(not ui.zoomOpen(), "zoom zamknięty bez adaptera")
  ui.setZoomAdapter({})
  assert(ui.openZoom(ENTRY) == true, "adapter bez open = otwarcie no-op")
  assert(ui.zoomOpen(), "zoom otwarty nad adapterem bez open")
  assert(ui.closeZoom() == true, "adapter bez close = zamknięcie no-op")
  assert(not ui.zoomOpen(), "zoom zamknięty nad adapterem bez close")
end

-- --- MP-PARITY-124 / MP-HOST-004: otwarty zoom blokuje bind głosowy ---
local function t_zoom_blocks_voice_bind()
  openPanel()
  local fv = fakeVos()
  ui.setVosController(fv)
  armToggleBind()
  assert(ui.openZoom(ENTRY), "zoom otwarty")
  local before = fv.starts
  stub.fireKey(KK.V, 0)
  assert(fv.starts == before, "bind zablokowany nad zoomem, jest: "
    .. fv.starts)
  assert(ui.zoomOpen(), "zoom pozostaje otwarty po zablokowanym bindzie")
  ui.closeZoom()
  -- MP-06/3 G-B: zjadany strzal zoomowy odswiezyl okno debounce —
  -- kolejne swiadome wcisniecie rozstrzelone zegarem
  stub.advanceClock(1)
  stub.fireKey(KK.V, 0)
  assert(fv.starts == before + 1, "po zamknięciu zoomu bind działa")
  ui.setVosController(nil)
  closePanel()
end

-- --- wierzchołek stosu: zoom nad emoji ---
local function t_escape_closes_zoom_first()
  openPanel()
  -- Zoom otwiera się PO emoji (closeTransientLayers w modelu domyka
  -- emoji przy otwarciu zoomu — jak w normie), więc scenariusz obu
  -- warstw jednocześnie budujemy odwrotnie: emoji nad otwartym zoomem
  -- (emoji nie jest modalne — norma trzyma bind przy nim dostępny).
  assert(ui.openZoom(ENTRY), "zoom otwarty")
  ui.onComposerEvent("emoji-toggle")
  assert(vs().emojiOpen, "setup: emoji otwarte nad zoomem")
  esc()
  assert(not ui.zoomOpen() and vs().emojiOpen,
    "Escape najpierw zamyka zoom (wierzchołek stosu)")
  esc()
  assert(not vs().emojiOpen, "drugi Escape zamyka emoji")
  ui.closeZoom()
  closePanel()
end

-- --- konsumpcja: Escape nad zoomem nie zamyka panelu ---
local function t_escape_zoom_keeps_panel_open()
  openPanel()
  assert(ui.openZoom(ENTRY), "zoom otwarty")
  esc()
  assert(host.isOpen(), "panel otwarty — klawisz skonsumowany przez zoom")
  assert(not ui.zoomOpen(), "zoom zamknięty")
  closePanel()
end

-- --- zamknięcie okna domyka zoom (windowCloseOrder, test modelu) ---
local function t_window_close_closes_zoom()
  openPanel()
  local closes = 0
  ui.setZoomAdapter({ open = function() return true end,
    close = function() closes = closes + 1 end })
  assert(ui.openZoom(ENTRY), "zoom otwarty")
  assert(ui.windowCloseOrder() == true, "model zezwala na zamknięcie")
  assert(not ui.zoomOpen(),
    "zoom zamknięty razem z oknem (windowCloseOrder)")
  assert(closes == 1, "adapter zamknięcia zoomu wywołany, jest: "
    .. closes)
  host.close()
  assert(not host.isOpen(), "panel zamknięty")
  ui.activeContact = nil
end

-- --- openZoom domyka warstwy przejściowe (closeTransientLayers) ---
local function t_open_zoom_closes_transients()
  openPanel()
  ui.onComposerEvent("emoji-toggle")
  ui.toggleMenu()
  ui.showInlineGuard(function() end)
  assert(ui.openZoom(ENTRY), "zoom otwarty")
  assert(not vs().emojiOpen, "emoji domknięte przez otwarcie zoomu")
  assert(not vs().menuOpen, "menu domknięte przez otwarcie zoomu")
  assert(not ui.guardActive(), "guard formy domknięty przez otwarcie zoomu")
  ui.closeZoom()
  ui.removeInlineGuard()
  closePanel()
end

-- --- adapter odmowy: zoom nie zostaje otwarty ---
local function t_zoom_adapter_refused()
  openPanel()
  ui.setZoomAdapter({ open = function() return false end,
    close = function() end })
  assert(ui.openZoom(ENTRY) == false, "odmowa adaptera = zoom nieotwarty")
  assert(not ui.zoomOpen(), "stan zoomu wycofany po odmowie")
  ui.setZoomAdapter(nil)
  closePanel()
end

-- --- adapter z awarią: pcall łączy odmowę i błąd w jedną gałąź ---
local function t_zoom_adapter_error()
  openPanel()
  ui.setZoomAdapter({ open = function() error("awaria adaptera") end,
    close = function() end })
  assert(ui.openZoom(ENTRY) == false, "błąd adaptera = zoom nieotwarty")
  assert(not ui.zoomOpen(), "stan zoomu wycofany po awarii")
  ui.setZoomAdapter(nil)
  closePanel()
end

-- --- natywnie: klik w overlay zamyka zoom i sprząta kopię ---
local function t_native_click_closes_zoom()
  openPanel()
  local origLoaded = package.loaded["arkszept.storage"]
  local origPreload = package.preload["arkszept.storage"]
  local storage = { removals = 0 }
  function storage.saveImagePreview(kind, path)
    storage.lastKind, storage.lastPath = kind, path
    return "/tmp/zoom-kopia.png"
  end
  function storage.removeImageFiles(entry)
    storage.removals = storage.removals + 1
    storage.lastRemoved = entry.path
    return true
  end
  package.loaded["arkszept.storage"] = nil
  package.preload["arkszept.storage"] = function() return storage end
  host.previewImage(ENTRY)
  assert(ui.zoomOpen(), "podgląd otwiera zoom w modelu")
  assert(stub.state().widgets.byName["arkszeptPanel/imgprev/preview"]
    ~= nil, "overlay namalowany")
  yes(stub.click("arkszeptPanel/imgprev/preview"))
  assert(not ui.zoomOpen(), "klik zamyka zoom w modelu")
  eq(storage.removals, 1, "zamknięcie usuwa kopię")
  eq(storage.lastRemoved, "/tmp/zoom-kopia.png")
  package.loaded["arkszept.storage"] = origLoaded
  package.preload["arkszept.storage"] = origPreload
  closePanel()
end

-- --- natywnie: overlay 1:1 z norma www (.img-zoom panel.js L607-609) ---
-- Geometria odnosi się do domyślnego okna 360x560 (computeSize):
-- scrim = CAŁY panel (inset: 0), obraz naturalny capped 96% panelu
-- (maxW=345, maxH=537) BEZ powiększania, wycentrowany. Fixture 20x10
-- -> 20x10 przy (170, 275).
local function t_native_zoom_fullpanel_geometry()
  openPanel()
  local origLoaded = package.loaded["arkszept.storage"]
  local origPreload = package.preload["arkszept.storage"]
  package.loaded["arkszept.storage"] = nil
  package.preload["arkszept.storage"] = function()
    return {
      saveImagePreview = function() return "/tmp/zoom-kopia.png" end,
      removeImageFiles = function() return true end,
    }
  end
  host.previewImage(ENTRY)
  package.loaded["arkszept.storage"] = origLoaded
  package.preload["arkszept.storage"] = origPreload
  assert(ui.zoomOpen(), "podgląd otwiera zoom w modelu")
  local st = stub.state().widgets
  local scrim = st.byName["arkszeptPanel/imgprev/scrim"]
  yes(scrim, "scrim na całym panelu")
  eq(scrim.x, 0, "scrim: x = inset 0")
  eq(scrim.y, 0, "scrim: y = inset 0")
  eq(scrim.w, 360, "scrim: szerokość = panel")
  eq(scrim.h, 560, "scrim: wysokość = panel")
  local prev = st.byName["arkszeptPanel/imgprev/preview"]
  yes(prev, "overlay namalowany")
  eq(prev.w, 20, "zoom: naturalna szerokość (bez upscalingu)")
  eq(prev.h, 10, "zoom: naturalna wysokość (bez upscalingu)")
  eq(prev.x, 170, "zoom: x wyśrodkowane")
  eq(prev.y, 275, "zoom: y wyśrodkowane")
  yes(stub.click("arkszeptPanel/imgprev/scrim"),
    "klik w scrim zamyka zoom")
  assert(not ui.zoomOpen(), "scrim zamyka zoom jak overlay")
  closePanel()
end

-- --- natywnie: "Otwórz poza Mudletem" — openUrl(file://) bez zamykania ---
local function t_native_zoom_external_button()
  openPanel()
  local origLoaded = package.loaded["arkszept.storage"]
  local origPreload = package.preload["arkszept.storage"]
  package.loaded["arkszept.storage"] = nil
  package.preload["arkszept.storage"] = function()
    return {
      saveImagePreview = function() return "/tmp/zoom-kopia.png" end,
      removeImageFiles = function() return true end,
    }
  end
  host.previewImage(ENTRY)
  package.loaded["arkszept.storage"] = origLoaded
  package.preload["arkszept.storage"] = origPreload
  local st = stub.state()
  local ext = st.widgets.byName["arkszeptPanel/imgprev/external"]
  yes(ext, "przycisk otwarcia poza klientem")
  eq(ext.x, 188, "przycisk: x prawy dolny róg")
  eq(ext.y, 526, "przycisk: y prawy dolny róg")
  eq(ext.w, 160, "przycisk: szerokość")
  eq(ext.h, 22, "przycisk: wysokość")
  eq(st.widgets.echoes["arkszeptPanel/imgprev/external"][1],
    "Otwórz poza Mudletem", "etykieta ze źródła kanonicznego")
  local n = #st.openUrls
  yes(stub.click("arkszeptPanel/imgprev/external"))
  eq(#st.openUrls, n + 1, "klik otwiera dokładnie jeden URL")
  eq(st.openUrls[#st.openUrls], "file:///tmp/zoom-kopia.png",
    "URL wskazuje kanoniczną kopię obrazu")
  assert(ui.zoomOpen(), "zoom zostaje otwarty — podgląd w przeglądarce")
  closePanel()
end

-- --- natywnie: gałęzie fallbacku — brak openUrl i brak rejestru UI_TEXTS ---
local function t_native_zoom_external_fallbacks()
  openPanel()
  local origLoaded = package.loaded["arkszept.storage"]
  local origPreload = package.preload["arkszept.storage"]
  package.loaded["arkszept.storage"] = nil
  package.preload["arkszept.storage"] = function()
    return {
      saveImagePreview = function() return "/tmp/zoom-kopia.png" end,
      removeImageFiles = function() return true end,
    }
  end
  -- gałąź: openUrl niedostępne (starsze środowisko) — klik nietknięty,
  -- zoom otwarty, zero otwarć
  local origOpen = _G.openUrl
  _G.openUrl = nil
  host.previewImage(ENTRY)
  local urlsBefore = #stub.state().openUrls
  yes(stub.click("arkszeptPanel/imgprev/external"), "klik bez openUrl nietknięty")
  eq(#stub.state().openUrls, urlsBefore, "brak openUrl = brak otwarcia")
  assert(ui.zoomOpen(), "zoom nietknięty bez openUrl")
  _G.openUrl = origOpen
  -- gałąź: UI_TEXTS = nil — etykieta przycisku z fallbacku kanonicznego
  local origTexts = ui.UI_TEXTS
  ui.UI_TEXTS = nil
  host.previewImage(ENTRY)
  local lines = stub.state().widgets.echoes["arkszeptPanel/imgprev/external"]
  eq(lines[#lines], "Otwórz poza Mudletem",
    "fallback tekstu przy braku rejestru UI_TEXTS")
  ui.UI_TEXTS = {}
  local n = #lines
  host.previewImage(ENTRY)
  eq(stub.state().widgets.echoes["arkszeptPanel/imgprev/external"][n + 1],
    "Otwórz poza Mudletem",
    "fallback tekstu przy rejestrze bez klucza")
  ui.UI_TEXTS = origTexts
  -- gałąź: wpis bez wymiarów (stara wiadomość) — cap box 96% panelu
  local NODIMS = { image = { path = ZOOM_FIXTURE } }
  host.previewImage(NODIMS)
  local prev = stub.state().widgets.byName["arkszeptPanel/imgprev/preview"]
  eq(prev.w, 345, "cap box: 96% szerokości panelu")
  eq(prev.h, 537, "cap box: 96% wysokości panelu")
  eq(prev.x, 7, "cap box: wyśrodkowany x")
  eq(prev.y, 11, "cap box: wyśrodkowany y")
  package.loaded["arkszept.storage"] = origLoaded
  package.preload["arkszept.storage"] = origPreload
  closePanel()
end

-- --- natywnie: Escape zamyka zoom przed pozostałymi warstwami ---
local function t_native_escape_over_zoom()
  openPanel()
  local origLoaded = package.loaded["arkszept.storage"]
  local origPreload = package.preload["arkszept.storage"]
  package.loaded["arkszept.storage"] = nil
  package.preload["arkszept.storage"] = function()
    return {
      saveImagePreview = function() return "/tmp/zoom-kopia.png" end,
      removeImageFiles = function() return true end,
    }
  end
  host.previewImage(ENTRY)
  package.loaded["arkszept.storage"] = origLoaded
  package.preload["arkszept.storage"] = origPreload
  assert(ui.zoomOpen(), "setup: zoom otwarty")
  esc()
  assert(not ui.zoomOpen(), "Escape zamyka zoom")
  assert(host.isOpen(), "panel nietknięty — klawisz skonsumowany")
  closePanel()
end

local function run()
  -- Adapter nil tylko przed załadowaniem wiringu (bootstrap wiringu
  -- woła host.attach — patrz komentarz przy MODULES). Najpierw test
  -- modelu bez adaptera, potem doładuj wiring (natywny adapter), dalej
  -- kolejność natywne → atrapy: testy na natywnym adapterze muszą iść
  -- PRZED podmianami na atrapy — setZoomAdapter(nil) jest celowo no-op
  -- (strażnik typu, pokrywany przez te testy), więc po atrape nie ma
  -- publicznego powrotu do adaptera natywnego.
  t_zoom_model_bez_adaptera()
  local mW = require("arkszept." .. WIRING_LATE)
  assert(mW ~= nil, "modul wiring zwrocil nil")
  _G.arkszept[WIRING_LATE] = mW
  local order = {
    t_zoom_blocks_voice_bind,
    t_escape_closes_zoom_first,
    t_escape_zoom_keeps_panel_open,
    t_open_zoom_closes_transients,
    t_native_click_closes_zoom,
    t_native_zoom_fullpanel_geometry,
    t_native_zoom_external_button,
    t_native_zoom_external_fallbacks,
    t_native_escape_over_zoom,
    t_window_close_closes_zoom,
    t_zoom_adapter_refused,
    t_zoom_adapter_error,
  }
  for _, fn in ipairs(order) do fn() end
  _G.lfs = ORIG_LFS
end

return run
