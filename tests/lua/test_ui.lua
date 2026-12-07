-- Testy M4f — port podzbioru M4 z rp tests/test_ui.py (61 przypadków
-- wg PLAN.md M4-D4, klasy: OpenScrollRetry, ScrollBeforeAttach,
-- ReopenScroll, F7[f3,f4], F8, HistoryFlexWins, F12LayoutBudget,
-- SasViewHidesBanner, ContactListAccessibleName, U1LayoutStatic,
-- U2ComposerStatic[7], W3bStatic, W3cdStatic[3], AuditTeksty[3]).
-- Adaptacje DOM/TS → Lua/Mudlet wg M4-D6, spisane per przypadek.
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
  wire = read("src/arkszept/wire.lua"),
  storage = read("src/arkszept/storage.lua"),
}
local README = read("README.md")
local ALL = table.concat({SRC.ui, SRC.logic, SRC.wire, SRC.storage}, "\n")

local function assertNotIn(bad, hay, what)
  assert(not string.find(hay, bad, 1, true),
    what .. " nadal zawiera: " .. bad)
end
local function assertIn(good, hay, what)
  assert(string.find(hay, good, 1, true),
    what .. " nie zawiera: " .. good)
end

-- Pomocnik: wyciąga ciało funkcji "local function <name>(" do zamykającego
-- "\nend" na poziomie kolumny 0 (Lua 5.1, bez load).
local function fnBody(src, name)
  local i = string.find(src, "function " .. name .. "(", 1, true)
  assert(i, "brak funkcji " .. name)
  return string.sub(src, i, i + 4000)
end

-- Pomocnik: reguła CSS w tabeli RULES (łańcuchy literalne 1:1 z rp).
local function rule(sel)
  local i = string.find(SRC.ui, '"' .. sel, 1, true)
  assert(i, "brak reguly " .. sel)
  local j = string.find(SRC.ui, '}"', i, true)
  assert(j, "regula " .. sel .. " nie domknieta")
  return string.sub(SRC.ui, i, j + 1)
end

-- ============ OpenScrollRetry (2) ============

local function t_retry_constant()
  assertIn("OPEN_SCROLL_RETRIES", SRC.ui, "ui.lua")
  local n = string.match(SRC.ui, "OPEN_SCROLL_RETRIES%s*=%s*(%d+)")
  assert(n and tonumber(n) >= 20, "budzet prob < 20: " .. tostring(n))
end

local function t_retry_in_scheduler()
  local body = fnBody(SRC.ui, "scheduleInitialScroll")
  assertIn("scrollHistoryToTarget()", body, "scheduleInitialScroll")
  assertIn("scrollHeight", body, "scheduleInitialScroll")
  assertIn("attempts", body, "scheduleInitialScroll")
end

-- ============ ScrollBeforeAttach (4) — defekt D9-1 ============

local function t_zero_height_detected()
  local body = fnBody(SRC.ui, "scheduleInitialScroll")
  -- adaptacja TS→Lua: scrollHeight() to funkcja adaptera panelu
  assert(string.find(body, "scrollHeight%(%)%s*==%s*0"),
    "scheduler ma wykrywac element jeszcze poza DOM")
end

local function t_zero_height_retries_with_delay()
  local body = fnBody(SRC.ui, "scheduleInitialScroll")
  assertIn("OPEN_SCROLL_RETRY_DELAY_MS", body, "scheduleInitialScroll")
  assert(string.find(body, "tempTimer%(OPEN_SCROLL_RETRY_DELAY_MS"),
    "retry zerowej wysokosci ma isc przez timer z nazwanym opoznieniem")
end

local function t_zero_height_returns_before_scrolling()
  local body = fnBody(SRC.ui, "scheduleInitialScroll")
  local zero_pos = string.find(body, "scrollHeight() == 0", 1, true)
  local scroll_pos = string.find(body, "scrollHistoryToTarget()", 1, true)
  assert(zero_pos, "brak galezi zerowej wysokosci")
  assert(scroll_pos and scroll_pos > zero_pos,
    "galez zerowej wysokosci ma byc przed scrollowaniem")
  local between = string.sub(body, zero_pos, scroll_pos)
  assertIn("return", between, "przy zerowej wysokosci nie wolno scrollowac")
