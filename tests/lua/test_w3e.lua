-- Testy M4f — port rp tests/test_w3e.py (16 przypadków, całość w M4
-- wg PLAN.md M4-D4): ikony telepatii wariant B / autoplay wariant 4
-- (adaptacja SVG → rejestr PNG, M4-D6), pigułki listy kontaktów,
-- interlocki G1–G3 + PTT, nazwy UI (zero "głosówka"/"Autoplay"/(VoS)).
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
}
local ALL = table.concat({SRC.ui, SRC.logic, SRC.wire}, "\n")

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

-- ============ TestW3eIkony (4) ============

local function t_telepatia_wariant_b()
  -- adaptacja (M4-D6): sciezki SVG nie maja odpowiednika w paczce
  -- (ikony PNG z rejestru); wariant piktogramu pinuje komentarz
  -- + nazwa w rejestrze.
  assertIn("telepathy", SRC.ui, "rejestr ikon")
  assertIn("wariant B", SRC.ui, "ui.lua")
end

local function t_telepatia_tylko_w_historii()
  -- jedno miejsce uzycia ikony telepatii: meta wpisu historii
  local n = 0
  for _ in string.gmatch(SRC.ui, 'useIcon%("telepathy"%)') do n = n + 1 end
  assert(n == 1, 'useIcon("telepathy") x' .. n .. ", oczekiwano 1")
  assert(string.find(SRC.ui, 'bearer%s*==%s*"telepatia"'),
    "brak bramki nosnika wpisu")
  assertIn('title = "Nośnik: telepatia"', SRC.ui, "tooltip kanalu")
  assert(string.find(SRC.ui, "h%.bearer"), "wpis historii bez pola bearer")
end

local function t_telepatia_poza_lista_i_pickerem()
  assertNotIn("arkszept-ico-tele", SRC.ui, "ui.lua")
  assertNotIn('useIcon("telepathy") .. " "', SRC.ui, "ui.lua")
end

local function t_autoplay_wariant_4()
  -- adaptacja (M4-D6): wariant 4 = prosty glosnik ON/OFF z rejestru
  assertIn('"speaker"', SRC.ui, "rejestr ikon")
  assertIn('"speaker-off"', SRC.ui, "rejestr ikon")
  assertIn("wariant 4", SRC.ui, "ui.lua")
end

-- ============ TestW3eListaPigulki (4) ============

local function t_pigulki_na_liscie()
  for _, s in ipairs({"arkszept-pill", '"telepatia"', '"sparuj"',
      '"bez szyfr."', "arkszept-pill-sparuj",
      "arkszept-pill-plain", "arkszept-pill-tele"}) do
    assertIn(s, SRC.ui, "pigulki")
  end
end

local function t_zasada_niesparowanego()
  local seg = fnBody(SRC.ui, "renderContactList")
  assert(string.find(seg, 'machine%.state%s*==%s*"sparowany"'),
    "bramka sparowania na liscie")
  assertIn("if paired then", seg, "bramka sparowania")
  assertIn("if not c.encryptOut then", seg,
    "pigulka bez szyfr. tylko przy wyl. szyfrowaniu")
end

local function t_tarcza_usunieta_z_listy()
  local seg = fnBody(SRC.ui, "renderContactList")
  assertNotIn("shield-check", seg, "renderContactList")
  assertNotIn("shield-exclaim", seg, "renderContactList")
  assertNotIn("arkszept-ico-shield", SRC.ui, "ui.lua")
end

local function t_sparuj_klikalna()
  local seg = fnBody(SRC.ui, "renderContactList")
  assertIn("arkszept-pill-sparuj", seg, "pigulka sparuj")
  assertIn('"click"', seg, "klik")
  assertIn("switchTo(c.name, true)", seg,
    "klik sparuj ma przelaczyc rozmowe na kontakt")
end

-- ============ TestW3eInterlocki (4) ============

local function t_g1_ttl_ukrywane_przy_jawnym()
  local seg = fnBody(SRC.ui, "renderTtlChip")
  assertIn("encryptOut", seg, "chip TTL bez bramki szyfrowania")
  local list = fnBody(SRC.ui, "renderContactList")
  local i_clk = string.find(list, "arkszept-ico-ttl", 1, true)
  assert(i_clk, "brak zegarka TTL na liscie")
  assert(string.find(string.sub(list, 1, i_clk), "encryptOut"),
    "zegarek TTL na liscie bez bramki szyfrowania")
end

local function t_g2_guard_repeat()
  local seg = fnBody(SRC.ui, "onRootKeydown")
  assertIn("ev.repeat", seg, "brak guarda na przytrzymany klawisz")
end

local function t_g3_blur_stop_nagrywania()
  assert(string.find(SRC.ui, '%("blur",%s*onWindowBlur%)'),
    "brak nasluchu blur (named handler)")
  local seg = fnBody(SRC.ui, "onWindowBlur")
  assertIn("vosRecording", seg, "blur nie stopuje nagrywania")
  assertIn("finishVosRecording", seg, "blur nie wywoluje finishVosRecording")
end

local function t_ptt_tryb()
  for _, s in ipairs({"arkszept.voice_ptt", "loadVoicePtt",
      "saveVoicePtt", "PTT (przytrzymaj)",
      '("keyup"'}) do
    assertIn(s, SRC.ui, "PTT")
  end
  assertIn("voiceBindToggle", SRC.ui, "ui.lua")
end

-- ============ TestW3eNazwy (4) ============

local function t_glosowka_precz()
  assertNotIn("głosówk", ALL, "zrodla")
  assertIn("wiadomość głosowa", SRC.ui, "ui.lua")
  assertIn("Wiadomości głosowe", SRC.ui, "ui.lua")
end

local function t_autoplay_nazwa()
  assertNotIn('"Autoplay', SRC.ui, "ui.lua")
  assertIn("Automatyczne odtwarzanie", SRC.ui, "ui.lua")
end

local function t_vos_precz()
  assertNotIn("(VoS)", ALL, "zrodla")
end

local function t_bind_wyjasnienie()
  assertIn("Klawisz szybkiego nagrywania wiadomości głosowej",
    SRC.ui, "wyjasnienie binda")
end

return function()
  t_telepatia_wariant_b()
  t_telepatia_tylko_w_historii()
  t_telepatia_poza_lista_i_pickerem()
  t_autoplay_wariant_4()
  t_pigulki_na_liscie()
  t_zasada_niesparowanego()
  t_tarcza_usunieta_z_listy()
  t_sparuj_klikalna()
  t_g1_ttl_ukrywane_przy_jawnym()
  t_g2_guard_repeat()
  t_g3_blur_stop_nagrywania()
  t_ptt_tryb()
  t_glosowka_precz()
  t_autoplay_nazwa()
  t_vos_precz()
  t_bind_wyjasnienie()
end
