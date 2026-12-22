-- arkszept/gui_marker.lua — lokalny, synchroniczny predykat markera ramki.
-- Bez kryptografii: sprawdza wylacznie prefiks MARKER2 po obcjecciu bialych
-- znakow (dokladnie jak matchHeader2 w arkszept-js) i klase triggera.
-- Pelny werdykt (w tym rozroznienie wlasnego i obcego echa) liczy rdzen JS
-- w oknie; Lua decyduje tu tylko o natychmiastowym zjedzeniu linii, zeby
-- szyfrogram nigdy nie wyswietlil sie ani nie trafil do logu.
local M = {}

M.MARKER = "123ABD"

local GAG_LINE_KINDS = {
  incoming = true,
  echo = true,
  teleRemote = true,
  teleLocal = true,
}

function M.hasMarker(payload)
  if type(payload) ~= "string" then return false end
  local trimmed = string.gsub(payload, "^%s+", "")
  trimmed = string.gsub(trimmed, "%s+$", "")
  local upper = string.upper(trimmed)
  return string.sub(upper, 1, string.len(M.MARKER)) == M.MARKER
end

-- "gag": deleteLine od razu + przekazanie linii do mostka.
-- "keep": nie kasowac lokalnie, ale linia kandydata idzie do mostka.
function M.actionFor(handlerKind, payload)
  if handlerKind == "sendError" then return "gag" end
  if GAG_LINE_KINDS[handlerKind] == true then
    if M.hasMarker(payload) then return "gag" end
    return "keep"
  end
  return "keep"
end

return M
