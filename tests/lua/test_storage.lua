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
  assert(c.history[1].payload == "tajne" and c.history[1].channel == "szept",
    "historia po restarcie")
  assert(c.unseenCount == 2 and c.scrollTop == 11 and c.voiceMuted == true,
    "pola kontaktu po restarcie")
  assert(c.bearer == nil and c.encryptOut == true,
    "nosnik i checkbox nie sa persistowane")
  assert(contacts[1].history[2].voice.bitstream[2] == 255,
    "zapis nie niszczy bitstreamu w biezacej sesji RAM")
  assert(c.history[2].text == "wiadomość głosowa (1,0 s)",
    "etykieta glosu zostaje w zwyklej historii")
  assert(c.history[2].voice == nil,
    "bitstream i metadane glosu nie przechodza przez reload")
end

return function()
  t_native_load_contract()
  t_ttl_restart()
  t_machine_restart()
  t_entropy_restart()
  t_contacts_restart()
end
