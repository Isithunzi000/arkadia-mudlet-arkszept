-- Natywny kontrakt table.save/table.load i restart persystencji M4.
-- Mudlet 5.0.1 table.load(path, target) wypelnia target, nic nie zwraca.
local stub = assert(loadfile("tests/lua/mudlet_stub.lua"))()
stub.install()
os.execute('rm -rf "' .. stub.state().config.home .. '"')
os.execute('mkdir -p "' .. stub.state().config.home .. '/arkszept"')
package.loaded["arkszept.storage"] = nil
package.preload["arkszept.storage"] = function()
  return assert(loadfile("src/arkszept/storage.lua"))()
end
local storage = require("arkszept.storage")
local home = stub.state().config.home .. "/arkszept/"

local function writeFile(path, data)
  local f = assert(io.open(path, "wb"))
  f:write(data)
  f:close()
end

local function readFile(path)
  local f = assert(io.open(path, "rb"))
  local data = f:read("*a")
  f:close()
  return data
end

local function getUpvalue(fn, name)
  local index = 1
  while true do
    local current, value = debug.getupvalue(fn, index)
    if not current then error("brak zaleznosci " .. name) end
    if current == name then return value end
    index = index + 1
  end
end

local function t_native_load_contract()
  assert(table.save(home .. "native.lua", { answer = 42 }) == true)
  local target = {}
  local returned = table.load(home .. "native.lua", target)
  assert(returned == nil, "table.load nie zwraca deserializowanej tabeli")
  assert(target.answer == 42, "table.load wypelnia przekazany target")
end

local function t_ttl_restart()
  storage.saveTtlSec("Zenon", 30)
  assert(storage.loadTtlSec("Zenon") == 30, "TTL po restarcie")
  storage.saveTtlSec("Kazik", 120)
  assert(storage.loadTtlSec("Zenon") == 30, "merge TTL zachowuje Zenona")
  assert(storage.loadTtlSec("Kazik") == 120, "merge TTL zachowuje Kazika")
  storage.saveTtlSec("Zenon", nil)
  assert(storage.loadTtlSec("Zenon") == nil, "wylaczenie TTL")
  assert(storage.loadTtlSec("Kazik") == 120, "wylaczenie nie kasuje innych")
end

local function t_ttl_save_result()
  assert(storage.saveTtlSec("Zenon", 30) == true, "zapis TTL zwraca true")
  local oldSave = table.save
  table.save = function() error("kontrolowany brak zapisu") end
  local result = storage.saveTtlSec("Zenon", 600)
  table.save = oldSave
  assert(result == false, "blad zapisu TTL zwraca false")
  assert(storage.loadTtlSec("Zenon") == 30,
    "odmowa zapisu zostawia poprzednia wartosc na dysku")
end

local function t_machine_restart()
  storage.saveMachineSnapshot("Zenon", { state = "sparowany",
    fp8 = { 1, 2, 3 }, session = { send = 7 } })
  local snap = storage.loadMachineSnapshot("Zenon")
  assert(type(snap) == "table" and snap.state == "sparowany",
    "snapshot maszyny po restarcie")
  assert(snap.fp8[3] == 3 and snap.session.send == 7,
    "zagniezdzone dane maszyny")
  storage.saveMachineSnapshot("Kazik", { state = "niesparowany" })
  assert(storage.loadMachineSnapshot("Zenon").state == "sparowany",
    "merge maszyn zachowuje Zenona")
  assert(storage.loadMachineSnapshot("Kazik").state == "niesparowany",
    "druga maszyna")
end

local function t_entropy_restart()
  assert(storage.saveEntropySnapshot({ pool = { 4, 5, 6 },
    events = 70, draws = 3 }) ~= false)
  local snap = storage.loadEntropySnapshot()
  assert(type(snap) == "table" and snap.events == 70 and snap.draws == 3,
    "liczniki entropii po restarcie")
  assert(snap.pool[2] == 5, "pula entropii po restarcie")
end

