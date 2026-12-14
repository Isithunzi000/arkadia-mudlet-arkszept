-- Testy M7a — IoS (obrazy): modul ios.lua (port ios.js 1:1), bramki
-- wysylki (szyfrowanie/caps/cooldown/budzet), odbior z fallbackiem,
-- sniff PNG/JPEG z dysku. Port: rp ios.js + index.ts iosSend/handleImage
-- (sekcja U5) + wire buildImageInner. Runner: tests/lua/run.lua.
-- Adaptacje (M4-D6) per przypadek: brak canvas/WASM — bajty PNG/JPEG
-- as-is z dysku (PLAN M7), podglad w labelu z wykrywalnym fallbackiem.

local function read(path)
  local f = assert(io.open(path, "rb"), "brak pliku: " .. path)
  local s = f:read("*a")
  f:close()
  return s
end

local SRC = {
  ui = read("src/arkszept/ui.lua"),
  logic = read("src/arkszept/logic.lua"),
  wiring = read("src/arkszept/wiring.lua"),
  storage = read("src/arkszept/storage.lua"),
  host = read("src/arkszept/host.lua"),
}

local function assertIn(good, hay, what)
  assert(string.find(hay, good, 1, true), what .. " nie zawiera: " .. good)
end
local function assertNotIn(bad, hay, what)
  assert(not string.find(hay, bad, 1, true),
    what .. " nadal zawiera: " .. bad)
end

local function fnBody(src, name)
  local i = string.find(src, "function " .. name .. "(", 1, true)
  if not i then
    i = string.find(src, "function M." .. name .. "(", 1, true)
  end
  assert(i, "brak funkcji " .. name)
  return string.sub(src, i, i + 4000)
end

-- ============ I1: modul ios.lua — port ios.js 1:1 (budzety, presety) ============

local function loadIos()
  local ok, ios = pcall(function()
    return assert(loadfile("src/arkszept/ios.lua"))()
  end)
  assert(ok and ios, "brak modulu src/arkszept/ios.lua")
  return ios
end

local function t_i1_ios_stale()
  local ios = loadIos()
  assert(ios.IMAGE_MAX_DIM == 1024, "IMAGE_MAX_DIM 1024 (I3)")
  assert(ios.IMAGE_CAPTION_MAX_BYTES == 100, "caption 100 B (pkt 15.2)")
  assert(ios.IMAGE_MAX_LINES == 6, "cap 6 linii (I1)")
  assert(ios.IOS_COOLDOWN_MS == 120000, "cooldown 120 s (I2)")
  assert(ios.IOS_COOLDOWN_LS_KEY == "arkszept.v3.ios.cooldown",
    "klucz cooldownu 1:1 z rp")
  assert(ios.IMAGE_FORMAT_WEBP == 0 and ios.IMAGE_FORMAT_AVIF == 3,
    "formaty drutu: WebP=0, AVIF=3 (I5)")
end

local function t_i1_ios_arytmetyka()
  local ios = loadIos()
  -- imageLines: b32 = ceil(8n/5), linia = 3736 znakow, min 1 linia
  assert(ios.imageLines(0) == 1, "imageLines(0) = 1")
  assert(ios.imageLines(1) == 1, "imageLines(1) = 1")
  assert(ios.imageLines(2335) == 1, "imageLines(2335) = 1 (pelna linia)")
  assert(ios.imageLines(2336) == 2, "imageLines(2336) = 2")
  assert(ios.imageFits(0) and not ios.imageFits(10 ^ 9),
    "imageFits: cap 6 linii")
  -- budget: N * 2335 - 33 (narzut ramki MSG+GCM+IMAGE)
  assert(ios.imageBudgetBytes(6) == 6 * 2335 - 33, "budget 6 linii")
  assert(ios.imageBudgetBytes(1) == 2335 - 33, "budget 1 linii")
  -- 6-liniowy budzet MUSI sie miescic w 6 liniach (inwariant drabinki)
  assert(ios.imageFits(ios.imageBudgetBytes(6)), "budget(6) miesci sie w 6")
end

