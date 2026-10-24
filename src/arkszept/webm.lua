-- arkszept/webm.lua — minimalny WebM/Opus i diet, port dg 4.0.15 webm.js.
-- Czysta logika, bajty jako tablice Lua 1-based. Bez IO i kodekow.
local floor = math.floor
local M = {}

local function append(out, ...)
  for _, a in ipairs({...}) do for i = 1, #a do out[#out + 1] = a[i] end end
  return out
end
local function slice(a, from0, to0)
  local out = {}; for i0 = from0, to0 - 1 do out[#out + 1] = a[i0 + 1] end; return out
end

local function vintSize(n)
  for w = 1, 7 do if n < 2 ^ (7 * w) - 1 then return w end end
  return 8
end

function M.writeVint(out, n)
  if n <= 0 then error("writeVint: rozmiar musi być > 0", 2) end
  local w = vintSize(n)
  local v = 2 ^ (7 * w) + n
  for i = w - 1, 0, -1 do out[#out + 1] = floor(v / 2 ^ (8 * i)) % 256 end
end

local function writeId(out, id)
  local bytes, v = {}, id
  while v > 0 do table.insert(bytes, 1, v % 256); v = floor(v / 256) end
  append(out, bytes)
end

local function el(id, payload)
  local out = {}; writeId(out, id); M.writeVint(out, #payload); append(out, payload); return out
end

local function uintEl(id, value, width)
  local bytes, x = {}, value
  while x > 0 do table.insert(bytes, 1, x % 256); x = floor(x / 256) end
  while #bytes < (width or 0) do table.insert(bytes, 1, 0) end
  return el(id, bytes)
end

local function strEl(id, s)
  local bytes = {}; for i = 1, #s do bytes[i] = s:byte(i) end; return el(id, bytes)
end

local function float64Bytes(v)
  if v == 0 then return {0,0,0,0,0,0,0,0} end
  local sign = 0
  if v < 0 then sign = 128; v = -v end
  local m, e = math.frexp(v)
  local exponent = e + 1022
  assert(exponent > 0 and exponent < 2047, "float64: zakres")
  local fraction = floor((m * 2 - 1) * 2 ^ 52 + 0.5)
  local out = { sign + floor(exponent / 16),
    (exponent % 16) * 16 + floor(fraction / 2 ^ 48) % 16 }
  for shift = 40, 0, -8 do out[#out + 1] = floor(fraction / 2 ^ shift) % 256 end
  return out
end

local function float64El(id, v) return el(id, float64Bytes(v)) end
local function subEl(id, bytes) return el(id, bytes) end

local ID = {
  EBML=0x1a45dfa3, EBMLVersion=0x4286, EBMLReadVersion=0x42f7,
  EBMLMaxIDLength=0x42f2, EBMLMaxSizeLength=0x42f3, DocType=0x4282,
  DocTypeVersion=0x4287, DocTypeReadVersion=0x4285,
  Segment=0x18538067, Info=0x1549a966, TimecodeScale=0x2ad7b1,
  MuxingApp=0x4d80, WritingApp=0x5741, Duration=0x4489,
  Tracks=0x1654ae6b, TrackEntry=0xae, TrackNumber=0xd7,
  TrackUID=0x73c5, TrackType=0x83, FlagEnabled=0xb9,
  FlagDefault=0x88, CodecID=0x86, CodecPrivate=0x63a2,
  CodecDelay=0x56aa, SeekPreRoll=0x56bb, Audio=0xe1,
  SamplingFrequency=0xb5, Channels=0x9f,
  Cluster=0x1f43b675, Timecode=0xe7, SimpleBlock=0xa3,
}
local PRE_SKIP = 312
local CODEC_DELAY_NS = 6500000
local SEEK_PRE_ROLL_NS = 80000000

local function opusHead()
  return { 0x4f,0x70,0x75,0x73,0x48,0x65,0x61,0x64,
    1,1, PRE_SKIP % 256,floor(PRE_SKIP/256),
    0x80,0xbb,0x00,0x00, 0,0, 0 }
end

function M.muxOpusWebM(packets)
  local ebmlHead = el(ID.EBML, append({},
    uintEl(ID.EBMLVersion,1), uintEl(ID.EBMLReadVersion,1),
    uintEl(ID.EBMLMaxIDLength,4), uintEl(ID.EBMLMaxSizeLength,8),
    strEl(ID.DocType,"webm"), uintEl(ID.DocTypeVersion,4), uintEl(ID.DocTypeReadVersion,2)))
  local durationMs = #packets * 20
  if durationMs > 32767 then
    error("muxOpusWebM: strumien ponad 32767 ms - podziel na segmenty", 2)
  end
  local info = el(ID.Info, append({}, uintEl(ID.TimecodeScale,1000000),
    strEl(ID.MuxingApp,"arkszept-vos"), strEl(ID.WritingApp,"arkszept-vos"),
    float64El(ID.Duration,durationMs)))
  local audio = el(ID.Audio, append({}, float64El(ID.SamplingFrequency,48000), uintEl(ID.Channels,1)))
  local trackEntry = el(ID.TrackEntry, append({},
    uintEl(ID.TrackNumber,1), uintEl(ID.TrackUID,1), uintEl(ID.TrackType,2),
    uintEl(ID.FlagEnabled,1), uintEl(ID.FlagDefault,1), strEl(ID.CodecID,"A_OPUS"),
    uintEl(ID.CodecDelay,CODEC_DELAY_NS), uintEl(ID.SeekPreRoll,SEEK_PRE_ROLL_NS),
    subEl(ID.CodecPrivate,opusHead()), audio))
  local tracks = el(ID.Tracks, trackEntry)
  local blocks = {}
  for i, p in ipairs(packets) do
    local ts = (i - 1) * 20
    local block = { 0x81, floor(ts / 256) % 256, ts % 256, 0x80 }
    append(block, p); append(blocks, el(ID.SimpleBlock, block))
  end
  local cluster = el(ID.Cluster, append({}, uintEl(ID.Timecode,0,1), blocks))
  local segment = el(ID.Segment, append({}, info, tracks, cluster))
  return append({}, ebmlHead, segment)
end

local function readIdBytes(buf, off)
  local b0 = buf[off + 1]
  local w
  if b0 and b0 >= 0x80 then w = 1 elseif b0 and b0 >= 0x40 then w = 2
  elseif b0 and b0 >= 0x20 then w = 3 elseif b0 and b0 >= 0x10 then w = 4
  else error("WebM: nieprawidlowe ID elementu", 3) end
  local id = 0; for i = 0, w - 1 do id = id * 256 + buf[off + i + 1] end
  return id, w
end

local function readSize(buf, off)
  local b0 = buf[off + 1]
  local w, mask = 1, 0x80
  while w <= 8 and (not b0 or floor(b0 / mask) % 2 == 0) do
    w = w + 1; mask = floor(mask / 2)
  end
  if w > 8 then error("WebM: nieprawidlowy rozmiar vint", 3) end
  local v = b0 % mask
  for i = 1, w - 1 do v = v * 256 + buf[off + i + 1] end
  local unknown = v == 2 ^ (7 * w) - 1
  return unknown and -1 or v, w
end

local function children(buf, start0, end0)
  local off = start0
  return function()
    if off >= end0 then return nil end
    local id, iw = readIdBytes(buf, off)
    local size, sw = readSize(buf, off + iw)
    local dataStart = off + iw + sw
    local dataEnd = size < 0 and end0 or dataStart + size
    local current = { id = id, start = dataStart, ["end"] = dataEnd }
    off = dataEnd
    return current
  end
end

function M.packOpusDiet(packets)
  if type(packets) ~= "table" or #packets < 1 or #packets > 0xffff then
    error("diet: packets musi miec 1..65535 elementow", 2)
  end
  local total = 2 + #packets * 2
  for _, p in ipairs(packets) do
    if type(p) ~= "table" or #p < 1 or #p > 0xffff then
      error("diet: pakiet musi miec 1..65535 bajtow", 2)
    end
    total = total + #p
  end
  local out = { #packets % 256, floor(#packets / 256) }
  for _, p in ipairs(packets) do
    out[#out + 1] = #p % 256; out[#out + 1] = floor(#p / 256); append(out, p)
  end
  assert(#out == total)
  return out
end

function M.unpackOpusDiet(buf)
  if type(buf) ~= "table" or #buf < 5 then return nil end
  local count = buf[1] + buf[2] * 256
  if count < 1 then return nil end
  local packets, off = {}, 2
  for _ = 1, count do
    if off + 2 > #buf then return nil end
    local len = buf[off + 1] + buf[off + 2] * 256
    off = off + 2
    if len < 1 or off + len > #buf then return nil end
    packets[#packets + 1] = slice(buf, off, off + len)
    off = off + len
  end
  if off ~= #buf then return nil end
  return { packets = packets }
end

function M.demuxOpusWebM(buf)
  local segStart, segEnd = -1, -1
  for c in children(buf, 0, #buf) do
    if c.id == ID.Segment then segStart, segEnd = c.start, c["end"]; break end
  end
  if segStart < 0 then error("WebM: brak Segment", 2) end
  local trackNo, preSkip = -1, PRE_SKIP
  local packets, timestampsMs = {}, {}
  for c in children(buf, segStart, segEnd) do
    if c.id == ID.Tracks then
      for t in children(buf, c.start, c["end"]) do
        if t.id == ID.TrackEntry then
          local codec, tn, ps = "", -1, PRE_SKIP
          for f in children(buf, t.start, t["end"]) do
            if f.id == ID.CodecID then
              local chars = {}; for i = f.start, f["end"] - 1 do chars[#chars + 1] = string.char(buf[i + 1]) end
              codec = table.concat(chars)
            elseif f.id == ID.TrackNumber then tn = buf[f["end"]]
            elseif f.id == ID.CodecPrivate and f["end"] - f.start >= 12 then
              ps = buf[f.start + 11] + buf[f.start + 12] * 256
            end
          end
          if codec == "A_OPUS" then trackNo, preSkip = tn, ps end
        end
      end
    end
  end
  if trackNo < 0 then error("WebM: brak toru A_OPUS", 2) end
  for c in children(buf, segStart, segEnd) do
    if c.id == ID.Cluster then
      local clusterTime = 0
      for b in children(buf, c.start, c["end"]) do
        if b.id == ID.Timecode then
          clusterTime = 0
          for i = b.start, b["end"] - 1 do clusterTime = clusterTime * 256 + buf[i + 1] end
        elseif b.id == ID.SimpleBlock then
          local tn, tw = readSize(buf, b.start)
          if tn == trackNo then
            local ts = buf[b.start + tw + 1] * 256 + buf[b.start + tw + 2]
            if ts >= 32768 then ts = ts - 65536 end
            local flags = buf[b.start + tw + 3]
            if floor(flags / 2) % 4 ~= 0 then error("WebM: lace'owanie nieobsługiwane", 2) end
            packets[#packets + 1] = slice(buf, b.start + tw + 3, b["end"])
            timestampsMs[#timestampsMs + 1] = clusterTime + ts
          end
        end
      end
    end
  end
  return { packets = packets, timestampsMs = timestampsMs, preSkip = preSkip }
end

return M
