-- Talks to pixelart.studio, and is the only file of the plugin that starts a program or reads a file.
--
-- Aseprite has no way to load an address (its WebSocket knows no https), so the curl that every system brings does it.
-- Three things decide how:
--   * Aseprite asks the person before a script starts a program, reads a file or removes one, for each FILE OF LUA it
--     happens in. All of it is in here, so that one "full trust" is enough.
--   * The command is always the same words, few enough to be read in Aseprite's question. Addresses, names and the key
--     go to curl through its standard input, never through a shell and never where another program could read them.
--   * On Linux and macOS curl works in the background, and tick() looks how far it is. On Windows every program that is
--     started flashes a black window, so there a whole list goes to one curl, and it is waited for.

local VERSION = "2.0.0"
local WINDOWS = app.fs.pathSeparator == "\\"

local COMMAND = WINDOWS and 'cd /d "%TMP%" && "%SystemRoot%\\System32\\curl.exe" -q -K - >pixelart-studio-said 2>nul'

local PATIENCE = 75 -- seconds without any sign of life; one transfer gets 60

local M = { windows = WINDOWS }

local plugin, server, folder, there
local line, now, runs = {}, nil, 0

-- setup says where the server is and which folder is ours. Files are named from that folder on: curl on Windows gets
-- them relative to the temporary folder, because it does not understand every letter a user's name may have.
function M.setup(path, address)
  plugin = path
  server = address:gsub("/+$", "")
  -- (the key goes nowhere unencrypted, except to a server on this computer)
  if not server:match("^https://[%w%.%-]+$") and not server:match("^https://[%w%.%-]+:%d+$")
    and not server:match("^http://127%.0%.0%.1:%d+$") then
    server = "https://pixelart.studio"
  end
  folder = WINDOWS and app.fs.joinPath(app.fs.tempPath, "pixelart-studio") or app.fs.joinPath(plugin, "kept")
  there = WINDOWS and "pixelart-studio/" or folder .. "/"
  M.forget()
end

local function place(file) return app.fs.joinPath(folder, file) end

-- safe makes a word that may be a file's name anywhere out of whatever the server says.
function M.safe(word)
  return (tostring(word):sub(1, 60):gsub("[^%w%-_]", function(c) return ("~%02x"):format(c:byte()) end))
end

-- part makes a piece of an address.
function M.part(word)
  return (tostring(word):gsub("[^%w%-_%.~]", function(c) return ("%%%02X"):format(c:byte()) end))
end

