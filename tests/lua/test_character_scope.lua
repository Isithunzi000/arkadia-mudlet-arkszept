-- Testy MP-03/5 — izolacja storage i sesji per postac
-- (MP-TRANSPORT-043: "Zmiana postaci przelacza pelny storage i sesje
-- albo bezpiecznie reinicjalizuje"; norma: character_context.js
-- createCharacterContext + syncCharacterContext w arkszept_logic.js).
-- Adaptacja portowa: per-postaci podkatalog char/<slug>/ w profilu
-- (contacts/ttl/machines/entropy) + event gmcp.Char.Name reinicjalizuje
-- runtime (rp resetCharacterRuntime), pule entropii i kontakty; PTT
-- i IoS-gray prefs dostaja prefiks "Nazwa:" jak w normie (LS per postac).
-- Klasy testowe wymagania: positive, negative, race, restart.
-- Runner: tests/lua/run.lua.

local function readFile(path)
  local f = assert(io.open(path, "rb"), "brak pliku: " .. path)
  local s = f:read("*a")
  f:close()
  return s
end

local function exists(path)
  local f = io.open(path, "rb")
  if f then f:close() return true end
  return false
end

local function loadCrypto(name)
  local chunk = assert(loadfile("src/arkszept/crypto_lua/" .. name))
  return chunk()
end

local MODULES = { "version", "base32", "utf8", "caps", "emoji",
  "gmcp_objects", "ios", "storage", "timers", "wire", "vos", "webm",
  "transport", "wav", "vos_io", "vos_controller", "vos_receiver", "logic",
  "ui", "host", "updater", "wiring" }

local stub = assert(loadfile("tests/lua/mudlet_stub.lua"))()

-- capture: opcjonalna tabela na podglad zaleznosci (ios_preview).
-- opts.keepHome: nie czysc profilu — scenariusze restartu potrzebuja danych
-- z poprzedniego zaladowania stosu.
local function loadStack(gmcpName, capture, opts)
  stub.install()
  local home = stub.state().config.home
  if not (opts and opts.keepHome) then
    os.execute('rm -rf "' .. home .. '"')
  end
  _G.arkszept = { crypto = {} }
  _G.arkszept.crypto.sha256 = loadCrypto("sha256.lua")
  _G.SHA256_MODULE = setmetatable({}, { __index = function(_, k)
    return _G.arkszept.crypto.sha256[k] end })
  _G.arkszept.crypto.hmac = loadCrypto("hmac.lua")
  _G.HMAC_MODULE = setmetatable({}, { __index = function(_, k)
    return _G.arkszept.crypto.hmac[k] end })
  _G.arkszept.crypto.hkdf = loadCrypto("hkdf.lua")
  _G.arkszept.crypto.aes_gcm = loadCrypto("aes_gcm.lua")
  _G.arkszept.crypto.x25519 = loadCrypto("x25519.lua")
  _G.arkszept.base32 = assert(loadfile("src/arkszept/base32.lua"))()
  _G.arkszept.utf8 = assert(loadfile("src/arkszept/utf8.lua"))()
  if gmcpName ~= nil then
    _G.gmcp = { Char = { Name = { name = gmcpName } } }
  else
    _G.gmcp = nil
  end
  package.preload["arkszept.audio.runtime"] = function()
    return { new = function() return {} end }
  end
  package.preload["arkszept.ios_io"] = function()
    return { new = function() return {} end }
  end
  package.preload["arkszept.ios_receiver"] = function()
    return { new = function()
      return { cancel = function() end, accept = function() end }
    end }
  end
  package.preload["arkszept.ios_preview"] = function()
    return { new = function(opts)
      if capture then capture.iosPreviewOpts = opts end
      return { cancel = function() end }
    end }
  end
  for _, name in ipairs({ "audio.runtime", "ios_io", "ios_receiver",
                           "ios_preview" }) do
    package.loaded["arkszept." .. name] = nil
  end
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
  loaded.home = home
  return loaded
end

local function emitCharName(name)
  _G.gmcp = { Char = { Name = { name = name } } }
  stub.emitEvent("gmcp.Char.Name")
end

local function contactNames(contacts)
  local out = {}
  for i, c in ipairs(contacts or {}) do out[i] = c.name end
  table.sort(out)
  return table.concat(out, ",")
end

-- ============ positive ============