local function t_contacts_restart()
  local contacts = {{
    name = "Zenon", genitive = "zenona", dative = "zenonowi",
    bearer = "telepatia", desync = true, encryptOut = false,
    unseenCount = 2, scrollTop = 11, voiceMuted = true,
    machine = { state = "sparowany", fp8 = { 9, 8 } },
    history = {
      { dir = "in", payload = "tajne", channel = "szept" },
      { dir = "in", text = "wiadomość głosowa (1,0 s)",
        voice = { codecId = 6, durationMs = 1000, caption = "",
          bitstream = { 0, 255, 1, 128 } } },
    },
  }}
  assert(storage.saveContacts(contacts) == true, "zapis kontaktow")
  local revived = 0
  local out = storage.loadContacts(function(c, machine)
    revived = revived + 1
    c.machine = { state = machine.state, fp8 = machine.fp8 }
  end)
  assert(revived == 1 and #out == 1, "odczyt i revive kontaktu")
  local c = out[1]
  assert(c.name == "Zenon" and c.genitive == "zenona"
    and c.dative == "zenonowi", "nazwa i formy po restarcie")
  assert(c.machine.state == "sparowany" and c.machine.fp8[2] == 8,
    "maszyna kontaktu po restarcie")
  assert(#c.history == 0,
    "historia jest stanem biezacej instancji i po restarcie zaczyna sie pusta")
  assert(c.unseenCount == 2 and c.scrollTop == 11 and c.voiceMuted == true,
    "pola kontaktu po restarcie")
  assert(c.bearer == nil and c.encryptOut == true,
    "nosnik i checkbox nie sa persistowane")
  assert(contacts[1].history[1].payload == "tajne"
    and contacts[1].history[2].voice.bitstream[2] == 255,
    "zapis i odczyt nie niszcza historii w biezacej sesji RAM")
end

local function t_environment_fallbacks()
  local oldHome = getMudletHomeDir
  local oldLfs = lfs
  local oldSave = table.save
  local calls = {}
  getMudletHomeDir = nil
  lfs = nil
  table.save = function(path, data)
    calls[#calls + 1] = { path = path, count = #data }
    return true
  end
  local saved = storage.saveContacts(nil)
  getMudletHomeDir = oldHome
  lfs = {}
  storage.saveTtlSec("BezMkdir", 30)
  local made = {}
  lfs = { mkdir = function(path)
    made[#made + 1] = path
    return true
  end }
  storage.saveTtlSec("ZMkdir", 30)
  getMudletHomeDir = oldHome
  lfs = oldLfs
  table.save = oldSave
  assert(saved == true and #calls == 3, "zapis dziala bez opcjonalnych zaleznosci")
  assert(calls[1].path == "./arkszept/contacts.lua" and calls[1].count == 0,
    "brak katalogu domowego i nil contacts daja pusty zapis lokalny")
  assert(calls[2].path == home .. "ttl.lua",
    "brak lfs.mkdir nie zmienia sciezki TTL")
  assert(#made == 1 and made[1] == stub.state().config.home .. "/arkszept",
    "dostepne lfs.mkdir jest wywolywane dla katalogu danych")
end

local function t_load_table_failure()
  os.remove(home .. "ttl.lua")
  os.remove(home .. "machines.lua")
  assert(storage.loadTtlSec("BrakPliku") == nil,
    "brak pliku TTL oznacza wylaczone znikajace wiadomosci")
  assert(storage.loadMachineSnapshot("BrakPliku") == nil,
    "brak pliku maszyn oznacza brak snapshotu")
  writeFile(home .. "entropy.lua", "to nie jest poprawna tabela")
  local snap = storage.loadEntropySnapshot()
  os.remove(home .. "entropy.lua")
  assert(snap == nil, "uszkodzony plik entropii nie staje sie pusta pula")
end

local function t_image_bytes_edges()
  os.execute('mkdir -p "' .. home .. 'img"')
  local oldLfs = lfs
  lfs = nil
  local emptyPath = storage.saveImageBytes("Pusty", nil)
  lfs = {}
  local binPath = storage.saveImageBytes("Bin", { format = 99 })
  local imageDirs = {}
  lfs = { mkdir = function(path)
    imageDirs[#imageDirs + 1] = path
    os.execute('mkdir -p "' .. path .. '"')
    return true
  end }
  local textPath = storage.saveImageBytes("Tekst", { format = 1, bytes = "A\0B" })
  local arrayPath = storage.saveImageBytes("Tablica", { format = 2, bytes = { 65, 0, 66 } })
  lfs = oldLfs
  assert(emptyPath and emptyPath:match("%.webp$") and readFile(emptyPath) == "",
    "brak obrazu zapisuje puste WebP")
  assert(binPath and binPath:match("%.bin$") and readFile(binPath) == "",
    "nieznany format i brak bajtow daja pusty BIN")
  assert(textPath and textPath:match("%.png$") and readFile(textPath) == "A\0B",
    "bajty stringa sa zapisywane bez konwersji")
  assert(arrayPath and arrayPath:match("%.jpg$") and readFile(arrayPath) == "A\0B",
    "tablica bajtow zachowuje zero i kolejnosc")
  assert(#imageDirs == 4 and imageDirs[2] == home .. "img" and imageDirs[4] == home .. "img",
    "katalog obrazow jest tworzony przy kazdym nowym obrazie")
  for _, path in ipairs({ emptyPath, binPath, textPath, arrayPath }) do os.remove(path) end
end

local function t_image_write_failures()
  local oldOpen = io.open
  io.open = function(path, mode)
    if mode == "wb" then return nil end
    return oldOpen(path, mode)
  end
  local noFile = storage.saveImageBytes("BrakPliku", { bytes = "x" })
  io.open = oldOpen
  assert(noFile == nil, "brak deskryptora zapisu zwraca nil")

  local closed = 0
  io.open = function(path, mode)
    if mode == "wb" then
      return {
        write = function() error("kontrolowany blad zapisu") end,
        close = function() closed = closed + 1 end,
      }
    end
    return oldOpen(path, mode)
  end
  local failed = storage.saveImageBytes("BladZapisu", { bytes = "x" })
  io.open = oldOpen
  assert(failed == nil and closed == 1,
    "blad write zwraca nil i zamyka deskryptor")
end

local function t_preview_failures()
  assert(storage.saveImagePreview("Typ", {}) == nil,
    "preview odrzuca sciezke inna niz string")
  assert(storage.saveImagePreview("Brak", home .. "nie-ma.png") == nil,
    "preview odrzuca nieotwieralny plik")

  local oldOpen = io.open
  local closed = 0
  io.open = function(path, mode)
    if mode == "rb" and path == home .. "read-error.png" then
      return {
        read = function() error("kontrolowany blad odczytu") end,
        close = function() closed = closed + 1 end,
      }
    end
    return oldOpen(path, mode)
  end
  local readError = storage.saveImagePreview("Blad", home .. "read-error.png")
  io.open = oldOpen
  assert(readError == nil and closed == 1,
    "blad read zwraca nil i zamyka deskryptor")

  io.open = function(path, mode)
    if mode == "rb" and path == home .. "read-number.png" then
      return {
        read = function() return 7 end,
        close = function() closed = closed + 1 end,
      }
    end
    return oldOpen(path, mode)
  end
  local wrongType = storage.saveImagePreview("Liczba", home .. "read-number.png")
  io.open = oldOpen
  assert(wrongType == nil and closed == 2,
    "wynik read inny niz string jest odrzucany")

  writeFile(home .. "valid-preview.png", "PNG\0DANE")
  local preview = storage.saveImagePreview("Poprawny", home .. "valid-preview.png")
  assert(preview and preview:match("%.png$") and readFile(preview) == "PNG\0DANE",
    "poprawny preview kopiuje bajty do pliku PNG")
  os.remove(home .. "valid-preview.png")
  os.remove(preview)
end

local function t_remove_non_table()
  assert(storage.removeImageFiles(7) == false,
    "usuwanie obrazow odrzuca wejscie inne niz tabela")
  assert(storage.removeImageFiles({ path = 7 }) == false,
    "pola obrazu inne niz string sa pomijane")

  os.execute('mkdir -p "' .. home .. 'img"')
  local inside = home .. "img/do-usuniecia.png"
  local outside = home .. "poza-katalogiem.png"
  writeFile(inside, "wewnatrz")
  writeFile(outside, "na zewnatrz")
  local oldRemove = os.remove
  local removals = {}
  os.remove = function(path)
    removals[#removals + 1] = path
    return oldRemove(path)
  end
  local removed = storage.removeImageFiles({
    path = inside,
    sourcePath = inside,
    previewPath = outside,
  })
  os.remove = oldRemove
  assert(removed == true and io.open(inside, "rb") == nil,
    "unikalna sciezka w katalogu obrazow jest usuwana")
  assert(#removals == 1 and removals[1] == inside,
    "duplikat sciezki jest usuwany tylko raz, a sciezka zewnetrzna nigdy")
  assert(readFile(outside) == "na zewnatrz",
    "sciezka spoza katalogu obrazow pozostaje nietknieta")
  assert(storage.removeImageFiles({}) == false,
    "pusty obraz nie usuwa zadnego pliku")
  os.remove(outside)
end

local function t_history_and_contact_defaults()
  local contacts = {
    { name = "Domyslny", history = {
      {}, "surowy wpis", { text = "zachowane", voice = { bitstream = { 1, 2 } } },
    } },
    { name = "Drugi" },
  }
  assert(storage.saveContacts(contacts) == true, "zapis kontaktow z wartosciami domyslnymi")
  local raw = {}
  table.load(home .. "contacts.lua", raw)
  assert(#raw == 2 and raw[1].genitive == "" and raw[1].dative == "",
    "puste formy kontaktu sa serializowane jako puste stringi")
  assert(raw[1].unseenCount == 0 and raw[1].scrollTop == -1
    and raw[1].voiceMuted == false, "domyslne liczniki i flaga glosu")
  assert(type(raw[1].history[1]) == "table" and next(raw[1].history[1]) == nil
    and raw[1].history[2] == "surowy wpis",
    "puste i nietabelowe wpisy historii zachowuja strukture")
  assert(raw[1].history[3].text == "zachowane" and raw[1].history[3].voice == nil,
    "serializacja zachowuje pozostale pola i usuwa tylko glos")
  assert(type(raw[2].history) == "table" and #raw[2].history == 0,
    "brak historii daje pusta tablice do zapisu")
end

local function t_load_contacts_rejects_and_defaults()
  os.remove(home .. "contacts.lua")
  assert(#storage.loadContacts() == 0,
    "brak pliku kontaktow daje pusta liste")
  assert(table.save(home .. "contacts.lua", {
    7,
    { name = 7 },
    { name = "" },
    { name = "Surowy", genitive = 7, dative = 7,
      unseenCount = "nie-liczba", scrollTop = {} },
  }) == true)
  local out = storage.loadContacts()
  assert(#out == 1 and out[1].name == "Surowy",
    "odczyt odrzuca wpisy bez poprawnej nazwy")
  assert(out[1].genitive == "" and out[1].dative == "",
    "niepoprawne formy kontaktu wracaja do pustych stringow")
  assert(out[1].unseenCount == 0 and out[1].scrollTop == -1,
    "niepoprawne liczniki wracaja do wartosci domyslnych")
  assert(out[1].machine == nil and out[1].history[1] == nil,
    "brak revive nie tworzy maszyny ani historii")
end

local function t_save_contacts_error()
  local oldSave = table.save
  local oldPrint = print
  local messages = {}
  table.save = function() error("kontrolowany brak zapisu") end
  print = function(message) messages[#messages + 1] = tostring(message) end
  local result = storage.saveContacts({})
  table.save = oldSave
  print = oldPrint
  assert(result == false and #messages == 1
    and messages[1]:find("zapis kontaktow nieudany", 1, true),
    "blad table.save zwraca false i jeden komunikat")
end

return function()
  t_native_load_contract()
  t_ttl_restart()
  t_ttl_save_result()
  t_machine_restart()
  t_entropy_restart()
  t_contacts_restart()
  t_environment_fallbacks()
  t_load_table_failure()
  t_image_bytes_edges()
  t_image_write_failures()
  t_preview_failures()
  t_remove_non_table()
  t_history_and_contact_defaults()
  t_load_contacts_rejects_and_defaults()
  t_save_contacts_error()
  print("STORAGE OK: 14 grup")
end