-- here is an address on our server: what the server names may be whole or begin with a slash, and whatever leads
-- elsewhere is nil, so that the key never goes there.
function M.here(address)
  address = tostring(address)
  if address:sub(1, #server + 1) == server .. "/" then address = address:sub(#server + 1) end
  if address:sub(1, 1) == "/" and address:sub(2, 2) ~= "/" and not address:find("[^%w%-_%.~/%%%?=&:,+]") then return address end
end

-- browse opens an address of our server in the browser. (Aseprite hands it to a shell on Linux and macOS: here() has let
-- nothing through that means something there.)
function M.browse(address)
  address = M.here(address)
  if address then app.command.Launch{ type = "url", path = server .. address } end
  return address ~= nil
end

-- quoted is a value in curl's list of options.
local function quoted(s)
  return '"' .. tostring(s):gsub("%c", ""):gsub('[\\"]', "\\%0") .. '"'
end

-- reader opens a file to be read. When the person answers Aseprite's question with no, that is an error, and it would
-- come again with the next look: what is under way ends instead.
local denied = false
local function reader(path)
  local ok, f = pcall(function()
    local f = io.open(path, "rb") -- (Aseprite wants to see this file of Lua as the caller, so no tail call)
    return f
  end)
  denied = denied or not ok
  return ok and f or nil
end

function M.read(file)
  local f = reader(place(file))
  if not f then return nil end
  local all = f:read("a")
  f:close()
  return all
end

-- answer is what the server said, as a table (nil when it is none).
function M.answer(file)
  -- (what json.decode gives only looks like a table: pairs() knows its objects and ipairs() its lists)
  local function copy(v)
    if type(v) ~= "userdata" then return v end
    local t = {}
    for k, x in pairs(v) do t[k] = copy(x) end
    for i, x in ipairs(v) do t[i] = copy(x) end
    return t
  end
  local ok, said = pcall(function() return copy(json.decode(M.read(file) or "")) end)
  return ok and type(said) == "table" and said or nil
end

-- whole says whether a file is here to its last byte: an .aseprite names its size at the beginning, a PNG has an end.
function M.whole(file)
  local path = place(file)
  if not app.fs.isFile(path) then return false end
  local f = reader(path)
  if not f then return false end
  local head, size = f:read(8) or "", f:seek("end")
  local tail = size >= 20 and f:seek("set", size - 8) and f:read(4) or ""
  f:close()
  if #head < 8 then return false end
  if head == "\137PNG\r\n\26\n" then return tail == "IEND" end
  local says, magic = string.unpack("<I4I2", head)
  return magic == 0xA5E0 and says == size
end

-- drop removes a file of ours, and its folder when nothing else is in it. Whoever said no once is not asked again.
local mayDrop = true
function M.drop(file)
  mayDrop = mayDrop and pcall(function()
    local path = place(file)
    if app.fs.isFile(path) then os.remove(path) end
    if #app.fs.listFiles(app.fs.filePath(path)) == 0 then app.fs.removeDirectory(app.fs.filePath(path)) end
  end)
end

-- tidy removes the pictures of a folder that are of no use any more.
function M.tidy(within, needed)
  for _, name in ipairs(app.fs.listFiles(place(within))) do
    if name:match("%.png$") and not needed[within .. "/" .. name] then M.drop(within .. "/" .. name) end
  end
end

-- open opens a file of ours as a sprite of nobody's: a copy, so that Ctrl+S asks where it shall go. The file and its
-- folder are gone afterwards. Aseprite lists whatever a script opens among the recent files, and what it still finds
-- there at its next start would be ours, with the person's work saved into a folder nobody looks in.
function M.open(file, name)
  local ok, sprite = pcall(function()
    local ours = app.open(place(file))
    local copy = Sprite(ours)
    copy.filename = name -- (before the other one closes: the status bar looks then)
    ours:close()
    return copy
  end)
  M.drop(file)
  return ok and sprite or nil
end

local function start(run)
  runs = runs + 1
  run.id = ("%x-%d"):format(os.time(), runs)
  -- (an earlier curl may still be writing into its own; on Windows none is left, and an old curl there knows only
  -- the way every program has to say something)
  run.said = WINDOWS and "pixelart-studio-said" or "said" .. runs % 8
  local out = {}
  for i, job in ipairs(run.jobs) do
    if i > 1 then out[#out + 1] = "next" end
    local list = {
      "url = " .. quoted(server .. job.path),
      "output = " .. quoted(there .. job.file),
      "create-dirs",
      "silent",
      -- one line for every file that is through: that is how we know
      'write-out = "' .. (WINDOWS and "" or "%{stderr}") .. run.id .. " " .. i .. ' %{http_code}\\n"',
      "connect-timeout = 10",
      "max-time = 60",
      "user-agent = " .. quoted("pixelart.studio for Aseprite " .. VERSION),
    }
    if WINDOWS then
      -- (the window stands still meanwhile: without a connection the first one is enough)
      if i == 1 then list[#list + 1] = "fail-early" end
    else
      list[#list + 1] = "stderr = " .. quoted(plugin .. "/" .. run.said)
    end
    if job.key then list[#list + 1] = "header = " .. quoted("Authorization: Bearer " .. job.key) end
    if job.body then
      list[#list + 1] = 'header = "Content-Type: application/json"'
      list[#list + 1] = "data-raw = " .. quoted(json.encode(job.body))
    end
    out[#out + 1] = table.concat(list, "\n")
  end
  run.through, run.left, run.since = {}, #run.jobs, os.time()
  now = run

  local ok, _, code = pcall(function()
    local pipe = io.popen(COMMAND or "sh '" .. app.fs.joinPath(plugin, "get.sh"):gsub("'", "'\\''") .. "'", "w")
    pipe:write(table.concat(out, "\n"), "\n")
    local _, how, n = pipe:close()
    return how, n
  end)
  run.failed = not ok and "denied" or code == 9 and "curl" or nil
end

-- run fetches a list, one after the other: { path, file, key, body }. each(job, status) is called for every one that is
-- through (status 0: nobody answered), after(why) at the end; why is "denied" when Aseprite let us start nothing and
-- "curl" when there is none.
function M.run(jobs, each, after)
  denied = false
  line[#line + 1] = { jobs = jobs, each = each or function() end, after = after or function() end }
end

function M.busy() return now ~= nil or #line > 0 end

-- forget drops everything that is under way: nobody waits for it any more.
function M.forget() line, now = {}, nil end

-- tick looks how far curl is. Call it many times a second.
function M.tick()
  if not now then
    if #line == 0 then return end
    start(table.remove(line, 1))
  end
  local run = now
  local function through(i, status)
    if run.through[i] or not run.jobs[i] then return end
    run.through[i], run.left, run.since = true, run.left - 1, os.time()
    run.each(run.jobs[i], status)
  end
  if not run.failed then
    local f = reader(app.fs.joinPath(WINDOWS and app.fs.tempPath or plugin, run.said))
    local said = f and f:read("a") or ""
    if f then f:close() end
    if denied then run.failed = "denied" end
    for id, i, status in said:gmatch("(%x+%-%d+) (%d+) (%d%d%d)\r?\n") do
      if id == run.id then through(tonumber(i), tonumber(status)) end
      if now ~= run then return end
    end
  end
  if run.failed or run.left > 0 and (WINDOWS or os.time() - run.since > PATIENCE) then
    for i = 1, #run.jobs do
      through(i, 0)
      if now ~= run then return end
    end
  end
  if run.left == 0 then
    now = nil
    run.after(run.failed)
  end
end

return M
