package.path = "./src/?.lua;./src/?/init.lua;" .. package.path
local okModule, gm = pcall(require, "arkszept.gui_marker")
assert(okModule, "brak produkcyjnego modulu src/arkszept/gui_marker.lua")

return function()
  assert(gm.MARKER == "123ABD")
  assert(gm.hasMarker("123ABDABC") == true)
  assert(gm.hasMarker("  123abdxyz  ") == true, "trim i wielkosc liter jak matchHeader2")
  assert(gm.hasMarker("\t\n123ABD\r") == true)
  assert(gm.hasMarker("x123ABD") == false)
  assert(gm.hasMarker("zwykla wiadomosc") == false)
  assert(gm.hasMarker("") == false)
  assert(gm.hasMarker(nil) == false)
  assert(gm.hasMarker(123) == false)

  assert(gm.actionFor("sendError", "Slucham?") == "gag")
  for _, kind in ipairs({ "incoming", "echo", "teleRemote", "teleLocal" }) do
    assert(gm.actionFor(kind, " 123abdz") == "gag", kind .. " z markerem gaguje")
    assert(gm.actionFor(kind, "czysty tekst") == "keep", kind .. " bez markera zostaje")
    assert(gm.actionFor(kind, nil) == "keep")
  end
  assert(gm.actionFor("nieznany", "123ABD") == "keep")
  assert(gm.actionFor(nil, "123ABD") == "keep")
  print("GUI_MARKER OK")
end
