-- Reads the first rows of a PNG into a picture for the window. Aseprite could open the file itself, but whatever a script
-- opens lands in the person's list of recent files, and a shelf of thirty sprites would push everything else out of it.
--
-- picture(data, w, h, frames, shrink, pause) gives the sheet's first row as an Image: so many frames of w × h beside each
-- other, each made smaller by a whole number (1: as it is), the colours of every shrink × shrink pixels mixed to one. It
-- reads a stranger's file: whatever is wrong with it is an error, which the caller catches. `pause` is called after every
-- row, so that a large sheet does not hold up the window.

local LENGTH = { [0] = 3, 4, 5, 6, 7, 8, 9, 10, 11, 13, 15, 17, 19, 23, 27, 31, 35, 43, 51, 59, 67, 83, 99, 115, 131, 163, 195, 227, 258 }
local LENGTH_BITS = { [0] = 0, 0, 0, 0, 0, 0, 0, 0, 1, 1, 1, 1, 2, 2, 2, 2, 3, 3, 3, 3, 4, 4, 4, 4, 5, 5, 5, 5, 0 }
local BACK = { [0] = 1, 2, 3, 4, 5, 7, 9, 13, 17, 25, 33, 49, 65, 97, 129, 193, 257, 385, 513, 769, 1025, 1537, 2049, 3073, 4097, 6145, 8193, 12289, 16385, 24577 }
local BACK_BITS = { [0] = 0, 0, 0, 0, 1, 1, 2, 2, 3, 3, 4, 4, 5, 5, 6, 6, 7, 7, 8, 8, 9, 9, 10, 10, 11, 11, 12, 12, 13, 13 }
local ORDER = { 16, 17, 18, 0, 8, 7, 9, 6, 10, 5, 11, 4, 12, 3, 13, 2, 14, 1, 15 }

-- codes turns the lengths of a Huffman code into a table: the next bits → symbol * 16 + how many bits it took.
local function codes(lengths, from, count)
  local many, next, most = {}, {}, 0
  for l = 0, 15 do many[l] = 0 end
  for i = from, from + count - 1 do
    local l = lengths[i]
    many[l] = many[l] + 1
    if l > most then most = l end
  end
  many[0] = 0
  local code = 0
  for l = 1, 15 do
    code = (code + many[l - 1]) << 1
    next[l] = code
  end
  local t, size = {}, 1 << most
  for i = 0, count - 1 do
    local l = lengths[from + i]
    if l > 0 then
      local c, r = next[l], 0
      next[l] = c + 1
      for _ = 1, l do r, c = r << 1 | c & 1, c >> 1 end
      for k = r, size - 1, 1 << l do t[k] = i << 4 | l end
    end
  end
  return t, size - 1
end

