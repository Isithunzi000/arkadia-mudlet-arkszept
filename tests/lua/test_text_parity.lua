-- Testy M12c-4 — statyczny strażnik tekstów i metadanych dg 4.0.15.
-- Ground truth: arkadia-dargoth-arkszept @ 77b465da58a3cf46b5848f57b4d0f55b7e686d04.
-- Sprawdza obie powierzchnie UI (model ui.lua i natywny host.lua), opis
-- katalogowy paczki/README oraz zakaz powrotu wycofanych brzmień.
-- Runner: tests/lua/run.lua.

local function read(path)
  local f = assert(io.open(path, "rb"), "brak pliku: " .. path)
  local s = f:read("*a")
  f:close()
  return s
end

local SRC = {
  ui = read("src/arkszept/ui.lua"),
  host = read("src/arkszept/host.lua"),
  logic = read("src/arkszept/logic.lua"),
  transport = read("src/arkszept/transport.lua"),
  build = read("scripts/build_mpackage.py"),
  readme = read("README.md"),
}

-- Scala tylko literały rozdzielone operatorem ..; nie zmienia ich treści.
-- Dzięki temu asercje obejmują pełne zdania także przy łamaniu wierszy Lua.
local function flat(s)
  local out = s:gsub('"%s*%.%.%s*"', "")
  out = out:gsub("%s+", " ")
  return out
end

local function contains(hay, needle)
  return string.find(flat(hay), needle, 1, true) ~= nil
end

local function assertIn(hay, needle, label)
  assert(contains(hay, needle), label .. ": brak tekstu dg: " .. needle)
end

local function assertNotIn(hay, needle, label)
  assert(not contains(hay, needle), label .. ": wycofany tekst: " .. needle)
end

local DESCRIPTION =
  "Prywatne, szyfrowane szepty między graczami — serwer gry nie widzi treści"

local function t_opis_build()
  assertIn(SRC.build, DESCRIPTION, "DESCRIPTION")
end

local function t_opis_readme()
  assertIn(SRC.readme, "> " .. DESCRIPTION, "README")
end

local function t_onboarding_i_tarcza()
  local expected = {
    "Ta rozmowa nie jest jeszcze szyfrowana",
    "Szyfrowane od Ciebie do rozmówcy — serwer gry nie widzi treści",
    "Szyfrowanie wyłączone — wiadomości wychodzą jawnie",
    "Rozmowa nie jest szyfrowana",
    "Sparowano — zweryfikuj kod bezpieczeństwa",
    "Połączenie zweryfikowane",
  }
  for _, text in ipairs(expected) do assertIn(SRC.ui, text, "ui") end
end

local function t_bannery_i_parowanie()
  local ui = {
    "Nie można odszyfrować wiadomości — klucze obu stron się rozminęły. Kliknij „Napraw szyfrowanie” i sparuj ponownie.",
    "Wysyła do rozmówcy sygnał naprawy i kasuje parowanie po Twojej stronie",
    "Oferta parowania od ",
    " — zaakceptuj, aby ustalić szyfrowane połączenie.",
    "Akceptuj otrzymaną ofertę parowania",
    "Odrzucasz ofertę parowania — rozmówca dowie się o odrzuceniu",
    "Obie strony wysłały ofertę naraz — poczekaj, aż rozmówca zaakceptuje Twoją.",
    "Kod bezpieczeństwa do sprawdzenia — porównaj go z rozmówcą poza grą.",
    "Otwiera widok kodu bezpieczeństwa",
    "Rozmowa niesparowana",
    "Ta rozmowa nie jest szyfrowana — sparuj, aby ustalić klucze",
    "Wygeneruj nowe klucze i przywróć szyfrowanie",
    "Wygeneruj nowe klucze szyfrowania (stare przestaną działać)",
    "Ustal szyfrowane połączenie z tym kontaktem",
  }
  for _, text in ipairs(ui) do assertIn(SRC.ui, text, "ui") end
end

