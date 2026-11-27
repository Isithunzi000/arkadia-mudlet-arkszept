-- Granice publicznych timerow: brak API, zastepczy identyfikator i czyszczenie.

local function loadTimers()
  return assert(loadfile("src/arkszept/timers.lua"))()
end

local function withGlobals(tempTimerFn, killTimerFn, fn)
  local originalTempTimer, originalKillTimer = _G.tempTimer, _G.killTimer
  _G.tempTimer, _G.killTimer = tempTimerFn, killTimerFn
  local ok, err = pcall(fn)
  _G.tempTimer, _G.killTimer = originalTempTimer, originalKillTimer
  assert(ok, err)
end

local function t_missing_mudlet_api()
  local timers = loadTimers()
  withGlobals(nil, nil, function()
    assert(timers.after("missing-after", 10, function() end) == nil,
      "after bez tempTimer zwraca nil")
    assert(timers.every("missing-every", 1, function() end) == nil,
      "every bez tempTimer zwraca nil")
    assert(timers.pending("missing-after") == false,
      "nieutworzony timer nie jest oczekujacy")
    timers.cancelAll()
  end)
end

local function t_fallback_handle_and_cancel_all()
  local timers = loadTimers()
  local calls, killed = {}, {}
  local callback = function() end
  withGlobals(function(delay, fn, repeating)
    calls[#calls + 1] = { delay = delay, fn = fn, repeating = repeating }
    return nil
  end, function(id)
    killed[#killed + 1] = id
  end, function()
    assert(timers.after("once", 250, callback) == "once",
      "after zwraca klucz takze przy zastepczym identyfikatorze")
    assert(timers.every("cycle", 2, callback) == "cycle",
      "every zwraca klucz takze przy zastepczym identyfikatorze")
    assert(timers.pending("once") and timers.pending("cycle"),
      "oba timery sa oczekujace")
    assert(#calls == 2 and calls[1].delay == 0.25 and calls[1].fn == callback,
      "after przelicza ms i przekazuje callback")
    assert(calls[2].delay == 2 and calls[2].repeating == true,
      "every zachowuje sekundy i tryb cykliczny")
    timers.cancelAll()
    assert(not timers.pending("once") and not timers.pending("cycle"),
      "cancelAll czysci wszystkie klucze")
    assert(#killed == 2 and killed[1] == true and killed[2] == true,
      "cancelAll zamyka zastepcze identyfikatory")
  end)
end

return function()
  t_missing_mudlet_api()
  t_fallback_handle_and_cancel_all()
  print("TIMERS OK: 2 grupy")
end