-- inflate unpacks a zlib stream and hands out every byte; put returns true when it has enough.
local function inflate(data, put)
  local at, buf, left = 3, 0, 0 -- (the first two bytes are zlib's own)
  data = data .. ("\0"):rep(16)
  local function need(n)
    if left < n then
      if at + 3 > #data then error("cut off") end
      buf, at, left = buf | string.unpack("<I4", data, at) << left, at + 4, left + 32
    end
  end
  local function bits(n)
    if n == 0 then return 0 end
    need(n)
    local v = buf & (1 << n) - 1
    buf, left = buf >> n, left - n
    return v
  end
  local function symbol(t, mask)
    need(15)
    local e = t[buf & mask]
    buf, left = buf >> (e & 15), left - (e & 15)
    return e >> 4
  end

  local seen, n = {}, 0 -- the last 32 kB, which later bytes may repeat
  local last
  repeat
    last = bits(1)
    local kind = bits(2)
    if kind == 0 then
      bits(left & 7)
      local count = bits(16)
      bits(16)
      for _ = 1, count do
        local b = bits(8)
        seen[n & 32767], n = b, n + 1
        if put(b) then return end
      end
    elseif kind == 3 then
      error("no such block")
    else
      local lengths, lits, backs = {}, 288, 30
      if kind == 1 then
        for i = 0, 287 do lengths[i] = i < 144 and 8 or i < 256 and 9 or i < 280 and 7 or 8 end
        for i = 288, 317 do lengths[i] = 5 end
      else
        lits, backs = bits(5) + 257, bits(5) + 1
        local few, count = {}, bits(4) + 4
        for i = 0, 18 do few[i] = 0 end
        for i = 1, count do few[ORDER[i]] = bits(3) end
        local t, mask = codes(few, 0, 19)
        local i = 0
        while i < lits + backs do
          local s = symbol(t, mask)
          local again, l = 1, s
          if s == 16 then again, l = 3 + bits(2), lengths[i - 1]
          elseif s == 17 then again, l = 3 + bits(3), 0
          elseif s == 18 then again, l = 11 + bits(7), 0 end
          for _ = 1, again do lengths[i], i = l, i + 1 end
        end
      end
      local lit, litMask = codes(lengths, 0, lits)
      local back, backMask = codes(lengths, lits, backs)
      while true do
        local s = symbol(lit, litMask)
        if s < 256 then
          seen[n & 32767], n = s, n + 1
          if put(s) then return end
        elseif s == 256 then
          break
        else
          local length = LENGTH[s - 257] + bits(LENGTH_BITS[s - 257])
          s = symbol(back, backMask)
          local from = n - BACK[s] - bits(BACK_BITS[s])
          for i = from, from + length - 1 do
            local b = seen[i & 32767]
            seen[n & 32767], n = b, n + 1
            if put(b) then return end
          end
        end
      end
    end
  until last == 1
  error("too short")
end

return function(data, cellW, cellH, frames, shrink, pause)
  local width, rows = cellW * frames, cellH
  assert(data:sub(1, 8) == "\137PNG\r\n\26\n", "no PNG")
  local w, h, depth, kind, _, _, laced = string.unpack(">I4I4BBBBB", data, 17)
  assert(laced == 0 and w >= 1 and h >= rows and w >= width and w <= 1 << 16, "another kind of PNG")
  local channels = ({ [0] = 1, [2] = 3, [3] = 1, [4] = 2, [6] = 4 })[kind]
  assert(channels and (depth == 8 or kind == 3 and depth < 8), "another kind of PNG")

  local packed, palette, clear = {}, "", ""
  local from = 9
  while from + 8 <= #data do
    local size, name = string.unpack(">I4c4", data, from)
    local body = data:sub(from + 8, from + 7 + size)
    if name == "IDAT" then packed[#packed + 1] = body
    elseif name == "PLTE" then palette = body
    elseif name == "tRNS" then clear = body end
    from = from + 12 + size
  end

  -- the four values of a pixel of a row
  local red, green, blue, alpha = {}, {}, {}, {}
  for i = 0, #palette // 3 - 1 do
    red[i], green[i], blue[i] = palette:byte(i * 3 + 1, i * 3 + 3)
    alpha[i] = clear:byte(i + 1) or 255
  end
  local per, mask = 8 // depth, (1 << depth) - 1
  local function pixel(row, x)
    if kind == 3 then
      local c = row[x // per + 1] >> (per - 1 - x % per) * depth & mask
      return red[c], green[c], blue[c], alpha[c]
    end
    local i = x * channels + 1
    if kind == 6 then return row[i], row[i + 1], row[i + 2], row[i + 3] end
    if kind == 2 then return row[i], row[i + 1], row[i + 2], 255 end
    return row[i], row[i], row[i], kind == 4 and row[i + 1] or 255
  end

  local char = string.char
  local smallW, smallH = (cellW + shrink - 1) // shrink, (cellH + shrink - 1) // shrink
  local r, g, b, a, n = {}, {}, {}, {}, {} -- the sums of the row of small pixels that is being mixed
  for i = 0, smallW * frames - 1 do r[i], g[i], b[i], a[i], n[i] = 0, 0, 0, 0, 0 end
  local function mix(row, last)
    for x = 0, width - 1 do
      local i = x // cellW * smallW + x % cellW // shrink
      local pr, pg, pb, pa = pixel(row, x)
      r[i], g[i], b[i], a[i], n[i] = r[i] + pr * pa, g[i] + pg * pa, b[i] + pb * pa, a[i] + pa, n[i] + 1
    end
    if not last then return nil end
    local out = {}
    for i = 0, smallW * frames - 1 do
      local sum = a[i]
      out[i + 1] = sum == 0 and "\0\0\0\0" or char(r[i] // sum, g[i] // sum, b[i] // sum, sum // n[i])
      r[i], g[i], b[i], a[i], n[i] = 0, 0, 0, 0, 0
    end
    return table.concat(out)
  end

  local stride, step = (w * channels * depth + 7) // 8, math.max(1, channels * depth // 8)
  local above, row, at = {}, {}, 0
  for i = 1 - step, stride do above[i], row[i] = 0, 0 end
  local done, y = {}, 0
  inflate(table.concat(packed), function(byte)
    row[at], at = byte, at + 1
    if at <= stride then return false end
    -- a row is there: undo its filter (its first byte says which)
    at = 0
    local filter = row[0]
    for i = 1 - step, 0 do row[i] = 0 end
    if filter == 1 then
      for i = 1, stride do row[i] = row[i] + row[i - step] & 255 end
    elseif filter == 2 then
      for i = 1, stride do row[i] = row[i] + above[i] & 255 end
    elseif filter == 3 then
      for i = 1, stride do row[i] = row[i] + (row[i - step] + above[i] >> 1) & 255 end
    elseif filter == 4 then
      for i = 1, stride do
        local left, up, corner = row[i - step], above[i], above[i - step]
        local p, q, o = math.abs(up - corner), math.abs(left - corner), math.abs(left + up - 2 * corner)
        row[i] = row[i] + (p <= q and p <= o and left or q <= o and up or corner) & 255
      end
    end
    y = y + 1
    done[#done + 1] = mix(row, y % shrink == 0 or y == rows)
    above, row = row, above
    for i = 1 - step, 0 do above[i] = 0 end
    if pause then pause() end
    return y == rows
  end)

  local image = Image(smallW * frames, smallH, ColorMode.RGB)
  image.bytes = table.concat(done)
  return image
end