local function t_sas()
  local expected = {
    "Kod bezpieczeństwa zweryfikowany.",
    "Porównaj kod z rozmówcą poza grą — zgodność potwierdza poufność połączenia.",
  }
  for _, where in ipairs({ "ui", "host" }) do
    for _, text in ipairs(expected) do assertIn(SRC[where], text, where) end
  end
  assertIn(SRC.ui, "Potwierdzam zgodność", "ui")
  assertIn(SRC.host, "Potwierdź, że kody zgadzają się u obu stron", "host")
end

local function t_menu()
  local expected = {
    settings = "Ustawienia",
    sas = "Otwiera widok kodu bezpieczeństwa",
    wipe = "Czyści historię rozmowy u Ciebie i u rozmówcy",
    unpair = "Kasuje klucze szyfrowania po obu stronach",
    ttl = "Nowe wiadomości znikają po wybranym czasie od odczytania",
    edit = "Zmień dopełniacz lub celownik (np. po zmianie odmiany imienia przez MG)",
    ["delete-contact"] = "Usuń kontakt z listy",
    help = "Co daje parowanie, po co kod bezpieczeństwa, jak działają akcje kasujące",
  }
  for _, text in pairs(expected) do assertIn(SRC.ui, text, "ui") end
  assertIn(SRC.ui, "Wymaga włączonego szyfrowania — włącz „Szyfruj szepty”", "ui")
  assertIn(SRC.ui, "Potwierdź akcję", "ui")
  assertIn(SRC.ui, "Anuluj", "ui")
end

local function t_nosnik()
  assertIn(SRC.ui, "Nośnik wychodzący — kliknij, aby zmienić", "ui")
  assertIn(SRC.host, "Nośnik wychodzący — kliknij, aby zmienić", "host")
  assertIn(SRC.ui, '"Nośnik wychodzący dla " .. c.name .. ": " .. opt', "ui")
  assertIn(SRC.host, '"Nośnik wychodzący dla " .. c.name .. ": " .. opt', "host")
end

local function t_topbar_i_picker()
  local host = {
    "Wróć do listy rozmów",
    "Znikające wiadomości: ",
    " — kliknij, aby zmienić",
    "Menu akcji",
    "Telepatia jest 1:1 — wysyłka do wielu odbiorców działa tylko szeptem",
    "Wysyłka tylko do rozmowy, którą widzisz",
    "Wysyłka do zaznaczonych sparowanych kontaktów",
    "Sparuj najpierw",
    "Cała drużyna",
    "Wszyscy na lokacji",
  }
  for _, text in ipairs(host) do assertIn(SRC.host, text, "host") end
end

local function t_negatywy_starych_tekstow()
  local retired = {
    "Szyfrowanie rozjechało się z rozmówcą",
    "Kontakt proponuje szyfrowane połączenie",
    "Oferty parowania skrzyżowały się",
    "Zweryfikuj szyfrowanie z rozmówcą",
    "Stan szyfrowania — kliknij, aby zweryfikować",
    "Wiadomości jawnie — kliknij, aby szyfrować",
    "Kod bezpieczeństwa: ",
    "Pomysł do — 1:1, sesyjny",
    "Szept — domyślnie",
    "dostarczono: ",
    "usunięto u odbiorcy",
    "Niedoręczono",
  }
  for _, where in ipairs({ "ui", "host", "logic", "transport" }) do
    for _, text in ipairs(retired) do assertNotIn(SRC[where], text, where) end
  end
end

local TESTS = {
  { "opis_build", t_opis_build },
  { "opis_readme", t_opis_readme },
  { "onboarding_i_tarcza", t_onboarding_i_tarcza },
  { "bannery_i_parowanie", t_bannery_i_parowanie },
  { "sas", t_sas },
  { "menu", t_menu },
  { "nosnik", t_nosnik },
  { "topbar_i_picker", t_topbar_i_picker },
  { "negatywy_starych_tekstow", t_negatywy_starych_tekstow },
}

return function()
  local failed = {}
  for _, case in ipairs(TESTS) do
    local ok, err = pcall(case[2])
    if ok then
      print("PASS text_parity/" .. case[1])
    else
      failed[#failed + 1] = case[1] .. ": " .. tostring(err)
      print("FAIL text_parity/" .. failed[#failed])
    end
  end
  assert(#failed == 0,
    string.format("text_parity RED: %d/%d scenariuszy", #failed, #TESTS))
end
