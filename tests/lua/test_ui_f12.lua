-- Testy M4f (ciąg dalszy) — 38 przypadków z rp tests/test_ui.py:
-- F12LayoutBudget 13, SasViewHidesBanner 2, ContactListAccessibleName 2,
-- U1LayoutStatic 4, U2ComposerStatic[7], W3bStatic 4, W3cdStatic[3],
-- AuditTeksty[3]. Razem z test_ui.lua = 61 (PLAN.md M4-D4).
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
  host = read("src/arkszept/host.lua"),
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

local function fnBody(src, name)
  local i = string.find(src, "function " .. name .. "(", 1, true)
  assert(i, "brak funkcji " .. name)
  return string.sub(src, i, i + 4000)
end

local function rule(sel)
  local i = string.find(SRC.ui, '"' .. sel, 1, true)
  assert(i, "brak reguly " .. sel)
  local j = string.find(SRC.ui, '}"', i, true)
  assert(j, "regula " .. sel .. " nie domknieta")
  return string.sub(SRC.ui, i, j + 1)
end

-- ============ F12LayoutBudget (13) ============

local function t_textarea_autogrow_css()
  local r = rule(".arkszept-textarea{")
  assertIn("min-height:1.6rem", r, ".arkszept-textarea")
  assertIn("max-height:5rem", r, ".arkszept-textarea")
end

local function t_empty_hosts_no_gaps()
  -- adaptacja :empty (M4-D6): QSS nie zna :empty — hosty chowa kod
  assert(string.find(SRC.ui, "hideIfEmpty"),
    "brak hideIfEmpty (puste hosty nie zostawiaja szczelin)")
  local n = 0
  for _ in string.gmatch(SRC.ui, "hideIfEmpty%(") do n = n + 1 end
  assert(n >= 3, "hideIfEmpty uzyte za rzadko: " .. n)
end

local function t_controls_28px()
  local r = rule(".arkszept-shield{")
  assertIn("width:28px;height:28px", r, ".arkszept-shield")
  local r2 = rule(".arkszept-menu-btn{")
  assertIn("width:28px;height:28px", r2, ".arkszept-menu-btn")
  assert(string.find(SRC.ui, '".arkszept-contact-list{', 1, true),
    "brak .arkszept-contact-list (select zastapiony lista)")
end

local function t_send_button_28px()
  local r = rule(".arkszept-btn{")
  assertIn("min-height:28px", r, ".arkszept-btn")
end

local function t_root_budget_tighter()
  local r = rule(".arkszept-root{")
  assertIn("gap:0.25rem", r, ".arkszept-root")
  assertIn("padding:0.45rem", r, ".arkszept-root")
end

local function t_menu_host_offset_tracks_budget()
  local r = rule(".arkszept-menu-host{")
  assertIn("top:2.45rem", r, ".arkszept-menu-host")
  assertIn("left:0.45rem;right:0.45rem", r, ".arkszept-menu-host")
end

local function t_banner_single_line_ellipsis()
  local r = rule(".arkszept-banner{")
  assertIn("flex-wrap:nowrap", r, ".arkszept-banner")
  assertIn("padding:0.25rem 0.5rem", r, ".arkszept-banner")
  local r2 = rule(".arkszept-banner-text{")
  assertIn("min-width:0", r2, ".arkszept-banner-text")
  assertIn("white-space:nowrap", r2, ".arkszept-banner-text")
  assertIn("text-overflow:ellipsis", r2, ".arkszept-banner-text")
end

local function t_banner_cta_compact()
  local r = rule(".arkszept-banner .arkszept-btn{")
  assertIn("min-height:24px", r, "CTA banera")
end

local function t_banner_full_text_in_title()
  local i = string.find(SRC.ui, "function renderBanner", 1, true)
  assert(i, "brak renderBanner")
  local body = string.sub(SRC.ui, i, i + 2500)
  local n = 0
  for _ in string.gmatch(body, "title%s*=%s*text") do n = n + 1 end
  assert(n == 4, "title = text w renderBanner: " .. n .. ", oczekiwano 4")
end

local function t_compact_mode_css()
  assertIn('".arkszept-compact{gap:0.2rem;padding:0.35rem;}"', SRC.ui,
    "regula .arkszept-compact")
end

