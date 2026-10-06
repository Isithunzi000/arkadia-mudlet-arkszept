-- Testy M6d — AuditTeksty: straznik brzmien tekstow UI (port rp
-- test_audit_teksty.py::test_telepatia_overcap_jedno_brzmienie).
-- PIN DOKUMENTACYJNY (M6d): zero zmian w kodzie — brzmienie over-cap
-- telepatii jest jedyne obowiazujace od fali nosnikow; guard zamyka
-- regresje (np. dorzucenie drugiego brzmienia przy refactorze).
-- Runner: tests/lua/run.lua.

local function read(path)
  local f = assert(io.open(path, "rb"), "brak pliku: " .. path)
  local s = f:read("*a")
  f:close()
  return s
end

local SRC = {
  ui = read("src/arkszept/ui.lua"),
  logic = read("src/arkszept/logic.lua"),
  transport = read("src/arkszept/transport.lua"),
}

local function assertIn(good, hay, what)
  assert(string.find(hay, good, 1, true), what .. " nie zawiera: " .. good)
end
local function assertNotIn(bad, hay, what)
  assert(not string.find(hay, bad, 1, true),
    what .. " nadal zawiera: " .. bad)
end

local BRZMienie =
  "Za długie na telepatię — skróć albo przełącz nośnik na szept"

local function t_telepatia_overcap_jedno_brzmienie()
  -- wariant ze specu (UI-v3 pkt 7.1) jest jedynym obowiazujacym:
  -- zakazane brzmienie z podwojna alternatywa nigdy nie wraca
  for _, k in ipairs({ "ui", "logic", "transport" }) do
    assertNotIn("skróć tekst albo", SRC[k],
      "overcap telepatii (" .. k .. ")")
  end
  -- jedyne brzmienie obecne na obu powierzchniach (blad gry + tooltip
  -- licznika linii) — 1:1 z rp index.ts
  assertIn(BRZMienie, SRC.transport, "overcap (transport)")
  assertIn(BRZMienie, SRC.ui, "overcap (tooltip licznika)")
end

return function()
  t_telepatia_overcap_jedno_brzmienie()
end