end

local function t_retry_budget_realistic()
  local n = string.match(SRC.ui, "OPEN_SCROLL_RETRIES%s*=%s*(%d+)")
  assert(n and tonumber(n) >= 20, "budzet prob < 20: " .. tostring(n))
end

-- ============ ReopenScroll (2) — defekt D8-1 ============

local function t_toggle_popup_scrolls_on_open()
  local body = fnBody(SRC.ui, "togglePopup")
  assertIn("panel.open()", body, "togglePopup")
  assertIn("scheduleInitialScroll()", body, "togglePopup")
end

local function t_scroll_after_open_call()
  local body = fnBody(SRC.ui, "togglePopup")
  local open_pos = string.find(body, "panel.open()", 1, true)
  local scroll_pos = string.find(body, "scheduleInitialScroll()", 1, true)
  assert(open_pos and scroll_pos and scroll_pos > open_pos,
    "scroll ma isc po otwarciu, nie przed")
end

-- ============ F7 M4 (2): f3 ogonki, f4 teksty bez odmiany ============

local function t_f3_send_button_diacritics()
  assertIn('"Wyślij"', SRC.ui, "ui.lua")
  assertNotIn('"Wyslij"', SRC.ui, "ui.lua")
end

local function t_f4_name_texts_case_free()
  -- dg 4.0.9/2+ (M12c-1 sync): sukces parowania dopiero na echu, teksty
  -- z imieniem w formie "z X" / "dla X" / "od X" (index.ts:803-828,
  -- 1568-1573, 1593-1607)
  for _, s in ipairs({'"Sparowano z "', '"Oferta parowania od "',
      '"Wysłano ofertę parowania dla "'}) do
    assertIn(s, SRC.logic, "logic.lua")
  end
  for _, s in ipairs({'"Sparowano: "', '"Oferta parowania: "',
      '"Otrzymano ofertę parowania od "',
      '"Wysłano ofertę parowania do "', '"Wysłano ofertę parowania: "'}) do
    assertNotIn(s, SRC.logic .. SRC.ui, "logic/ui")
  end
end

-- ============ F8 (5) ============

local function t_f5_empty_grows_down()
  local r = rule(".arkszept-empty{")
  assertIn("min-height:100%", r, ".arkszept-empty")
  local stripped = string.gsub(r, "min%-height:100%%", "")
  assertNotIn("height:100%", stripped, ".arkszept-empty (sztywne height)")
end

local function t_f5_scroll_target_top()
  assertIn("scrollHistoryToTarget", SRC.ui, "ui.lua")
  local body = fnBody(SRC.ui, "scrollHistoryToTarget")
  assert(string.find(body, "arkszept%-empty"),
    'cel scrolla ma rozpoznawac ".arkszept-empty"')
  assert(string.find(body, "scrollTop%s*=%s*0"),
    "empty state: cel scrolla = 0 (góra)")
  local body2 = fnBody(SRC.ui, "applyScrollForActive")
  assertIn("scrollHistoryToTarget()", body2, "applyScrollForActive")
end

local function t_f5_compact_icon()
  local r = rule(".arkszept-empty-icon .arkszept-ic{")
  assertIn("width:28px", r, "ikona empty state")
  assertNotIn("48px", r, "ikona empty state")
end

local function t_f6_sticky_ctas()
  local sas = rule(".arkszept-sasview .arkszept-btn{")
  assertIn("position:sticky", sas, "CTA SAS")
  local cta = rule(".arkszept-empty-cta{")
  assertNotIn("position:sticky", cta, "CTA empty state")
  local icon = rule(".arkszept-empty-icon{")
  assertIn("order:5", icon, "ikona empty state po CTA")