local function t_compact_measure_rect()
  -- adaptacja ResizeObserver (M4-D6): pomiar border-box przez rect,
  -- NIE contentRect (padding w compact -> petla sprzezenia)
  assert(string.find(SRC.ui, "rect%.height%s*<%s*240"),
    "prog compact: rect.height < 240")
  assertNotIn("contentRect", SRC.ui, "ui.lua")
end

local function t_textarea_autogrow_js()
  local body = fnBody(SRC.ui, "autoGrowTextarea")
  assert(string.find(body, "scrollHeight"), "autoGrow bez scrollHeight")
  local n = 0
  for line in string.gmatch(SRC.ui, "[^\n]*autoGrowTextarea%(%)[^\n]*") do
    if not string.find(line, "function", 1, true) then n = n + 1 end
  end
  -- M6b/M6c: multicast przez sendText (2 wywolania wspoldzielone),
  -- emoji przez insertEmoji (1) — razem: input + 2x sendText + emoji = 4
  assert(n == 4, "wywolania autoGrowTextarea: " .. n .. ", oczekiwano 4 (M6b/M6c)")
end

local function t_textarea_rows_1()
  assert(string.find(SRC.ui, "textarea%.rows%s*=%s*1"),
    "textarea.rows = 1 (puste pole = 1 linia)")
end

-- ============ SasViewHidesBanner (2) ============

local function t_banner_skipped_when_sas_view_open()
  local i = string.find(SRC.ui, "function renderBanner", 1, true)
  assert(i, "brak renderBanner")
  local body = string.sub(SRC.ui, i, i + 700)
  assert(string.find(body, "sasViewOpen%s*then%s*return"),
    "renderBanner musi pomijac baner przy otwartym widoku SAS")
end

local function t_sas_toggles_rerender_banner()
  local n = 0
  for _ in string.gmatch(SRC.ui, "renderBanner%(") do n = n + 1 end
  assert(n >= 2, "przelaczenia SAS musza przerenderowac baner")
  local open = fnBody(SRC.ui, "openSasView")
  assert(string.find(open, "renderBanner%("), "openSasView bez renderBanner")
  local close = fnBody(SRC.ui, "closeSasView")
  assert(string.find(close, "renderBanner%("), "closeSasView bez renderBanner")
end

-- ============ ContactListAccessibleName (2) — U1 pkt 3/11 ============

local function t_contact_list_has_aria()
  -- adaptacja ARIA (M4-D6): role/aria-label przechodza jako atrybuty
  -- markupu listy (QLabel traktuje je jako dane dostepnosci)
  local body = fnBody(SRC.ui, "renderContactList")
  assertIn('role="listbox"', body, "lista kontaktow")
  assertIn("aria-label", body, "lista kontaktow")
end

local function t_search_has_aria_label()
  local body = fnBody(SRC.ui, "renderContactList")
  assert(string.find(body, "search"), "brak pola wyszukiwania")
  assertIn("aria-label", body, "pole wyszukiwania")
end

-- ============ U1LayoutStatic (4) ============

local function t_two_pane_threshold_640()
  assert(string.find(SRC.ui, "TWO_PANE_MIN_PX%s*=%s*640"),
    "brak progu 640 px")
end

local function t_layout_exposed_in_dataset()
  assert(string.find(SRC.ui, "dataset%.layout%s*="),
    "layout nieeksponowany w dataset")
end

local function t_unread_star_removed()
  assertNotIn("arkszept-unread-lead", SRC.ui, "ui.lua")
end

local function t_avatar_palette_from_tokens()
  local i = string.find(SRC.ui, "AVATAR_COLORS", 1, true)
  assert(i, "brak AVATAR_COLORS")
  local block = string.sub(SRC.ui, i, i + 600)
  local allowed = {["#d99a4e"]=1, ["#6fbf73"]=1, ["#9aa0ab"]=1, ["#e6e8ec"]=1}
  for hex in string.gmatch(block, "#[0-9a-fA-F]+") do
    assert(allowed[string.lower(hex)], "paleta poza tokenami: " .. hex)
  end
end

-- ============ U2ComposerStatic — M4 (7) ============

