-- Testy M5a — port rp tests/test_pending_sends.py (10) +
-- test_ctrl_send_error.py (5). A1: pendingSends kluczowane "nazwa:msgId"
-- (pendingKey), rozwiązywanie kontaktu z echa po dopełniaczu/celowniku +
-- jednoznaczny fallback skanem; A2: ramki kontrolne pod przedrostkiem
-- "ctl:" (ctlKey). Fala D: atrybucja błędów gry per akcja kontrolna
-- (ctrl w lastSentRef, CTRL_ERROR_MSGS), DELETE 1:1 potwierdzany echem.
-- Runner: tests/lua/run.lua. Adaptacje (M4-D6) per przypadek.

local function read(path)
  local f = assert(io.open(path, "rb"), "brak pliku: " .. path)
  local s = f:read("*a")
  f:close()
  return s
end

local SRC = {
  logic = read("src/arkszept/logic.lua"),
  wire = read("src/arkszept/wire.lua"),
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
  -- adaptacja (M4-D6): rp ma monolit index.ts (function sendText());
  -- port dzieli moduly — funkcje publiczne to M.nazwa, lokalne bez M.
  local i = string.find(src, "function " .. name .. "(", 1, true)
  if not i then
    i = string.find(src, "function M." .. name .. "(", 1, true)
  end
  assert(i, "brak funkcji " .. name)
  return string.sub(src, i, i + 4000)
end

-- Wszystkie wystąpienia callu muszą być natychmiastowe followed by prefix.
local function assertAllCallsPrefixed(src, call, prefix, what)
  local pos = 1
  while true do
    local i = string.find(src, call, pos, true)
    if not i then return end
    local rest = string.sub(src, i + #call)
    assert(string.sub(rest, 1, #prefix) == prefix,
      what .. ": " .. call .. " bez " .. prefix)
    pos = i + #call
  end
end

-- ============ TestPendingSendsKeyedByContact (3) ============

local function t_pendingkey_helper_exists()
  local body = fnBody(SRC.logic, "pendingKey")
  assertIn('name .. ":" .. msgId', body, "pendingKey")
end

local function t_set_only_keyed_args()
  -- adaptacja (M4-D6): rp liczy pendingSends.set( == 2 w index.ts
  -- (sendText + sendMulticastLeg). Port dzieli monolit: wysyłka żyje w
  -- logic.lua; sendMulticastLeg dochodzi w M6, więc pin = 1 set
  -- (sendText) + zakaz klucza gołym msgId.
  -- tylko set tworzy rekord (literal tabeli); czyszczenia "= nil"
  -- (handleEcho, timeout) nie sa setami — jak w rp (licznik .set()
  -- nie lapie .delete())
  local n = 0
  -- klucz zmiennej (pKey/legKey) — jak w rp: licznik .set() nie zalezy
  -- od nazwy zmiennej klucza
  for _ in string.gmatch(SRC.logic, "pendingSends%[[%w_]+%]%s*=%s*%{") do n = n + 1 end
  -- M6a: sendMulticastLeg dolozyl drugi set (rp liczy .set() == 2:
  -- sendText + sendMulticastLeg, index.ts); M7a: trzeci set —
  -- sendImage (pending obrazu, cooldown dopiero za echem F-7)
  assert(n == 3, "pendingSends[klucz] = { x" .. n .. ", oczekiwano 3 (sendText + sendMulticastLeg + sendImage)")
  local bare = string.find(SRC.logic, "pendingSends[msgId", 1, true)
  assert(not bare, "pendingSends[msgId ...] - klucz bez kontaktu")
  local uses = 0
  for _ in string.gmatch(SRC.logic, "pendingKey%(") do uses = uses + 1 end
  -- rp: definicja + resolvePendingKey + 2 sety = 4; port M6a: 2 sety
  -- (sendText + sendMulticastLeg) -> spodziewane 4
  assert(uses >= 4, "pendingKey( x" .. uses .. ", oczekiwano >= 4")
end

local function t_get_delete_only_with_pendingkey()
  local bare = string.find(SRC.logic, "pendingSends[msgId", 1, true)
  assert(not bare, "bare pendingSends[msgId] (get/delete)")
  local body = fnBody(SRC.logic, "sendText")
  assertIn("pendingKey(", body, "sendText")
end

-- ============ TestEchoResolution (3) ============

local function t_find_by_dative_exists()
  local body = fnBody(SRC.logic, "findByDative")
  assert(string.find(body, "%.dative"), "findByDative bez .dative")
end

local function t_resolver_uses_cases()
  local body = fnBody(SRC.logic, "resolvePendingKey")
  assertIn("findByGenitive(", body, "resolvePendingKey")
  assertIn("findByDative(", body, "resolvePendingKey")
  assertIn('":" .. msgId', body, "fallback po sufiksie :msgId")
  assertIn("== 1", body, "fallback wymaga jednoznaczności")
end

local function t_handle_echo_uses_resolver()
  local body = fnBody(SRC.logic, "handleEcho")
  assertIn("resolvePendingKey(", body, "handleEcho")
end

-- ============ TestControlEchoNamespace (3) ============

local function t_no_bare_register_discard()
  assertAllCallsPrefixed(SRC.logic, "controlEcho.register(", "ctlKey(",
    "register")
  assertAllCallsPrefixed(SRC.logic, "controlEcho.discard(", "ctlKey(",
    "discard")
end

local function t_no_bare_match_echo()
  assertAllCallsPrefixed(SRC.logic, "controlEcho.matchEcho(", "ctlKey(",
    "matchEcho")
  -- kontrolka PRZED pendingSends w handleEcho
  local body = fnBody(SRC.logic, "handleEcho")
  local i_ctl = string.find(body, "controlEcho.matchEcho(", 1, true)
  local i_pen = string.find(body, "pendingSends", 1, true)
  assert(i_ctl and i_pen and i_ctl < i_pen,
    "kontrolka musi być sprawdzana PRZED pendingSends")
end

local function t_ctlkey_helper_exists()
  local body = fnBody(SRC.logic, "ctlKey")
  assertIn('"ctl:"', body, "ctlKey")
end

-- ============ TestCtrlSendError (5) ============

local function t_lastsentref_ma_ctrl()
  local i = string.find(SRC.logic, "SEND_CTRL_KINDS", 1, true)
  assert(i, "brak deklaracji SEND_CTRL_KINDS")
  local decl = string.sub(SRC.logic, i, i + 200)
  for _, ctrl in ipairs({'"del"', '"del-leg"', '"wipe"', '"unpair"',
                         '"pair-offer"', '"pair-accept"'}) do
    assertIn(ctrl, decl, "SEND_CTRL_KINDS")
  end
end

local function t_akcje_kontrolne_ustawiaja_ctrl()
  for _, ctrl in ipairs({'"del"', '"wipe"', '"unpair"',
                         '"pair-offer"', '"pair-accept"'}) do
    assertIn("ctrl = " .. ctrl, SRC.logic, "lastSentRef")
  end
end

local function t_handle_send_error_ma_statusy_ctrl()
  -- kotwica na deklaracji (nie na wczesniejszych komentarzach wspolnej
  -- nazwy — port dzieli monolit rp, deklaracja jest jedna)
  local i = string.find(SRC.logic, "local CTRL_ERROR_MSGS", 1, true)
  assert(i, "brak CTRL_ERROR_MSGS")
  local decl = string.sub(SRC.logic, i, i + 500)
  -- dg 4.0.15 (index.ts:1849-1856): wariant z " do " (M12c-1 sync)
  assertIn("Niedoręczono usunięcie do ", decl, "CTRL_ERROR_MSGS")
  assertIn("Niedoręczono wyczyszczenie do ", decl, "CTRL_ERROR_MSGS")
  assertIn("Niedoręczono usunięcie parowania do ", decl, "CTRL_ERROR_MSGS")
  assertIn("if ctrl and CTRL_ERROR_MSGS[ctrl] then", SRC.logic,
    "handleSendError")
end

local function t_delete_1of1_usuwany_po_transporcie()
  local body = fnBody(SRC.logic, "doDeleteRemote")
  body = string.sub(body, 1, 3000)
  assertIn('kind = "del"', body, "doDeleteRemote (rejestr echa)")
  assertIn("deletingEntries", body, "doDeleteRemote (guard jednego kasowania)")
  assertIn('ctrl = "del"', body, "doDeleteRemote (lastSentRef)")
  assertIn("entryIndex", body, "doDeleteRemote (pozycja przywracania)")
  assertIn("removeEntry(c, e)", body, "doDeleteRemote (skuteczny transport)")
  assertIn("entryRemovedByDelete", body, "doDeleteRemote (znacznik usunięcia)")
end

local function t_control_echo_del_nie_kasuje_ponownie()
  -- Wpis znika po transporcie. Echo jest wyłącznie techniczną korelacją
  -- i nie może ponownie usunąć wpisu przywróconego po błędzie DELETE.
  local i = string.find(SRC.logic, 'kind == "del"', 1, true)
  assert(i, "brak gałęzi kind del")
  local frag = string.sub(SRC.logic, i, i + 400)
  assertNotIn("removeEntry(host, meta.entry)", frag, "onDelivered kind del")
  local i2 = string.find(SRC.logic, "(brak potwierdzenia z serwera)", 1, true)
  assert(i2, "brak tekstu timeoutu del")
  local frag2 = string.sub(SRC.logic, i2, i2 + 200)
  assertIn("resolve(false)", frag2, "onTimeout kind del")
end

return function()
  t_pendingkey_helper_exists()
  t_set_only_keyed_args()
  t_get_delete_only_with_pendingkey()
  t_find_by_dative_exists()
  t_resolver_uses_cases()
  t_handle_echo_uses_resolver()
  t_no_bare_register_discard()
  t_no_bare_match_echo()
  t_ctlkey_helper_exists()
  t_lastsentref_ma_ctrl()
  t_akcje_kontrolne_ustawiaja_ctrl()
  t_handle_send_error_ma_statusy_ctrl()
  t_delete_1of1_usuwany_po_transporcie()
  t_control_echo_del_nie_kasuje_ponownie()
end