end

local function t_f7_status_row_sticky()
  local r = rule(".arkszept-status-row{")
  assertIn("position:sticky", r, ".arkszept-status-row")
  assertIn("bottom:0", r, ".arkszept-status-row")
  -- stopka mieszka w wierszu statusu, nie jako osobny wiersz roota
  assert(string.find(SRC.ui, "bottomRow"),
    "brak bottomRow (wiersz statusu)")
  assert(not string.find(SRC.ui, "root:add%(footer%)", 1, true)
    and not string.find(SRC.ui, "root%.footer", 1, true),
    "stopka nie moze byc osobnym wierszem roota")
end

-- ============ HistoryFlexWins (9) ============

local function t_history_override_rule_exists()
  assertIn(".arkszept-conv-pane>.arkszept-history{flex:1 1 auto;min-height:1.5rem;}",
    SRC.ui, "ui.lua")
end

local function t_history_never_collapses_to_zero()
  assertNotIn(".arkszept-history{flex:1 1 auto;min-height:0;}", SRC.ui, "ui.lua")
end

local function t_textarea_min_height_compact()
  local r = rule(".arkszept-textarea{")
  assertIn("min-height:1.6rem", r, ".arkszept-textarea")
end

local function t_override_after_star_rule()
  local star = string.find(SRC.ui, ".arkszept-conv-pane>*{flex:0 0 auto;}", 1, true)
  local over = string.find(SRC.ui,
    ".arkszept-conv-pane>.arkszept-history{flex:1 1 auto;min-height:1.5rem;}", 1, true)
  assert(star, "regula gwiazdkowa conv-pane")
  assert(over and over > star, "override musi byc pozniej niz regula gwiazdkowa")
end

local function t_root_scrolls_as_fallback()
  local r = rule(".arkszept-root{")
  assertIn("overflow-y:auto", r, ".arkszept-root")
end

local function t_history_base_rule_compressible()
  local r = rule(".arkszept-history{")
  assertIn("min-height:1.5rem", r, ".arkszept-history")
end

local function t_status_single_line_ellipsis()
  local r = rule(".arkszept-status{")
  assertIn("white-space:nowrap", r, ".arkszept-status")
  assertIn("overflow:hidden", r, ".arkszept-status")
  assertIn("text-overflow:ellipsis", r, ".arkszept-status")
end

local function t_status_title_pelny_tekst()
  local body = fnBody(SRC.ui, "M.setStatus")
  assert(string.find(body, "status%.title%s*=%s*text"),
    "setStatus bez title — uciety ellipsis bez tooltipu")
end

local function t_textarea_border_box()
  local r = rule(".arkszept-textarea{")
  assertIn("box-sizing:border-box", r, ".arkszept-textarea")
end

return function()
  t_retry_constant()
  t_retry_in_scheduler()
  t_zero_height_detected()
  t_zero_height_retries_with_delay()
  t_zero_height_returns_before_scrolling()
  t_retry_budget_realistic()
  t_toggle_popup_scrolls_on_open()
  t_scroll_after_open_call()
  t_f3_send_button_diacritics()
  t_f4_name_texts_case_free()
  t_f5_empty_grows_down()
  t_f5_scroll_target_top()
  t_f5_compact_icon()
  t_f6_sticky_ctas()
  t_f7_status_row_sticky()
  t_history_override_rule_exists()
  t_history_never_collapses_to_zero()
  t_textarea_min_height_compact()
  t_override_after_star_rule()
  t_root_scrolls_as_fallback()
  t_history_base_rule_compressible()
  t_status_single_line_ellipsis()
  t_status_title_pelny_tekst()
  t_textarea_border_box()
  -- dalsze 37 przypadkow: test_ui_f12.lua (F12 13, SasView 2,
  -- ContactList 2, U1 4, U2 7, W3b 3, W3cd 3, AuditTeksty 3)
  -- + test_w3e.lua (16) — pliki towarzyszace w tej samej fali.
end