local function t_toolbar_buttons()
  for _, s in ipairs({"arkszept-tool-mic", "arkszept-tool-img",
      "arkszept-tool-ttl", "arkszept-tool-active"}) do
    assertIn(s, SRC.ui, "toolbar")
  end
  assert(string.find(SRC.ui, "function renderMicGate"),
    "bramka VoS (caps)")
  assert(string.find(SRC.ui, "function renderImgGate"),
    "bramka IoS (caps+cooldown)")
end

local function t_new_icons_in_uikit()
  for _, s in ipairs({'"mic"', '"image"', '"gear"'}) do
    assertIn(s, SRC.ui, "uikit")
  end
end

local function t_line_counter()
  for _, s in ipairs({"arkszept-line-counter", "arkszept-accent-text",
      "arkszept-danger-text", "estimateMsgLines", "linie: "}) do
    assertIn(s, SRC.ui, "licznik linii")
  end
  assert(string.find(SRC.ui, '%.%.%s*"/"%s*%.%.%s*TELEPATHY_MAX_LINES'),
    'licznik: "/" .. TELEPATHY_MAX_LINES')
  assertIn("Za długie na telepatię — skróć albo przełącz nośnik na szept",
    SRC.ui, "tooltip disabled Wyslij")
end

local function t_estimate_in_wire()
  assert(string.find(SRC.wire, "function estimateMsgLines"),
    "brak estimateMsgLines w wire.lua")
  assertIn("estimateMsgLines", SRC.ui, "ui.lua")
end

local function t_unpaired_banner()
  assertIn("Rozmowa niesparowana", SRC.ui, "ui.lua")
end

local function t_master_telepathy_gone()
  for _, bad in ipairs({"telepathyCheck", "LS_TELEPATHY_KEY",
      "telepathyEnabled", "TELEPATHY_DEFAULT", "saveTelepathy",
      "loadTelepathy"}) do
    assertNotIn(bad, SRC.ui .. SRC.logic .. SRC.storage, "zrodla")
  end
end

local function t_menu_moved_items_gone()
  for _, bad in ipairs({'addMenuItem("Nośnik:',
      'addMenuItem("Znikające wiadomości"', 'addMenuItem("Sparuj"',
      'addMenuItem("Napraw szyfrowanie"', 'addMenuItem("Dodaj kontakt"'}) do
    assertNotIn(bad, SRC.ui, "menu")
  end
end

-- ============ W3bStatic (4) ============

local function t_menu_btn_natywny_bez_martwego_renderera()
  assertNotIn("local function renderMenuBtn()", SRC.ui,
    "martwy renderer menu")
  assertIn('paintIcon(menu, c and "dots" or "help"', SRC.host,
    "natywna ikona zalezy od aktywnego kontaktu")
  assertIn('setLabelToolTip(menu, c and "Menu akcji" or "Pomoc")', SRC.host,
    "natywna etykieta menu i Pomocy")
  assertIn("ui.toggleMenu()", SRC.host, "natywny klik menu")
  local on = fnBody(SRC.ui, "onMenuBtn")
  assertIn("helpOpen = true", on, "klik bez kontaktu otwiera Pomoc")
end

local function t_sas_ma_jedna_aktywna_implementacje()
  assertNotIn("function M.openSasView(c)", SRC.ui,
    "wczesna definicja SAS nadpisana przez pozniejsza")
  assertNotIn("function M.closeSasView()", SRC.ui,
    "wczesna definicja SAS nadpisana przez pozniejsza")
  assertIn("local function openSasView(c)", SRC.ui, "aktywne otwarcie SAS")
  assertIn("local function closeSasView()", SRC.ui, "aktywne zamkniecie SAS")
  assertIn("M.openSasView = openSasView", SRC.ui, "publiczne otwarcie SAS")
  assertIn("M.closeSasView = closeSasView", SRC.ui, "publiczne zamkniecie SAS")
end

local function t_settings_btn_toggle()
  local i = string.find(SRC.ui, "arkszept-settings-btn", 1, true)
  assert(i, "brak arkszept-settings-btn")
  local seg = string.sub(SRC.ui, i, i + 800)
  assertIn("closeSettingsView()", seg, "ustawienia (toggle)")
  assertIn("openSettingsView()", seg, "ustawienia (toggle)")
end

