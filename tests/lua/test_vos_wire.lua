-- FALA 1: wspolne z dg wektory VOICE i walidacja budzetu/kodekow wire.
package.path = "./src/?.lua;./src/?/init.lua;" .. package.path
_G.arkszept = _G.arkszept or {}
_G.arkszept.base32 = assert(loadfile("src/arkszept/base32.lua"))()
_G.arkszept.utf8 = assert(loadfile("src/arkszept/utf8.lua"))()
local wire = require "arkszept.wire"
local function eq(a,b,msg) assert(a==b,(msg or "rownosc")..": "..tostring(a).." ~= "..tostring(b)) end
local function bytes(a,b,msg)
  eq(#a,#b,(msg or "bajty").." dlugosc"); for i=1,#a do eq(a[i],b[i],(msg or "bajty").." @"..i) end
end
local function throws(fn)
  local ok = pcall(fn); assert(not ok, "oczekiwano odrzucenia")
end
local function utf8(s) local b={}; for i=1,#s do b[i]=s:byte(i) end; return b end
local function patterned(n,seed) local b={}; for i0=0,n-1 do b[i0+1]=(i0*31+seed*7)%256 end; return b end
local function readLines(path)
  local f=assert(io.open(path,"rb")); local s=f:read("*a"); f:close(); local t={}
  for line in string.gmatch(s,"[^\r\n]+") do t[#t+1]=line end; return t
end
local function unarmor(lines)
  local frags={}; local count=0
  for _,line in ipairs(lines) do
    local m=wire.matchHeader2(line); eq(m.kind,"ok")
    if count==0 then count=m.partCount end
    eq(m.partCount,count); frags[m.partIdx]=m.fragment
  end
  eq(#frags,count); return wire.base32Decode(table.concat(frags))
end

local cases={
  {6,6,2500,"Hej",3000}, {0,6,6000,"",2400}, {1,3,6000,"Grupa",1800},
  {2,2,20480,"",3328}, {2,1,10000,"A",1625},
}

return function()
  for _,c in ipairs(cases) do
    local codec,L,duration,caption,n=c[1],c[2],c[3],c[4],c[5]
    local cap=utf8(caption); local bits=patterned(n,codec+L)
    local inner=wire.buildVoiceInner(codec,duration,cap,bits,wire.voiceBudgetBytes(L))
    local decoded=unarmor(readLines(string.format("tests/vectors/vos_v18_%d-%d.armor",codec,L)))
    bytes(decoded,inner,"golden VOICE")
    local parsed=assert(wire.parseVoiceInner(decoded)); eq(parsed.codecId,codec)
    eq(parsed.durationMs,duration); bytes(parsed.caption,cap); bytes(parsed.bitstream,bits)
    print(string.format("PASS vos-wire/golden codec=%d tier=%d",codec,L))
  end
  eq(wire.voiceBudgetBytes(1),2305); eq(wire.voiceBudgetBytes(2),4640)
  eq(wire.voiceBudgetBytes(3),6975); eq(wire.voiceBudgetBytes(6),13980)
  for _,bad in ipairs({0,7,1.5}) do throws(function() wire.voiceBudgetBytes(bad) end) end
  print("PASS vos-wire/budget validation")
  eq(wire.VOICE_KNOWN_CODECS[3],true); eq(wire.VOICE_KNOWN_CODECS[4],nil); eq(wire.VOICE_KNOWN_CODECS[5],nil)
  throws(function() wire.buildVoiceInner(4,2000,{}, {1,2,3}) end)
  throws(function() wire.buildVoiceInner(5,2000,{}, {1,2,3}) end)
  local ok=wire.buildVoiceInner(6,2000,{65},{1,2,3}); local crafted={ok[1],4,ok[3],ok[4],ok[5],ok[6]}
  eq(wire.parseVoiceInner(crafted),nil); crafted[2]=5; eq(wire.parseVoiceInner(crafted),nil)
  print("PASS vos-wire/codec guards")
  local offer=wire.buildPairOfferFrame(patterned(32,0),0x3f); eq(offer[34],0x3f)
  throws(function() wire.buildPairOfferFrame(patterned(32,0),0x40) end)
  print("PASS vos-wire/caps parser 0x3f, odrzuca 0x40")
end
