-- Jedna wlasna oferta parowania i swiadome, lokalne anulowanie.
-- Norma: Dargoth 4.2.2, wire.js clickPair/cancelPairOffer oraz
-- index.ts renderBanner/doCancelPairOfferClick. Runner: tests/lua/run.lua.

local stub = assert(loadfile("tests/lua/mudlet_stub.lua"))()
stub.install()
_G.arkszept = { crypto = {} }
os.execute('rm -rf "' .. stub.state().config.home .. '"')

local function loadCrypto(name)
  return assert(loadfile("src/arkszept/crypto_lua/" .. name))()
end
_G.arkszept.crypto.sha256 = loadCrypto("sha256.lua")
_G.SHA256_MODULE = setmetatable({}, { __index = function(_, k)
  return _G.arkszept.crypto.sha256[k] end })
_G.arkszept.crypto.hmac = loadCrypto("hmac.lua")
_G.HMAC_MODULE = setmetatable({}, { __index = function(_, k)
  return _G.arkszept.crypto.hmac[k] end })
_G.arkszept.crypto.hkdf = loadCrypto("hkdf.lua")
_G.arkszept.crypto.aes_gcm = loadCrypto("aes_gcm.lua")
_G.arkszept.crypto.x25519 = loadCrypto("x25519.lua")

local MODULES = { "version", "base32", "utf8", "caps", "emoji",
  "gmcp_objects", "ios", "storage", "timers", "wire", "transport",
  "logic", "ui", "host", "updater", "wiring" }
for _, name in ipairs(MODULES) do package.loaded["arkszept." .. name] = nil end
for _, name in ipairs(MODULES) do
  package.preload["arkszept." .. name] = function()
    return assert(loadfile("src/arkszept/" .. name .. ".lua"))()
  end
end
local loaded = {}
for _, name in ipairs(MODULES) do
  local m = require("arkszept." .. name)
  assert(m ~= nil, "modul " .. name .. " zwrocil nil")
  if type(m) == "table" then assert(not m._error, name .. ": " .. tostring(m._error)) end
  loaded[name] = m
  _G.arkszept[name] = m
end

local wiring, logic, wire = loaded.wiring, loaded.logic, loaded.wire
local ui, host = loaded.ui, loaded.host

local function seedEntropy()
  for i = 1, 70 do wiring.stirEntropy("offer-test-" .. i) end
end