local function t_formularz_kontaktu_pelny_widok()
  local body = fnBody(SRC.ui, "renderHistory")
  assert(string.find(body, 'inlineMode%s*==%s*"add"'),
    "renderHistory ma renderowac formularz dodawania")
  assert(string.find(body, 'inlineMode%s*==%s*"edit"'),
    "renderHistory ma renderowac formularz edycji")
  assert(string.find(SRC.ui, "function buildAddInline"),
    "brak buildAddInline")
  assert(string.find(SRC.ui, "function buildEditInline"),
    "brak buildEditInline")
  assertNotIn("contactInlineHost", SRC.ui, "ui.lua")
end

-- ============ W3cdStatic — M4 (3) ============

local function t_tooltippy_ikon()
  for _, s in ipairs({"Wiadomość głosowa — nagrywanie",
      "Wiadomość głosowa z pliku", "Wyślij obraz"}) do
    assertIn(s, SRC.ui, "tooltip ikon")
  end
  for _, bad in ipairs({'"Głosówki (VoS)"', '"Obrazy (IoS)"',
      '"Załącz głosówkę z pliku"', '"Załącz obraz"',
      '"Nagraj głosówkę (VoS)"'}) do
    assertNotIn(bad, SRC.ui, "ui.lua")
  end
end

local function t_odbiorcy_zamiast_do()
  -- M6b: renderDoBtn pisze HTML wprost (data-event do-toggle); etykieta
  -- nadal przez mcLabel, brak kontaktu = disabled
  assertIn('>Odbiorcy: \'', SRC.ui, "odbiorcy (etykieta)")
  assertIn('.. mcLabel() .. " ▾</button>"', SRC.ui, "odbiorcy (mcLabel)")
  assertNotIn('"Do: " .. mcLabel()', SRC.ui, "ui.lua")
  assertIn('class="arkszept-do-btn" disabled>Odbiorcy: —', SRC.ui,
    "przycisk odbiorcow (disabled bez kontaktu)")
end

local function t_autoplay_miniikona()
  assertIn(".arkszept-mini .arkszept-ic{width:14px;height:14px;}",
    SRC.ui, "mini-ikony 14 px")
  assertIn("Automatyczne odtwarzanie wiadomości głosowych od ",
    SRC.ui, "tooltip autoplay")
  assertNotIn("Wycisz autoplay głosówek od ", SRC.ui, "ui.lua")
  assertNotIn("Włącz autoplay głosówek od ", SRC.ui, "ui.lua")
end

-- ============ AuditTeksty — M4 (3) ============

local function t_readme_bez_euforii()
  assertNotIn("euforii", string.lower(README), "README")
end

local function t_komentarze_bez_euforii()
  assertNotIn("euforii", string.lower(SRC.ui .. SRC.logic .. SRC.wire),
    "zrodla")
end

local function t_wtyczka_czy_plugin()
  assertNotIn("starszej wersji wtyczki", ALL, "zrodla")
  assertIn("starszej wersji pluginu ArkSzept — zaktualizujcie go oboje",
    SRC.logic .. SRC.ui, "zrodla")
end

return function()
  t_textarea_autogrow_css()
  t_empty_hosts_no_gaps()
  t_controls_28px()
  t_send_button_28px()
  t_root_budget_tighter()
  t_menu_host_offset_tracks_budget()
  t_banner_single_line_ellipsis()
  t_banner_cta_compact()
  t_banner_full_text_in_title()
  t_compact_mode_css()
  t_compact_measure_rect()
  t_textarea_autogrow_js()
  t_textarea_rows_1()
  t_banner_skipped_when_sas_view_open()
  t_sas_toggles_rerender_banner()
  t_contact_list_has_aria()
  t_search_has_aria_label()
  t_two_pane_threshold_640()
  t_layout_exposed_in_dataset()
  t_unread_star_removed()
  t_avatar_palette_from_tokens()
  t_toolbar_buttons()
  t_new_icons_in_uikit()
  t_line_counter()
  t_estimate_in_wire()
  t_unpaired_banner()
  t_master_telepathy_gone()
  t_menu_moved_items_gone()
  t_menu_btn_natywny_bez_martwego_renderera()
  t_sas_ma_jedna_aktywna_implementacje()
  t_settings_btn_toggle()
  t_formularz_kontaktu_pelny_widok()
  t_tooltippy_ikon()
  t_odbiorcy_zamiast_do()
  t_autoplay_miniikona()
  t_readme_bez_euforii()
  t_komentarze_bez_euforii()
  t_wtyczka_czy_plugin()
end
