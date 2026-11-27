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

return function()
  for _, t in ipairs(tests) do t.fn(); print("PASS webm/" .. t.name) end
  print("WEBM LOGIC OK: " .. #tests .. " grup")
end