-- bootstrap z nazwa GMCP od razu zakhada zakres per postac
local function t_bootstrap_scope_positive()
  local s = loadStack("Alojzy")
  assert(s.storage.characterScope and s.storage.characterScope() == "alojzy",
    "zakres storage po bootstrapie = slug postaci")
  s.wiring.addContact("Genowefa")
  assert(exists(s.home .. "/arkszept/char/alojzy/contacts.lua"),
    "kontakty laduja w char/alojzy/")
  s.storage.saveTtlSec("Genowefa", 120)
  assert(exists(s.home .. "/arkszept/char/alojzy/ttl.lua"),
    "TTL laduje w char/alojzy/")
  s.storage.saveMachineSnapshot("Genowefa", { state = "sparowany" })
  assert(exists(s.home .. "/arkszept/char/alojzy/machines.lua"),
    "snapshoty maszyn laduja w char/alojzy/")
  s.storage.saveEntropySnapshot({ events = { 1 } })
  assert(exists(s.home .. "/arkszept/char/alojzy/entropy.lua"),
    "pula entropii laduje w char/alojzy/")
end

-- dwie postacie: pelna izolacja kontaktow na dysku i w pamieci
local function t_two_characters_isolated()
  local s = loadStack("Alojzy")
  s.wiring.addContact("Genowefa")
  emitCharName("Bratislav")
  assert(s.storage.characterScope() == "bratislav",
    "event gmcp.Char.Name przelacza zakres")
  assert(contactNames(s.wiring.contacts) == "",
    "nowa postac startuje z pusta lista kontaktow")
  s.wiring.addContact("Mecenas")
  emitCharName("Alojzy")
  assert(contactNames(s.wiring.contacts) == "Genowefa",
    "powrot do postaci: jej kontakty, nie cudze")
  local diskA = readFile(s.home .. "/arkszept/char/alojzy/contacts.lua")
  local diskB = readFile(s.home .. "/arkszept/char/bratislav/contacts.lua")
  assert(string.find(diskA, "Genowefa", 1, true) ~= nil
    and string.find(diskA, "Mecenas", 1, true) == nil,
    "dysk Alojzego: tylko jego kontakt")
  assert(string.find(diskB, "Mecenas", 1, true) ~= nil
    and string.find(diskB, "Genowefa", 1, true) == nil,
    "dysk Bratislava: tylko jego kontakt")
end

-- slug: spacje i wielkie litery, dokladnosc prefixu PTT wielkoscia liter
local function t_slug_and_prefix_positive()
  local s = loadStack(nil)
  s.storage.scopeCharacter("Zylasty zimnooki mezczyzna")
  assert(s.storage.characterScope() == "zylasty_zimnooki_mezczyzna",
    "slug: male litery, znaki niedozwolone -> _")
  s.storage.scopeCharacter("  Alojzy  ")
  assert(s.storage.characterScope() == "alojzy", "slug: przyciecie spacji")
  -- PTT: prefix dokladna wielkoscia liter z GMCP (jak w normie name + ":")
  _G.gmcp = { Char = { Name = { name = "Alojzy" } } }
  s.ui.saveVoicePtt(true)
  assert(_G.loadPrefs("Alojzy:arkszept.voice_ptt") == true,
    "PTT zapisane pod kluczem z prefixem postaci")
  assert(_G.loadPrefs("arkszept.voice_ptt") == nil,
    "PTT NIE zapisane pod starym wspolnym kluczem")
  assert(s.ui.loadVoicePtt() == true, "PTT odczytane z klucza postaci")
  -- IoS gray tez per postac (rp: klucz IoS gray w LS per postac)
  local capture = {}
  local s2 = loadStack("Alojzy", capture)
  assert(capture.iosPreviewOpts and
    type(capture.iosPreviewOpts.loadGray) == "function",
    "fixture: iosPreview dostarcza loadGray")
  _G.savePrefs("Alojzy:arkszept.v3.ios.gray", true)
  assert(capture.iosPreviewOpts.loadGray() == true,
    "IoS gray czytany z klucza postaci")
  _G.gmcp.Char.Name.name = "Bratislav"
  assert(capture.iosPreviewOpts.loadGray() == false,
    "IoS gray: inna postac nie widzi szarej preferencji")
end

-- ============ negative ============

-- brak GMCP: zachowanie legacy (wspolny, nieprefiksowany katalog)
local function t_no_gmcp_legacy_paths()
  local s = loadStack(nil)
  assert(s.storage.characterScope() == nil,
    "brak postaci = brak zakresu (kontekst zamkniety)")
  s.wiring.addContact("Genowefa")
  assert(exists(s.home .. "/arkszept/contacts.lua"),
    "legacy: kontakty w glownym katalogu profilu")
  assert(not exists(s.home .. "/arkszept/char/alojzy/contacts.lua"),
    "legacy: zadnego podkatalogu char/")
  s.storage.saveTtlSec("Genowefa", 30)
  assert(exists(s.home .. "/arkszept/ttl.lua"), "legacy: TTL w glownym katalogu")
