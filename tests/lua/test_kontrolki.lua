-- Testy M5b — port rp test_protocol.py M5 wg M4-D4 (7 przypadków:
-- flag_default_on, flag_not_serialized, checkbox_ui, wipe_always_encrypted,
-- plaintext_mirror, l10_checkbox_drives_shield, menu_present) +
-- test_w8_fala_c.py F-3/F-4 (2 przypadki).
-- TRANSFER DO M9 (reguła M4-D4 — fala wg funkcji docelowej): F-6
-- (sendVosPreview, guard pustych odbiorców) i F-10 (planMulticastVariants,
-- cap 2 wariantów kodeka) — guardy silnika głosowego; port nie ma jeszcze
-- sendVosPreview ani planMulticastVariants (głos = PTT/stub UI, M4f).
-- M9 (voice, U4aEngineV3Static) portuje oba razem z właściwym silnikiem.
-- Runner: tests/lua/run.lua. Adaptacje (M4-D6) per przypadek.

local function read(path)
  local f = assert(io.open(path, "rb"), "brak pliku: " .. path)
  local s = f:read("*a")
  f:close()
  return s
end

local SRC = {
  logic = read("src/arkszept/logic.lua"),
  ui = read("src/arkszept/ui.lua"),
  wiring = read("src/arkszept/wiring.lua"),
  storage = read("src/arkszept/storage.lua"),
  webm = read("vendor/rp/webm.js"),
  ci = read(".github/workflows/tests.yml"),
}

local function assertNotIn(bad, hay, what)
  assert(not string.find(hay, bad, 1, true),
    what .. " nadal zawiera: " .. bad)
end
local function assertIn(good, hay, what)
  assert(string.find(hay, good, 1, true),
    what .. " nie zawiera: " .. good)
end

local function fnBody(src, name)
  local i = string.find(src, "function " .. name .. "(", 1, true)
  if not i then
    i = string.find(src, "function M." .. name .. "(", 1, true)
  end
  assert(i, "brak funkcji " .. name)
  -- granica ciala: pierwszy "end" na poczatku linii (okna stalej
  -- dlugosci zachodzilyby na kolejne funkcje w malych plikach)
  local j = string.find(src, "\nend", i + 1, true)
  if j then return string.sub(src, i, j) end
  return string.sub(src, i, i + 4000)
end

-- ============ TestEncryptToggle (4) ============

local function t_flag_default_on()
  -- rp: newContact z encryptOut: true; port: wiring.addContact
  local body = fnBody(SRC.wiring, "addContact")
  assertIn("encryptOut = true", body, "addContact")
end

local function t_flag_not_serialized()
  -- RAM-only (rp): restart klienta = checkbox z powrotem ON; guard rp
  -- banuje "encryptOut: c." (odczyt z rekordu w serializacji). Port:
  -- cale cialo serializeContact bez flagi; loader moze domyslnie
  -- stawiac ja z powrotem na ON (to nie serializacja).
  local body = fnBody(SRC.storage, "serializeContact")
  assertNotIn("encryptOut", body, "serializeContact")
end

local function t_checkbox_ui()
  assertIn("Szyfruj szepty", SRC.ui, "checkbox")
  assertIn("encryptCheck", SRC.ui, "checkbox")
end

local function t_wipe_always_encrypted()
  -- WIPE zawsze szyfrowany: runWipe/doWipeHistory bez bramki encryptOut
  local body = fnBody(SRC.logic, "doWipeHistory")
  assertNotIn("encryptOut", body, "doWipeHistory")
end

-- ============ plaintext_mirror (1) ============

local function t_plaintext_mirror()
  -- jawne szepty od kontaktu lustrowane do popupu przez lookup
  -- case-insensitive (rp findContactCi(sender)); port: logic helper +
  -- uzycie w wiring.onIncoming
  assert(string.find(SRC.logic, "function findContactCi", 1, true)
    or string.find(SRC.logic, "function M.findContactCi", 1, true),
    "brak findContactCi w logic.lua")
  assertIn("findContactCi(", SRC.wiring, "wiring.onIncoming")
end

-- ============ l10_checkbox_drives_shield (1) ============

local function t_l10_checkbox_drives_shield()
  -- WIRE-v2 L10: zmiana checkboxa MUSI przerysowac tarcze
  local body = fnBody(SRC.ui, "onEncryptCheckChange")
  assertIn("encryptOut", body, "handler checkboxa")
  assertIn("renderShield(", body, "handler checkboxa")
end

-- ============ menu_present (1) ============

local function t_menu_present()
  for _, s in ipairs({"arkszept-menu", "Na pewno?", '"Tak"', '"Nie"',
                      "Dodaj kontakt", "Usuń kontakt", "Zweryfikuj",
                      "Wyczyść rozmowę", "Usuń parowanie",
                      "Napraw szyfrowanie"}) do
    assertIn(s, SRC.ui, "menu")
  end
end

-- ============ TestW8FalaC: F-3 + F-4 (2) ============

local function t_w8_f3_writevint()
  -- werbatim rp na vendored webm.js (pin sync_pin); adaptacja: brak —
  -- plik vendored 1:1, guard czyta go bezposrednio
  assertIn("export function writeVint", SRC.webm, "webm.js")
  assertIn("rozmiar", SRC.webm, "webm.js")
  local i = string.find(SRC.webm, "export function writeVint", 1, true)
  local frag = string.sub(SRC.webm, i, i + 300)
  assertIn("throw", frag, "writeVint")
end

local function t_w8_f4_ci_node_test_wszystkie()
  -- CI node:test obejmuje wszystkie *.test.mjs (nie tylko wire)
  assertIn("node --test tests/node/*.test.mjs", SRC.ci, "tests.yml")
end

return function()
  t_flag_default_on()
  t_flag_not_serialized()
  t_checkbox_ui()
  t_wipe_always_encrypted()
  t_plaintext_mirror()
  t_l10_checkbox_drives_shield()
  t_menu_present()
  t_w8_f3_writevint()
  t_w8_f4_ci_node_test_wszystkie()
end
