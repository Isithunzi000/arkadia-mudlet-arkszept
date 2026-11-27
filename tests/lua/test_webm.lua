-- FALA 1: czysty WebM/EBML/diet, port testow dg 4.0.15.
package.path = "./src/?.lua;./src/?/init.lua;" .. package.path
local okModule, webm = pcall(require, "arkszept.webm")
assert(okModule, "brak produkcyjnego modulu src/arkszept/webm.lua")
local tests = {}
local function test(name, fn) tests[#tests + 1] = { name = name, fn = fn } end
local function eq(a, b, msg) assert(a == b, (msg or "rownosc") .. ": " .. tostring(a) .. " ~= " .. tostring(b)) end
local function bytes(a, b, msg)
  eq(#a, #b, (msg or "bajty") .. " dlugosc")
  for i = 1, #a do eq(a[i], b[i], (msg or "bajty") .. " @" .. i) end
end
local function throws(fn, needle)
  local ok, err = pcall(fn); assert(not ok, "oczekiwano bledu: " .. needle)
  assert(string.find(tostring(err), needle, 1, true), tostring(err))
end
local function readBytes(path)
  local f = assert(io.open(path, "rb")); local s = f:read("*a"); f:close()
  local b = {}; for i = 1, #s do b[i] = s:byte(i) end; return b
end
local packets = { { 0x11, 0x22, 0x33 }, { 0x44, 0x55 }, { 0x66, 0x77, 0x88, 0x99 } }

local function getUpvalue(fn, name)
  local i = 1
  while true do
    local key, value = debug.getupvalue(fn, i)
    assert(key, "brak upvalue " .. name)
    if key == name then return value end
    i = i + 1
  end
end

local function strBytes(s)
  local out = {}
  for i = 1, #s do out[i] = string.byte(s, i) end
  return out
end

local function joinBytes(...)
  local out = {}
  for i = 1, select("#", ...) do
    local part = select(i, ...)
    for j = 1, #part do out[#out + 1] = part[j] end
  end
  return out
end

local ID = { Segment = 0x18538067, Tracks = 0x1654ae6b, TrackEntry = 0xae,
  CodecID = 0x86, TrackNumber = 0xd7, Cluster = 0x1f43b675,
  Timecode = 0xe7, SimpleBlock = 0xa3, TimecodeScale = 0x2ad7b1 }

local function idBytes(id)
  local out = {}
  while id > 0 do table.insert(out, 1, id % 256); id = math.floor(id / 256) end
  return out
end

local function element(id, payload)
  local out = idBytes(id)
  if #payload == 0 then out[#out + 1] = 0x80 else webm.writeVint(out, #payload) end
  return joinBytes(out, payload)
end

local function unknownSizeElement(id, payload)
  return joinBytes(idBytes(id), {0xff}, payload)
end

local function opusTracks()
  local fields = joinBytes(element(ID.CodecID, strBytes("A_OPUS")),
    element(ID.TrackNumber, {1}))
  return element(ID.Tracks, element(ID.TrackEntry, fields))
end

local function simpleBlock(trackNo, timestamp, flags, payload)
  local head = {0x80 + trackNo, math.floor(timestamp / 256) % 256,
    timestamp % 256, flags}
  return element(ID.SimpleBlock, joinBytes(head, payload or {}))
end

local function demuxSegment(content)
  return webm.demuxOpusWebM(element(ID.Segment, content))
end

test("writeVint: granice szerokosci 1..6", function()
  local edges = { {1,126},{2,127},{2,16382},{3,16383},{3,2097150},{4,2097151},
    {4,268435454},{5,268435455},{5,34359738366},{6,34359738367} }
  for _, e in ipairs(edges) do local out = {}; webm.writeVint(out, e[2]); eq(#out, e[1], "vint " .. e[2]) end
  local out = {}; webm.writeVint(out, 268435455); eq(out[1], 0x08)
  local v = out[1] % 8; for i = 2, 5 do v = v * 256 + out[i] end; eq(v, 268435455)
  out = {}; webm.writeVint(out, 1); bytes(out, { 0x81 })
  throws(function() webm.writeVint({}, 0) end, "rozmiar")
  throws(function() webm.writeVint({}, -5) end, "rozmiar")
end)

test("golden mux: bajty identyczne z dg 4.0.15", function()
  bytes(webm.muxOpusWebM(packets), readBytes("tests/vectors/webm_mux_golden.bin"), "WebM golden")
end)

test("mux/demux: pakiety, timestampy i pre-skip", function()
  local back = webm.demuxOpusWebM(webm.muxOpusWebM(packets))
  eq(#back.packets, 3); eq(back.preSkip, 312)
  for i = 1, 3 do bytes(back.packets[i], packets[i]); eq(back.timestampsMs[i], (i - 1) * 20) end
end)

test("mux: twarda granica timestampu int16", function()
  local tooLong, ok = {}, {}
  for i = 1, 1639 do tooLong[i] = { 0xaa } end
  for i = 1, 1638 do ok[i] = { 0xbb } end
  throws(function() webm.muxOpusWebM(tooLong) end, "32767")
  local encoded = webm.muxOpusWebM(ok); assert(#encoded > 0)
end)

test("diet: round-trip i dokladny narzut", function()
  local p = { {1,2,3}, {4}, {5,6,7,8,9,10,11,12,13,14,15,16} }
  local packed = webm.packOpusDiet(p); local out = webm.unpackOpusDiet(packed)
  assert(out); eq(#out.packets, 3); for i = 1, 3 do bytes(out.packets[i], p[i]) end
  bytes(webm.packOpusDiet({ {1,2},{3,4} }), {2,0,2,0,1,2,2,0,3,4})
  throws(function() webm.packOpusDiet({}) end, "1..65535")
  throws(function() webm.packOpusDiet({ {} }) end, "1..65535")
end)

test("diet: uszkodzone dane zwracaja nil bez wyjatku", function()
  eq(webm.unpackOpusDiet({}), nil); eq(webm.unpackOpusDiet({0,0}), nil)
  eq(webm.unpackOpusDiet({1,0,0,0}), nil); eq(webm.unpackOpusDiet({1,0,5,1,2}), nil)
  eq(webm.unpackOpusDiet({1,0,2,1,2,9}), nil); eq(webm.unpackOpusDiet({1,0}), nil)
  eq(webm.unpackOpusDiet({0 / 0, 0, 0, 0, 0}), nil, "diet: NaN count")
end)

test("webm -> demux -> diet -> unpack", function()
  local p = { {0xf1,2,3,4}, {0xf2,5}, {0xf3,6,7,8,9,10} }
  local d = webm.demuxOpusWebM(webm.muxOpusWebM(p))
  local out = webm.unpackOpusDiet(webm.packOpusDiet(d.packets)); assert(out)
  for i = 1, 3 do bytes(out.packets[i], p[i]) end
end)


test("pomocniki: puste granice, VINT 8 i float64", function()
  local append = getUpvalue(webm.muxOpusWebM, "append")
  eq(#append({}), 0, "append bez argumentow")
  eq(#append({}, {}), 0, "append pustej listy")
  local slice = getUpvalue(webm.demuxOpusWebM, "slice")
  eq(#slice({1}, 1, 1), 0, "pusty slice")
  local strEl = getUpvalue(webm.muxOpusWebM, "strEl")
  throws(function() strEl(ID.CodecID, "") end, "rozmiar")

  local out = {}
  webm.writeVint(out, 2 ^ 42 - 1)
  eq(#out, 7, "VINT szerokosci 7")
  out = {}
  webm.writeVint(out, 2 ^ 49 - 1)
  eq(#out, 8, "VINT szerokosci 8")
  local float64El = getUpvalue(webm.muxOpusWebM, "float64El")
  local float64Bytes = getUpvalue(float64El, "float64Bytes")
  bytes(float64Bytes(0), {0,0,0,0,0,0,0,0}, "float64 zero")
  local negative = float64Bytes(-1)
  assert(negative[1] >= 128, "float64 zachowuje znak")
  throws(function() float64Bytes(2 ^ -1074) end, "float64: zakres")
  assert(#webm.muxOpusWebM({}) > 0, "pusty strumien ma poprawny kontener")
end)

test("diet: granice walidacji i rzadkie listy", function()
  throws(function() webm.packOpusDiet(nil) end, "diet: packets musi miec")
  throws(function() webm.packOpusDiet({1}) end, "pakiet")
  local sparse = {1, 2, 3, 4}; sparse[1] = nil
  assert(#sparse == 4, "fixture rzadkiej listy ma dodatnia dlugosc")
  local ok = pcall(webm.packOpusDiet, sparse)
  assert(not ok, "rzadka lista nie przechodzi kontroli spojnosci")

  eq(webm.unpackOpusDiet(nil), nil, "diet: nietekstowa tablica")
  eq(webm.unpackOpusDiet({0,0,0,0,0}), nil, "diet: count zero")
  eq(webm.unpackOpusDiet({2,0,1,0,65}), nil, "diet: drugi pakiet urwany")
  eq(webm.unpackOpusDiet({1,0,0,0,9}), nil, "diet: pusty payload")
  eq(webm.unpackOpusDiet({1,0,1,0,65,66}), nil, "diet: dodatkowe bajty")
end)

test("EBML: granice ID, rozmiaru i nieznanego rozmiaru", function()
  local children = getUpvalue(webm.demuxOpusWebM, "children")
  local readIdBytes = getUpvalue(children, "readIdBytes")
  throws(function() readIdBytes({}, 0) end, "nieprawidlowe ID")
  local id, width = readIdBytes({0x20, 0, 0}, 0)
  eq(width, 3, "ID trzybajtowe"); eq(id, 0x200000, "wartosc ID")

  local readSize = getUpvalue(webm.demuxOpusWebM, "readSize")
  throws(function() readSize({}, 0) end, "nieprawidlowy rozmiar")
  local size, sw = readSize({0xff}, 0)
  eq(size, -1, "nieznany rozmiar"); eq(sw, 1, "szerokosc nieznanego rozmiaru")
  local unknownBuffer = unknownSizeElement(ID.Segment, {})
  local unknownChild = children(unknownBuffer, 0, #unknownBuffer)()
  eq(unknownChild["end"], #unknownBuffer, "nieznany rozmiar konczy sie na buforze")

  local out = webm.demuxOpusWebM(unknownSizeElement(ID.Segment,
    joinBytes(opusTracks(), element(ID.Cluster, {}))))
  eq(#out.packets, 0, "Segment o nieznanym rozmiarze")
end)

test("demux: puste i niezgodne elementy", function()
  throws(function() webm.demuxOpusWebM({}) end, "brak Segment")
  throws(function() demuxSegment({}) end, "brak toru")
  throws(function() demuxSegment(element(ID.Tracks, {})) end, "brak toru")
  local notEntry = element(ID.Tracks, element(ID.TimecodeScale, {1}))
  throws(function() demuxSegment(notEntry) end, "brak toru")
  local emptyEntry = element(ID.Tracks, element(ID.TrackEntry, {}))
  throws(function() demuxSegment(emptyEntry) end, "brak toru")
  local emptyCodec = element(ID.Tracks, element(ID.TrackEntry,
    element(ID.CodecID, {})))
  throws(function() demuxSegment(emptyCodec) end, "brak toru")

  local emptyCluster = demuxSegment(joinBytes(opusTracks(), element(ID.Cluster, {})))
  eq(#emptyCluster.packets, 0, "pusty Cluster")
  local emptyTimecode = demuxSegment(joinBytes(opusTracks(),
    element(ID.Cluster, element(ID.Timecode, {}))))
  eq(#emptyTimecode.packets, 0, "pusty Timecode")
  local nonzeroTimecode = demuxSegment(joinBytes(opusTracks(),
    element(ID.Cluster, joinBytes(element(ID.Timecode, {1}), simpleBlock(1, 0, 0, {9})))))
  eq(nonzeroTimecode.timestampsMs[1], 1, "niezerowy Timecode")
  local otherChild = demuxSegment(joinBytes(opusTracks(),
    element(ID.Cluster, element(ID.TimecodeScale, {1}))))
  eq(#otherChild.packets, 0, "obcy element Cluster")
  local otherTrack = demuxSegment(joinBytes(opusTracks(),
    element(ID.Cluster, simpleBlock(2, 0, 0, {9}))))
  eq(#otherTrack.packets, 0, "SimpleBlock innego toru")
end)

test("demux: pusty payload, ujemny timestamp i lacing", function()
  local emptyPayload = demuxSegment(joinBytes(opusTracks(),
    element(ID.Cluster, simpleBlock(1, 0, 0, {}))))
  eq(#emptyPayload.packets, 1, "pusty payload jest zachowany")
  eq(#emptyPayload.packets[1], 0, "zero bajtow payloadu")

  local negative = demuxSegment(joinBytes(opusTracks(),
    element(ID.Cluster, simpleBlock(1, 32768, 0, {9}))))
  eq(negative.timestampsMs[1], -32768, "timestamp ze znakiem")
  throws(function()
    demuxSegment(joinBytes(opusTracks(),
      element(ID.Cluster, simpleBlock(1, 0, 2, {9}))))
  end, "lace")
end)

return function()
  for _, t in ipairs(tests) do t.fn(); print("PASS webm/" .. t.name) end
  print("WEBM LOGIC OK: " .. #tests .. " grup")
end