end

-- pusta/niepoprawna nazwa ZAMYKA zakres zamiast cofac dane do wspolnej
-- przestrzeni (1:1 z komentarza normy w character_context.js)
local function t_invalid_name_closes_scope()
  local s = loadStack("Alojzy")
  s.wiring.addContact("Genowefa")
  s.storage.scopeCharacter("")
  assert(s.storage.characterScope() == nil, "pusta nazwa zamyka zakres")
  s.storage.scopeCharacter("   ")
  assert(s.storage.characterScope() == nil, "same spacje zamyka zakres")
  s.storage.scopeCharacter(nil)
  assert(s.storage.characterScope() == nil, "nil zamyka zakres")
  -- po zamknieciu zapis nie leci do wspolnej przestrzeni postaci,
  -- lecz do legacy — ale kluczowe: dane Alojzego zostaja nietkniete
  local diskA = readFile(s.home .. "/arkszept/char/alojzy/contacts.lua")
  assert(string.find(diskA, "Genowefa", 1, true) ~= nil,
    "dane postaci nietkniete po zamknieciu zakresu")
end

-- ============ race ============

-- zmiana postaci w trakcie zycia procesu: runtime korelacji/echa
-- reinicjalizowany (rp resetCharacterRuntime), kontakty wymienione,
-- obiekty starej postaci osierocone
local function t_character_switch_resets_runtime()
  local s = loadStack("Alojzy")
  local resets = 0
  local origReset = s.logic.resetRuntime
  s.logic.resetRuntime = function()
    resets = resets + 1
    if origReset then return origReset() end
  end
  local genowefa = s.wiring.addContact("Genowefa")
  local stirred = 0
  local origStir = s.wiring.stirEntropy
  s.wiring.stirEntropy = function(tag)
    stirred = stirred + 1
    if origStir then return origStir(tag) end
  end
  -- 3 zdarzenia przed zmiana: licznik puli Alojzego rosnie
  s.wiring.stirEntropy("pair")
  s.wiring.stirEntropy("pair")
  s.wiring.stirEntropy("pair")
  emitCharName("Bratislav")
  assert(resets == 1, "zmiana postaci reinicjalizuje runtime dokladnie raz")
  assert(contactNames(s.wiring.contacts) == "", "kontakty starej postaci znikaja")
  assert(s.wiring.contacts[1] ~= genowefa, "stary obiekt kontaktu osierocony")
  assert(s.ui.contacts == s.wiring.contacts, "ui dostaje nowa tablice kontaktow")
  assert(s.logic.contacts == s.wiring.contacts, "logika dostaje nowa tablice")
  -- entropia nowej postaci: swieza pula ze snapshota swojego katalogu;
  -- pierwsze zdarzenie nowej postaci liczy sie od zera (nie od puli
  -- poprzednika) — 1:1 z per-postaci entropia z WIRE-v2 pkt. 9
  s.wiring.stirEntropy("pair")
  assert(stirred == 4, "nowa pula entropii przyjmuje zdarzenia")
  local snap = s.storage.loadEntropySnapshot()
  assert(type(snap) == "table" and snap.events == 1,
    "pula entropii nowej postaci: licznik od zera, nie ciag dawcy")
  local c2 = s.wiring.addContact("Mecenas")
  assert(c2.characterGeneration ~= nil, "nowy kontakt ma generacje postaci")
  -- ten sam event bez zmiany nazwy = no-op
  emitCharName("Bratislav")
  assert(resets == 1, "powtórzony event bez zmiany nazwy = no-op")
end

-- ============ restart ============

-- dane per postac przetrwaja przeładowanie modulow (nowy proces Lua)
local function t_scoped_data_survives_reload()
  local s = loadStack("Alojzy")
  s.wiring.addContact("Genowefa")
  local s2 = loadStack("Alojzy", nil, { keepHome = true })
  assert(contactNames(s2.wiring.contacts) == "Genowefa",
    "po reloadzie postaci jej kontakty sa na miejscu")
  local s3 = loadStack(nil, nil, { keepHome = true })
  assert(contactNames(s3.wiring.contacts) == "",
    "bez postaci (legacy) lista jest pusta — zadnego wycieku z char/")
end