local function machineHarness(byte, persistFn)
  local generated, snapshots = 0, {}
  local machine = wire.newContactMachine2{
    generateKeyPair = function()
      generated = generated + 1
      local priv = {}
      for i = 1, 32 do priv[i] = 0 end
      priv[2], priv[3] = generated, byte
      return { priv = priv, pub = wire.x25519Base(priv) }
    end,
    persist = function(snapshot)
      snapshots[#snapshots + 1] = snapshot
      if persistFn then return persistFn(snapshot) end
      return true
    end,
    setTimeoutFn = function() return 1 end,
    clearTimeoutFn = function() end,
    caps = 0,
  }
  return {
    machine = machine,
    snapshots = snapshots,
    generated = function() return generated end,
  }
end

local function assertFailure(result, reason)
  assert(type(result) == "table" and result.ok == false,
    "oczekiwano ok=false, jest: " .. tostring(result and result.ok))
  assert(result.reason == reason, "powod: " .. tostring(result.reason))
  assert(result.frame == nil, "blad nie moze zawierac ramki")
end

local function t_second_offer_rejected_before_side_effects()
  local h = machineHarness(41)
  local first = h.machine.clickPair()
  assert(first and first.ok == true and first.frame, "pierwsza oferta poprawna")
  local pending, frame = h.machine.pending[1], h.machine.lastOfferFrame
  local snapshots = #h.snapshots
  local second = h.machine.clickPair()
  assertFailure(second, "istnieje oczekujaca oferta parowania")
  assert(h.generated() == 1, "druga oferta odrzucona przed keygen")
  assert(#h.snapshots == snapshots, "druga oferta odrzucona przed persist")
  assert(h.machine.pendingCount() == 1 and h.machine.pending[1] == pending,
    "pierwsza oferta pozostaje jedyna i nietknieta")
  assert(h.machine.lastOfferFrame == frame, "ostatnia ramka pozostaje nietknieta")
end

local function t_cancel_allows_fresh_offer()
  local h = machineHarness(42)
  local old = h.machine.clickPair()
  local oldPub = wire.parseFrame2(old.frame).pub
  local cancelled = h.machine.cancelPairOffer()
  assert(type(cancelled) == "table" and cancelled.ok == true, "anulowanie ok")
  assert(cancelled.frame == nil, "anulowanie nie zwraca ramki")
  assert(h.machine.pendingCount() == 0, "anulowanie zdejmuje oferte")
  assert(h.machine.state == "niesparowany", "oczekuje -> niesparowany")
  assert(h.machine.lastOfferFrame == nil, "ostatnia ramka oferty skasowana")
  assertFailure(h.machine.cancelPairOffer(), "brak oczekujacej oferty parowania")
  local fresh = h.machine.clickPair()
  assert(fresh and fresh.ok == true and fresh.frame, "nowa oferta po anulowaniu")
  assert(wire.compareBytes(wire.parseFrame2(fresh.frame).pub, oldPub) ~= 0,
    "nowa oferta ma inny klucz publiczny")
end

local function t_cancel_repair_keeps_paired_state()
  local h = machineHarness(43)
  h.machine.state = "sparowany"
  assert(h.machine.clickPair().ok == true, "oferta ponownego parowania")
  assert(h.machine.cancelPairOffer().ok == true, "anulowanie ponownego parowania")
  assert(h.machine.state == "sparowany", "anulowanie nie kasuje aktywnego parowania")
  assert(h.machine.pendingCount() == 0, "brak oferty po anulowaniu")
end

local function t_new_offer_persist_false_rolls_back()
  local h = machineHarness(44, function() return false end)
  local ok, result = pcall(h.machine.clickPair)
  assert(ok, "odmowa persist nie moze wyrzucac wyjatku")
  assertFailure(result, "awaria zapisu stanu — wysylka przerwana")
  assert(h.machine.pendingCount() == 0 and h.machine.state == "niesparowany",
    "nowa oferta cofnieta atomowo")
  assert(h.machine.lastOfferFrame == nil, "brak ramki po cofnieciu")
end

local function t_new_offer_persist_exception_rolls_back()
  local h = machineHarness(45, function() error("symulowany blad zapisu") end)
  local ok, result = pcall(h.machine.clickPair)
  assert(ok, "wyjatek persist zamieniony na wynik ok=false")
  assertFailure(result, "awaria zapisu stanu — wysylka przerwana")
  assert(h.machine.pendingCount() == 0 and h.machine.state == "niesparowany",
    "wyjatek persist cofa nowa oferte")
end

local function t_cancel_persist_failure_rolls_back()
  local fail = false
  local h = machineHarness(46, function() return not fail end)
  assert(h.machine.clickPair().ok == true, "oferta przed awaria")
  local pending, frame = h.machine.pending[1], h.machine.lastOfferFrame
  fail = true
  local ok, result = pcall(h.machine.cancelPairOffer)
  assert(ok, "odmowa persist przy anulowaniu bez wyjatku")
  assertFailure(result, "awaria zapisu stanu — wysylka przerwana")
  assert(h.machine.pendingCount() == 1 and h.machine.pending[1] == pending,
    "anulowanie cofniete, oferta zostaje")
  assert(h.machine.state == "oczekuje" and h.machine.lastOfferFrame == frame,
    "stan i ramka przywrocone po bledzie zapisu")
  fail = false
  assert(h.machine.cancelPairOffer().ok == true, "ponowienie po odzyskaniu zapisu")
end

local function t_snapshot_with_many_offers_is_reset_atomically()
  local h = machineHarness(47)
  assert(h.machine.clickPair().ok == true, "zrodlo snapshotu")
  local snapshot = h.machine.snapshot()
  snapshot.pending[2] = { pub = snapshot.pending[1].pub, priv = snapshot.pending[1].priv }
  local restored = wire.newContactMachine2{
    generateKeyPair = function() error("keygen niedozwolony") end,
    persist = function() return true end,
    setTimeoutFn = function() return 1 end,
    clearTimeoutFn = function() end,
    snapshot = snapshot,
  }
  assert(restored.pendingCount() == 0 and restored.state == "niesparowany",
    "snapshot z wieloma ofertami odrzucony atomowo")
  assert(not restored.session.active(), "odrzucony snapshot nie odtwarza sesji")
end

local function t_model_ui_own_offer_banners()
  local h = machineHarness(48)
  local c = { name = "Model", machine = h.machine, history = {} }
  h.machine.clickPair()
  local b = ui.renderBanner(c)
  assert(b and b.kind == "own-offer", "baner wlasnej oferty")
  assert(b.text == "Wysłana oferta parowania oczekuje na decyzję rozmówcy.",
    "tekst zwyklej oferty: " .. tostring(b and b.text))
  assert(b.action == "Anuluj ofertę", "CTA anulowania")
  assert(b.actionTooltip
      == "Anuluje wyłącznie lokalną oczekującą ofertę — bez wysyłania komendy",
    "tooltip anulowania zgodny z norma")
  h.machine.cancelPairOffer()
  h.machine.state = "sparowany"
  h.machine.clickPair()
  b = ui.renderBanner(c)
  assert(b and b.text
      == "Wysłana oferta ponownego parowania oczekuje na decyzję rozmówcy.",
    "osobny tekst ponownego parowania")
end

local function t_logic_rejects_second_and_cancels_without_transport()
  seedEntropy()
  local c = wiring.addContact("Testlogika", "testlogiki", "testlogice")
  assert(logic.doPairClick(c), "pierwsza oferta wyslana")
  local sent = #stub.state().sends
  local history = #c.history
  assert(logic.doPairClick(c) == nil, "drugi klik Sparuj nie wysyla oferty")
  assert(#stub.state().sends == sent, "drugi klik: zero komend")
  assert(c.machine.pendingCount() == 1, "drugi klik nie zastepuje oferty")
  assert(ui.status.text == "Nie wysłano: najpierw anuluj poprzednią ofertę parowania",
    "status drugiej oferty: " .. tostring(ui.status.text))
  assert(type(logic.doCancelPairOfferClick) == "function", "doCancelPairOfferClick istnieje")
  assert(logic.doCancelPairOfferClick(c) == true, "logika anulowania zwraca sukces")
  assert(#stub.state().sends == sent, "anulowanie: zero komend do gry")
  assert(#c.history == history, "anulowanie nie dopisuje historii")
  assert(c.machine.pendingCount() == 0, "logika anulowala oferte")
  assert(ui.status.text
      == "Anulowano własną ofertę parowania — nie wysłano żadnej komendy",
    "status anulowania zgodny z norma")
end

local function t_logic_persist_failure_has_no_transport()
  seedEntropy()
  local c = wiring.addContact("Testblad", "testbledu", "testbledowi")
  local h = machineHarness(49, function() return false end)
  c.machine = h.machine
  local sent = #stub.state().sends
  assert(logic.doPairClick(c) == nil, "blad persist przerywa oferte")
  assert(#stub.state().sends == sent, "blad persist: zero transportu")
  assert(ui.status.text
      == "Nie wysłano: nie udało się zapisać stanu sesji — spróbuj ponownie",
    "status bledu persist: " .. tostring(ui.status.text))
end

local function t_native_banner_click_cancels_without_transport()
  seedEntropy()
  local c = wiring.addContact("Testbaner", "testbanera", "testbanerowi")
  assert(logic.doPairClick(c), "oferta dla natywnego banera")
  if not host.isOpen() then stub.feedAlias("/arkszept") end
  ui.switchTo(c.name)
  host.repaint()
  local text = stub.echoesOf("arkszeptPanel/ban/text")
  assert(text[#text] == "Wysłana oferta parowania oczekuje na decyzję rozmówcy.",
    "natywny tekst banera: " .. tostring(text[#text]))
  local button = stub.state().widgets.byName["arkszeptPanel/ban/action"]
  assert(button and button.visible, "natywny przycisk Anuluj oferte")
  local labels = stub.echoesOf("arkszeptPanel/ban/action")
  assert(labels[#labels] == "Anuluj ofertę", "natywna etykieta przycisku")
  local sent = #stub.state().sends
  assert(stub.click("arkszeptPanel/ban/action"), "klik natywnego anulowania")
  assert(c.machine.pendingCount() == 0 and c.machine.state == "niesparowany",
    "natywny klik anulowal oferte")
  assert(#stub.state().sends == sent, "natywny klik nie wyslal komendy")
  assert(ui.status.text
      == "Anulowano własną ofertę parowania — nie wysłano żadnej komendy",
    "natywny klik ustawil status")
  host.repaint()
  local after = ui.renderBanner(c)
  assert(after and after.kind == "unpaired" and after.text == "Rozmowa niesparowana",
    "baner oferty zniknal; wpis historii pokazuje stan niesparowany")
end

local cases = {
  { "druga oferta przed skutkami", t_second_offer_rejected_before_side_effects },
  { "anulowanie i nowa oferta", t_cancel_allows_fresh_offer },
  { "anulowanie ponownego parowania", t_cancel_repair_keeps_paired_state },
  { "odmowa zapisu nowej oferty", t_new_offer_persist_false_rolls_back },
  { "wyjatek zapisu nowej oferty", t_new_offer_persist_exception_rolls_back },
  { "blad zapisu anulowania", t_cancel_persist_failure_rolls_back },
  { "atomowy snapshot", t_snapshot_with_many_offers_is_reset_atomically },
  { "model UI", t_model_ui_own_offer_banners },
  { "logika bez transportu", t_logic_rejects_second_and_cancels_without_transport },
  { "logika bledu zapisu", t_logic_persist_failure_has_no_transport },
  { "natywny baner", t_native_banner_click_cancels_without_transport },
}

return function()
  local failures = {}
  for _, case in ipairs(cases) do
    local ok, err = pcall(case[2])
    if not ok then
      failures[#failures + 1] = case[1] .. ": " .. tostring(err)
    end
  end
  assert(#failures == 0, table.concat(failures, "\n"))
end