local function t_i1_ios_presety()
  local ios = loadIos()
  local avif = ios.IOS_PRESETS and ios.IOS_PRESETS.avif
  local webp = ios.IOS_PRESETS and ios.IOS_PRESETS.webp
  assert(avif and webp, "IOS_PRESETS: avif + webp")
  assert(#avif.color == 10 and #avif.gray == 10, "avif: 10 rungow")
  assert(#webp.color == 6 and #webp.gray == 6, "webp: 6 rungow")
  assert(avif.color[1][1] == 1024 and avif.color[1][2] == 40,
    "avif: pierwszy rung [1024,40]")
  assert(webp.color[1][1] == 640 and webp.color[1][2] == 30,
    "webp: pierwszy rung [640,30]")
  assert(avif.color[10][1] == 480 and avif.color[10][2] == 20,
    "avif: ostatni rung [480,20]")
  -- gray WebP przemierzone 2026-12-14 (rp ios.js:254-279): chroma po
  -- grayscale(1) stala, wiec dwa ostatnie rungi gray dostaja +10 jakosci
  -- w budzecie color (400/q40 -> q50, 320/q40 -> q50).
  assert(webp.gray[5][1] == 400 and webp.gray[5][2] == 50,
    "webp: gray rung 5 [400,50]")
  assert(webp.gray[6][1] == 320 and webp.gray[6][2] == 50,
    "webp: gray rung 6 [320,50]")
  -- rungi scisle malejace po wymiarze (drabinka auto-doboru 15.4)
  for _, t in ipairs({ avif.color, avif.gray, webp.color, webp.gray }) do
    for i = 2, #t do
      assert(t[i][1] <= t[i - 1][1], "drabinka: wymiary nierosnace")
    end
  end
end

local function t_i2_cooldown_clampy()
  local ios = loadIos()
  local now = 1000000
  assert(ios.cooldownRemaining(now, nil) == 0, "brak wpisu = 0 (fail-open)")
  assert(ios.cooldownRemaining(now, "smieci") == 0, "nieparsowalny = 0")
  assert(ios.cooldownRemaining(now, tostring(now + 5000)) == 120000,
    "timestamp z przyszlosci = pelne 120 s")
  assert(ios.cooldownRemaining(now, tostring(now - 60000)) == 60000,
    "polowa okresu = 60 s")
  assert(ios.cooldownRemaining(now, tostring(now - 120000)) == 0,
    "dokladnie okres = 0")
  assert(ios.cooldownRemaining(now, tostring(now - 200000)) == 0,
    "po okresie = 0 (clamp)")
end

-- ============ Straznicy: sendImage/handleImage w logice, dispatch, UI ============

local function t_i3_straznicy_logika()
  for _, s in ipairs({ "function M.sendImage", "function M.handleImage",
                       "function M.imageLabelText", "function M.sniffImage" }) do
    assertIn(s, SRC.logic, "IoS (logika)")
  end
  local body = fnBody(SRC.logic, "M.sendImage")
  assertIn("encryptOut", body, "sendImage (bramka szyfrowania U7a)")
  assertIn("peerCaps", body, "sendImage (caps bit1)")
  assertIn("imageFits", body, "sendImage (budzet linii I1)")
  assertIn("buildImageInner", body, "sendImage (ramka IMAGE)")
  assertIn("iosCooldownLeft", body, "sendImage (bramka cooldownu I2)")
  assertIn("iosCooldownStart", body, "sendImage (start cooldownu po transporcie)")
  local hd = fnBody(SRC.logic, "M.handleImage")
  assertIn("onImageReceived", hd, "handleImage (hook podgladu)")
  assertIn("IMAGE_MAX_LINES", hd, "handleImage (I1: cap 6 linii)")
end

local function t_i3_straznicy_wiring()
  local body = fnBody(SRC.wiring, "onFrame")
  assertIn('frame.kind == "image"', body, "wiring (galaz IMAGE)")
  assertIn("handleImage", body, "wiring (dispatch do logiki)")
  assertIn("onImageReceived", SRC.wiring, "wiring (adapter podgladu)")
  assertIn("oryginał zapisany", SRC.wiring, "wiring (fallback z sciezka)")
  assertIn("saveImageBytes", SRC.wiring, "wiring (zapis bajtow do profilu)")
end

local function t_i3_straznicy_storage()
  assertIn("function M.saveImageBytes", SRC.storage,
    "storage (zapis bajtow obrazu)")
end

local function t_i3_straznicy_ui()
  assertIn('data-event="img-pick"', SRC.ui, "ui (przycisk aktywny)")
  assertIn("arkszept-img-cd", SRC.ui, "ui (odliczanie cooldownu na ikonie)")
  assertIn("arkszept-msg-image", SRC.ui, "ui (klasa dymka z obrazem)")
  assertIn('data-event="img-send"', SRC.ui, "ui (wysylka sciezki)")
  assertIn('data-event="img-path"', SRC.ui, "ui (pole sciezki)")
  assertIn("showImageEntry", SRC.ui, "ui (podglad w labelu)")
  -- M8d (E2E AppImage 5.0.1): setBackgroundImage NIE zwraca false przy
  -- niewczytanym pliku (res zawsze nil) — detekcja przez getLabelSizeHint
  -- porownane z wymiarami z ramki IoS; bez tego fallback AVIF/WebP nigdy
  -- nie wchodzi w prawdziwym Mudlecie
  local bodyImg = fnBody(SRC.ui, "showImageEntry")
  assertIn("getLabelSizeHint", bodyImg, "showImageEntry (detekcja WebP)")
  assertIn("rewindImageLabels", SRC.ui, "ui (teardown rewinding, wzorzec A5)")
  local body = fnBody(SRC.ui, "onComposerEvent")
  assertIn("img-pick", body, "onComposerEvent (img-pick)")
  assertIn("img-send", body, "onComposerEvent (img-send)")
end

-- ============ Regresje wykryte przez smoke M7a (fala M7a, 2026-10-06) ============

local function t_i3_regresje_wiring()
  -- newContactMachine2() bez opts padal przy pierwszym kontakcie;
  -- fabryka musi dostarczyc keygen, persist, timery, caps, snapshot
  assertIn("local function buildMachine", SRC.wiring, "wiring (fabryka maszyn)")
  local bm = fnBody(SRC.wiring, "buildMachine")
  assertIn("generateKeyPair", bm, "buildMachine (keygen)")
  assertIn("persist", bm, "buildMachine (persist snapshotu)")
  assertIn("snapshot", bm, "buildMachine (snapshot z dysku)")
  assertIn("caps = M.currentCaps()", bm, "buildMachine (dynamiczne caps)")
  assertIn("stirEntropy", SRC.wiring, "wiring (karmienie puli entropii)")
  assertIn("newEntropyPool", SRC.wiring, "wiring (pula entropii WIRE-v2 pkt 9)")
  assertIn("makeKeygen2", SRC.wiring, "wiring (wodospad keygen)")
  -- appendHistory/pushCapped bez capu = crash przy porownaniu (#arr > nil)
  -- w kazdym receive; cap obowiazkowy (regresja: nil cap w M4)
  local ah = fnBody(SRC.logic, "M.appendHistory")
  assertIn("HISTORY_CAP", ah, "appendHistory (cap obowiazkowy)")
  -- timers zwracal id zamiast klucza — clearTimeoutFn nie umial zwalniac
  local timers = read("src/arkszept/timers.lua")
  assertIn("return key", timers, "timers (klucz, nie id)")
end

-- ============ Funkcyjnie: bramki wysylki, echo -> cooldown, odbior ============

local sent = {}
local prefs = {}
local logic

local function loadLogic()
  sent = {}
  prefs = {}
  _G.loadPrefs = function(k) return prefs[k] end
  _G.savePrefs = function(k, v) prefs[k] = v end
  -- runner nie czysci package.loaded miedzy suitami: wyrzucamy moduly
  -- stubowane w tej suicie, zeby pozniejsze (test_reactions) zarejestrowaly
  -- wlasne stuby na swiezo
  for _, m in ipairs({ "arkszept.utf8", "arkszept.ios", "arkszept.wire",
                       "arkszept.transport", "arkszept.logic" }) do
    package.loaded[m] = nil
  end
  package.preload["arkszept.utf8"] = function()
    return assert(loadfile("src/arkszept/utf8.lua"))()
  end
  package.preload["arkszept.ios"] = function()
    return assert(loadfile("src/arkszept/ios.lua"))()
  end
  package.preload["arkszept.wire"] = function()
    local w = assert(loadfile("src/arkszept/wire.lua"))()
    w.parseFrame2 = function() return { type = "msg", counter = 42 } end
    return w
  end
  package.preload["arkszept.transport"] = function()
    return {
      sendFrameLines = function(rc, frame, msgId)
        sent[#sent + 1] = { name = rc.name, msgId = msgId }
        return { ok = true, status = "wyslano", sentLines = 1, totalLines = 1 }
      end,
      send = function() return { ok = true } end,
    }
  end
  _G.arkszept = { utf8 = require("arkszept.utf8") }
  logic = assert(loadfile("src/arkszept/logic.lua"))()
  return logic
end

local function mkContact(name, peerCaps)
  return {
    name = name,
    dative = name, genitive = name,
    encryptOut = true,
    bearer = "szept",
    history = {},
    unseenCount = 0,
    machine = {
      state = "sparowany",
      peerCaps = peerCaps,
      fp8 = { 0xab },
      session = {
        active = true,
        seal = function() return { ok = true, frame = { 9 } } end,
      },
    },
  }
end

local SMALL_IMG = { format = 1, width = 10, height = 12,
                    caption = "", bytes = { 1, 2, 3, 4, 5 } }

local function t_i4_gates_szyfrowanie_caps()
  local lg = loadLogic()
  local c = mkContact("Peer", 2)
  -- U7a: obrazy = ramki szyfrowane (interlock, nie tylko disabled)
  c.encryptOut = false
  local r = lg.sendImage(c, SMALL_IMG)
  assert(not r.ok and string.find(r.reason, "szyfrowania", 1, true),
    "gate: encryptOut OFF odrzuca obraz")
  -- caps: peer bez bit1 (stary plugin) = odmowa z wyjasnieniem
  c.encryptOut = true
  c.machine.peerCaps = 0x10 -- tylko bit4 (reakcje)
  r = lg.sendImage(c, SMALL_IMG)
  assert(not r.ok and string.find(r.reason, "wersj", 1, true),
    "gate: caps bez bit1 odrzuca")
  c.machine.peerCaps = 2
  r = lg.sendImage(c, SMALL_IMG)
  assert(r.ok, "caps bit1 = wysylka dozwolona")
end

local function t_i4_gates_cooldown_i_budzet()
  local lg = loadLogic()
  local ios = require("arkszept.ios")
  local c = mkContact("Peer", 2)
  -- cooldown aktywny (60 s zostalo) = odmowa
  prefs[ios.IOS_COOLDOWN_LS_KEY] = tostring(lg.nowMs() - 60000)
  local r = lg.sendImage(c, SMALL_IMG)
  assert(not r.ok and string.find(r.reason,
    "Kolejny obraz możesz wysłać po zakończeniu odliczania", 1, true),
    "gate: cooldown odmawia kanonicznym tekstem normy")
  prefs[ios.IOS_COOLDOWN_LS_KEY] = nil
  -- budzet I1: bajty ponad 6 linii = odmowa (as-is, bez konwersji)
  local big = { format = 1, width = 10, height = 10, caption = "",
                bytes = {} }
  for i = 1, ios.imageBudgetBytes(6) + 1 do big.bytes[i] = 7 end
  r = lg.sendImage(c, big)
  assert(not r.ok and string.find(r.reason, "przekracza limit 6 linii", 1, true),
    "gate: ponad budzet 6 linii odrzuca kanonicznym tekstem normy")
end

local function t_i4_gates_telepatia_linie()
  local lg = loadLogic()
  local ios = require("arkszept.ios")
  local c = mkContact("Peer", 2)
  c.bearer = "telepatia"
  -- obraz mieszczacy sie w 6 liniach szeptu, ale ponad cap 2 linii
  -- telepatii — dynamiczny limit normy z wyroznikiem telepatii.
  local wide = { format = 1, width = 10, height = 10, caption = "",
                 bytes = {} }
  for i = 1, ios.imageBudgetBytes(2) + 1 do wide.bytes[i] = 7 end
  local r = lg.sendImage(c, wide)
  assert(not r.ok and string.find(r.reason,
    "przekracza limit 2 linii na telepatię", 1, true),
    "gate: cap telepatii odrzuca dynamicznym tekstem normy")
end

local function t_i4_wysylka_transport_cooldown()
  local lg = loadLogic()
  local ios = require("arkszept.ios")
  local wire = require("arkszept.wire")
  local c = mkContact("Peer", 2)
  local r = lg.sendImage(c, { format = 1, width = 320, height = 200,
                              caption = "z drabiny", bytes = { 9, 9, 9 } })
  assert(r.ok, "wysylka PNG as-is OK")
  assert(#sent == 1 and sent[1].name == "Peer", "ramka poszla na drut")
  local e = c.history[1]
  assert(e and e.dir == "out" and e.status == "wyslano", "wpis po transporcie")
  assert(e.text == "obraz (320×200) — z drabiny", "etykieta 1:1 z rp")
  assert(e.image and e.image.format == 1 and e.image.caption == "z drabiny",
    "meta obrazu w wpisie")
  -- MP-02: wynik i cooldown powstaja po transporcie, nie po echu.
  local cooldown = prefs[ios.IOS_COOLDOWN_LS_KEY]
  assert(cooldown ~= nil, "po transporcie: cooldown start")
  local msgId = wire.msgIdFromCounter(42)
  local v = lg.handleEcho("Peer", wire.MARKER2 .. msgId, nil)
  assert(v == "hide" and e.status == "wyslano", "echo: techniczna korelacja")
  assert(prefs[ios.IOS_COOLDOWN_LS_KEY] == cooldown, "echo nie restartuje cooldownu")
  assert(lg.iosCooldownLeft() > 0, "cooldownLeft > 0 po starcie")
  -- drugi obraz od razu = odmowa
  local r2 = lg.sendImage(c, SMALL_IMG)
  assert(not r2.ok, "drugi obraz w cooldownie odrzucony")
end

local function t_i5_odbior_entry_i_hook()
  local lg = loadLogic()
  local c = mkContact("Peer", 2)
  c.desync = true
  local got = nil
  lg.onImageReceived = function(cc, entry) got = { cc, entry } return true end
  local fb = 0
  lg.onImageFallback = function() fb = fb + 1 end
  local img = { format = 1, width = 40, height = 30, ttlSec = 60,
                caption = { 111, 98, 114, 97, 122 },
                bytes = { 1, 2, 3 } }
  lg.handleImage(c, img, 7, 2)
  assert(got and got[2] == c.history[1], "hook dostal wpis z historii")
  local e = c.history[1]
  assert(e.dir == "in" and e.kind == "msg", "wpis przychodzacy")
  assert(e.text == "obraz (40×30) — obraz", "etykieta z caption")
  assert(e.image.format == 1 and e.image.caption == "obraz",
    "caption zdekodowany z bajtow")
  assert(e.ttlSec == 60 and e.counter == 7, "TTL (U5) i licznik z ramki")
  assert(c.desync == false, "pomyslny odbior kasuje desync")
  assert(fb == 0, "hook true = bez fallbacku")
  -- hook false = fallback (adapter decyduje o komunikacie ze sciezka)
  lg.onImageReceived = function() return false end
  lg.handleImage(c, img, 8, 2)
  assert(fb == 1, "hook false = fallback wywolany")
end

local function t_i5_odbior_cap_linii()
  local lg = loadLogic()
  local c = mkContact("Peer", 2)
  local img = { format = 1, width = 10, height = 10, caption = {},
                bytes = { 1 } }
  lg.handleImage(c, img, 9, 7) -- 7 linii > cap 6 = blad protokolu
  local e = c.history[1]
  assert(e and e.dir == "info" and e.kind == "error"
    and string.find(e.text, "limit", 1, true),
    "I1: ponad 6 linii = notka o bledzie, zero wpisu obrazu")
end

local function t_i6_sniff_png_jpeg()
  local lg = loadLogic()
  -- PNG: sygnatura + IHDR (wymiary BE na pozycjach 16-23)
  local png = { 137, 80, 78, 71, 13, 10, 26, 10 }
  png[13] = 73 png[14] = 72 png[15] = 68 png[16] = 82
  -- width = 320 (0x140), height = 200 (0xC8)
  png[17] = 0 png[18] = 0 png[19] = 1 png[20] = 64
  png[21] = 0 png[22] = 0 png[23] = 0 png[24] = 200
  local s = lg.sniffImage(png)
  assert(s and s.format == 1 and s.width == 320 and s.height == 200,
    "sniff PNG: format 1 + wymiary z IHDR")
  -- JPEG: FFD8 + SOF0 (0xC0) z wymiarami
  local jpg = { 255, 216, 255, 224, 0, 16 }
  for i = 7, 20 do jpg[i] = 0 end
  jpg[21] = 255 jpg[22] = 192 -- SOF0
  jpg[23] = 0 jpg[24] = 11    -- dlugosc segmentu
  jpg[25] = 8                 -- precyzja
  jpg[26] = 0 jpg[27] = 30    -- height = 30
  jpg[28] = 0 jpg[29] = 40    -- width = 40
  s = lg.sniffImage(jpg)
  assert(s and s.format == 2 and s.width == 40 and s.height == 30,
    "sniff JPEG: format 2 + wymiary z SOF")
  -- smieci = nil (odmowa wysylki, nie zgadywanie)
  assert(lg.sniffImage({ 1, 2, 3, 4, 5, 6 }) == nil, "sniff: smieci = nil")
  assert(lg.sniffImage({}) == nil, "sniff: pusto = nil")
end

local function t_i6_brak_wysylki_as_is()
  assertNotIn("function M.sendImageFile", SRC.logic,
    "stara wysylka PNG/JPEG as-is zostala usunieta")
  assertNotIn("lg.sendImageFile", SRC.ui,
    "UI nie omija decode/re-encode/preview")
  assertIn("preview.previewPath or preview.decodedPath", SRC.host,
    "miniatura i zoom pokazuja obraz po kompresji")
  assertIn("local result = logic.sendImage(contact, image)", SRC.wiring,
    "wynik transportu jest sprawdzany po zapisie podgladu")
  assertIn("if image.path and (not result or result.ok ~= true)", SRC.wiring,
    "odrzucona wysylka wykrywa osierocona kopie")
  assertIn("storage.removeImageFiles({ path = image.path })", SRC.wiring,
    "odrzucona wysylka usuwa kopie z profilu")
end

local function t_i7_ttl_i_ewiccja_zwalniaja_pliki()
  local lg = loadLogic()
  local c = mkContact("Peer", 2)
  lg.contacts = { c }
  local purged = {}
  lg.onImagePurge = function(image) purged[#purged + 1] = image end
  local image = { path = "/profil/arkszept/img/ttl.png", format = 1 }
  c.history[1] = { dir = "in", image = image, expiresAt = 1000 }
  assert(lg.sweepExpired(1001) == 1, "TTL usuwa wpis")
  assert(purged[1] == image, "TTL przekazuje zapisane bajty do kasowania")
  assert(#c.history == 0, "wpis TTL zniknal")

  local oldest = { path = "/profil/arkszept/img/ewiccja.png", format = 1 }
  c.history[1] = { dir = "in", image = oldest }
  for i = 1, 500 do lg.appendHistory(c, { dir = "info", text = tostring(i) }) end
  assert(purged[2] == oldest, "cap historii zwalnia pliki najstarszego obrazu")
  assert(#c.history == 500, "cap historii nadal 500")
end

return function()
  t_i1_ios_stale()
  t_i1_ios_arytmetyka()
  t_i1_ios_presety()
  t_i2_cooldown_clampy()
  t_i3_straznicy_logika()
  t_i3_straznicy_wiring()
  t_i3_straznicy_storage()
  t_i3_straznicy_ui()
  t_i3_regresje_wiring()
  t_i4_gates_szyfrowanie_caps()
  t_i4_gates_cooldown_i_budzet()
  t_i4_gates_telepatia_linie()
  t_i4_wysylka_transport_cooldown()
  t_i5_odbior_entry_i_hook()
  t_i5_odbior_cap_linii()
  t_i6_sniff_png_jpeg()
  t_i6_brak_wysylki_as_is()
  t_i7_ttl_i_ewiccja_zwalniaja_pliki()
end