-- preferencje PTT per postac przetrwaja przeładowanie
local function t_ptt_pref_survives_reload()
  local s = loadStack("Alojzy")
  s.ui.saveVoicePtt(true)
  local s2 = loadStack("Alojzy", nil, { keepHome = true })
  assert(s2.ui.loadVoicePtt() == true, "PTT postaci po reloadzie")
  local s3 = loadStack("Bratislav", nil, { keepHome = true })
  assert(s3.ui.loadVoicePtt() == false, "inna postac nie widzi PTT Alojzego")
end

-- ============ negative: pusta/niepoprawna nazwa z GMCP ============

-- event gmcp.Char.Name z pusta nazwa ZAMYKA zakres (kontekst zamkniety,
-- dane nie wracaja do wspolnej przestrzeni); preferencje PTT i IoS gray
-- spadaja na legacy, nieprefiksowany klucz
local function t_empty_character_name()
  local s = loadStack("Alojzy")
  s.wiring.addContact("Genowefa")
  emitCharName("")
  assert(s.storage.characterScope() == nil,
    "pusta nazwa z eventu zamyka zakres")
  -- dane postaci nietkniete
  local diskA = readFile(s.home .. "/arkszept/char/alojzy/contacts.lua")
  assert(string.find(diskA, "Genowefa", 1, true) ~= nil,
    "dane postaci nietkniete po pustej nazwie")
  -- preferencje: fallback na nieprefiksowany klucz legacy
  s.ui.saveVoicePtt(true)
  assert(_G.loadPrefs("arkszept.voice_ptt") == true,
    "PTT przy zamknietym kontekscie: legacy klucz")
  assert(_G.loadPrefs("Alojzy:arkszept.voice_ptt") == nil,
    "PTT przy zamknietym kontekscie: bez prefiksu postaci")
  assert(s.ui.loadVoicePtt() == true, "PTT odczyt z legacy klucza")
  -- same spacje: po przycieciu pusto -> tez zamkniecie
  emitCharName("Alojzy")
  assert(s.storage.characterScope() == "alojzy", "nazwa niepusta otwiera zakres")
  emitCharName("   ")
  assert(s.storage.characterScope() == nil, "same spacje zamyka zakres")
  -- ui prefix przy pustej nazwie: pusty prefix (legacy klucz)
  _G.gmcp = { Char = { Name = { name = "  " } } }
  assert(s.ui.loadVoicePtt() == true,
    "ui: pusta nazwa po przycieciu -> legacy klucz")
end

-- czesciowe tabele GMCP i nie-stringowa nazwa: zaden odczyt nie wywala
-- handlera, kontekst zamkniety zamiast blednego zakresu
local function t_partial_gmcp_tables()
  local s = loadStack("Alojzy")
  assert(s.storage.characterScope() == "alojzy", "start z zakresem")
  local cases = {
    {},                                  -- brak Char
    { Char = {} },                       -- brak Name
    { Char = { Name = {} } },            -- brak pola name
    { Char = { Name = { name = 123 } } },-- nie-string
  }
  for i, g in ipairs(cases) do
    _G.gmcp = g
    stub.emitEvent("gmcp.Char.Name")
    assert(s.storage.characterScope() == nil,
      "czesciowy GMCP #" .. i .. " zamyka zakres zamiast crashu")
  end
  -- przywrocenie pelnego GMCP reaktywuje zakres
  emitCharName("Alojzy")
  assert(s.storage.characterScope() == "alojzy", "pelny GMCP wraca do zakresu")
end

-- ============ pokrycie galezi onCharacterName ============

-- strona prawdziwa/falszywa kazdego warunku przełaczania postaci:
-- resetRuntime nil, reassembly obecne (fragment multi-line w buforze),
-- ui aktywne z otwartym kontaktem, ui.cancelInline/renderActiveHistory
-- chwilowo niedostepne, require("arkszept.ui") padajacy albo nil-owy
local function t_on_character_name_branches()
  local s = loadStack("Alojzy")
  local genowefa = s.wiring.addContact("Genowefa")
  -- 1) reassembly nie-nil: zjadamy pierwszy fragment szyfrogramu
  local bytes = {}
  for i = 1, 3000 do bytes[i] = 0x78 end
  local lines = s.wire.armorPayload(bytes, "AAA")
  assert(#lines >= 2, "fixture: multi-line armor")
  assert(s.wiring.ingestIncomingLine("Genowefa", lines[1], "szept") == true,
    "fragment zjedzony do bufora reassembly")
  -- 2) ui.activeContact ustawione -> ma zgasnac po zmianie postaci
  s.ui.activeContact = genowefa
  -- 3) ui.cancelInline / renderActiveHistory chwilowo niedostepne
  local origCancel, origRender = s.ui.cancelInline, s.ui.renderActiveHistory
  s.ui.cancelInline = nil
  s.ui.renderActiveHistory = nil
  -- 4) logic.resetRuntime chwilowo niedostepne: zmiana nadal przechodzi
  local origReset = s.logic.resetRuntime
  s.logic.resetRuntime = nil
  emitCharName("Bratislav")
  assert(s.storage.characterScope() == "bratislav",
    "zmiana postaci przechodzi bez resetRuntime")
  assert(s.ui.activeContact == nil, "ui.activeContact zgaszone po zmianie")
  assert(s.ui.contacts == s.wiring.contacts, "ui dostaje nowe kontakty")
  -- 5a) require("arkszept.ui") padajacy w trakcie zmiany: kontekst
  -- przelacza sie mimo to (pcall)
  local origPreload = package.preload["arkszept.ui"]
  package.preload["arkszept.ui"] = function() error("ui niedostepne") end
  package.loaded["arkszept.ui"] = nil
  emitCharName("Alojzy")
  assert(s.storage.characterScope() == "alojzy",
    "zmiana postaci przechodzi mimo padajacego require ui")
  -- 5b) require zwracajacy falsy (skrot loaded=false): tez nie blokuje
  package.preload["arkszept.ui"] = origPreload
  package.loaded["arkszept.ui"] = false
  emitCharName("Bratislav")
  assert(s.storage.characterScope() == "bratislav",
    "falsy ui nie blokuje zmiany postaci")
  -- 5c) po przywroceniu preloadu (zwracajacego oryginalny modul ui)
  -- nastepne przełaczenie odswieza ui normalnie
  local origUi = s.ui
  package.preload["arkszept.ui"] = function() return origUi end
  package.loaded["arkszept.ui"] = nil
  emitCharName("Alojzy")
  assert(s.storage.characterScope() == "alojzy",
    "po przywroceniu preloadu kolejna zmiana dziala")
  assert(s.ui.contacts == s.wiring.contacts,
    "ui odswiezone po przywroceniu preloadu")
  package.preload["arkszept.ui"] = origPreload
  package.loaded["arkszept.ui"] = nil
  -- przywrocenie zastapionych pol (dalsze grupy tego pliku i inne pliki
  -- korzystaja z pelnego modulu ui/logic)
  s.ui.cancelInline = origCancel
  s.ui.renderActiveHistory = origRender
  s.logic.resetRuntime = origReset
end

-- ============ straznicy zrodla ============

local function t_source_guards()
  local storage = readFile("src/arkszept/storage.lua")
  assert(string.find(storage, "scopeCharacter", 1, true),
    "storage: scopeCharacter istnieje")
  assert(string.find(storage, "characterScope", 1, true),
    "storage: characterScope istnieje")
  assert(string.find(storage, "/char/", 1, true),
    "storage: podkatalog char/")
  local wiring = readFile("src/arkszept/wiring.lua")
  assert(string.find(wiring, "gmcp.Char.Name", 1, true),
    "wiring: event gmcp.Char.Name obslugiwany")
  assert(string.find(wiring, "resetRuntime", 1, true),
    "wiring: resetRuntime przy zmianie postaci")
  local ui = readFile("src/arkszept/ui.lua")
  assert(string.find(ui, "voice_ptt", 1, true), "ui: PTT istnieje")
end

-- ============ run ============

local tests = {
  t_bootstrap_scope_positive,
  t_two_characters_isolated,
  t_slug_and_prefix_positive,
  t_no_gmcp_legacy_paths,
  t_invalid_name_closes_scope,
  t_character_switch_resets_runtime,
  t_scoped_data_survives_reload,
  t_ptt_pref_survives_reload,
  t_empty_character_name,
  t_partial_gmcp_tables,
  t_on_character_name_branches,
  t_source_guards,
}

return function()
  -- kazdy test w pcall: przy bledzie dalej sprzatamy globalny stan
  -- (_G.gmcp, preloads stubow), zeby nic nie przeciekalo do innych plikow
  -- w tym samym procesie runnera
  local errors = {}
  for _, t in ipairs(tests) do
    local ok, err = pcall(t)
    if not ok then errors[#errors + 1] = tostring(err) end
  end
  for _, name in ipairs({ "audio.runtime", "ios_io", "ios_receiver",
                           "ios_preview" }) do
    package.preload["arkszept." .. name] = nil
    package.loaded["arkszept." .. name] = nil
  end
  _G.gmcp = nil
  if #errors > 0 then
    error(table.concat(errors, "\n"), 0)
  end
  print("character_scope: " .. #tests .. " grup OK")
end
