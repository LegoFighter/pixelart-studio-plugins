-- pixelart.studio in Aseprite: the sprites somebody's AI has drawn, on a shelf, one click from being open.
--
-- What is read here is what the server says about a project (docs/sprites.md, section 5); what is opened is the server's
-- own .aseprite file, with its animations as tags. The person always gets a copy: nothing they draw is ever overwritten,
-- and Ctrl+S asks them where it shall go.

local net, picture -- client.lua and png.lua
local prefs        -- what stays from one start to the next: key, project, server

local dlg, timer   -- the one window, and its clock while it is open
local showing      -- "door", "wait" or "shelf"
local note         -- a sentence for the person, until something better happens

local wait         -- a sign-in under way: { code, poll, page, untilWhen, asked }
local projects = {}
local shelf = {}   -- { project, name, say, sprites = { { name, title, stamp, cell, anims, file, sheet, picture } } }
local opened = {}  -- what we opened since the start: { sprite, project, name, stamp }

local HOME = "https://pixelart.studio"
local MARK = "pixelart-studio/sprites" -- under this name a sprite remembers where it came from, in its own file too

local SAY = {
  offline = "No connection to pixelart.studio. Check your internet, then press Refresh.",
  offlineDoor = "No connection to pixelart.studio. Check your internet and try again.",
  busy = "pixelart.studio is not answering right now. Try again in a minute.",
  out = "You have been signed out. Sign in again to see your sprites.",
  late = "The code has run out. Sign in once more.",
  denied = "Aseprite kept the plugin offline. Try once more:",
  curl = "The plugin needs the program curl. Install it, then try again.",
  gone = "This project is not there any more. Choose another one.",
  broken = "This sprite did not arrive whole. Click it again.",
  none = "No sprites here yet. Ask your AI to draw some.",
  noProject = "You have no project yet. Make one on pixelart.studio.",
}

-- ---------- what is open ----------

-- origin tells where an open sprite came from (nil: not from here).
local function origin(sprite)
  for _, o in ipairs(opened) do
    if o.sprite == sprite then return o end
  end
  -- (one that was saved and opened again still knows it. Properties came with 1.3 but are free of side effects only
  -- since 1.3.16: before that, setting one counts as a change by the person)
  if app.apiVersion < 38 then return nil end
  local p = sprite.properties(MARK)
  if type(p.stamp) == "string" then return { sprite = sprite, project = p.project, name = p.name, stamp = p.stamp } end
end

-- changed says whether an open sprite holds work of the person's: drawn in, or saved as a file of their own.
local function changed(sprite) return sprite.isModified or app.fs.filePath(sprite.filename) ~= "" end

-- look notes for every sprite of the shelf which open one it is, and whether that one is old.
local function look()
  local old = 0
  for _, s in ipairs(shelf.sprites or {}) do s.open, s.old = nil, false end
  for _, sprite in ipairs(app.sprites) do
    local o = origin(sprite)
    for _, s in ipairs(o and o.project == shelf.project and shelf.sprites or {}) do
      -- (of two that are open the new one counts)
      if s.name == o.name and not (s.open and not s.old) then
        s.open, s.old = sprite, o.stamp ~= s.stamp
      end
    end
  end
  for _, s in ipairs(shelf.sprites or {}) do
    if s.old then old = old + 1 end
  end
  shelf.old = old
end

-- ---------- the window ----------

-- keep remembers where the person put the shelf, and how large.
local function keep()
  if showing ~= "shelf" then return end
  local b = dlg.bounds
  if b.width > 0 then prefs.x, prefs.y, prefs.w, prefs.h = b.x, b.y, b.width, b.height end
end

local function close()
  keep()
  local d = dlg
  dlg, showing = nil, nil
  if timer then timer:stop() end
  if d then d:close() end
end

local tick -- (below: everything that happens by itself)

local function window(what)
  close()
  showing = what
  local d
  d = Dialog{ title = "pixelart.studio", onclose = function()
    -- (the person closed it; when we did, dlg is another one already)
    if dlg == d then
      keep()
      dlg, showing, wait = nil, nil, nil
      timer:stop()
      net.forget()
    end
  end }
  dlg = d
  return d
end

local function show(bounds)
  dlg:show{ wait = false, bounds = bounds }
  timer:start()
end

local function lines(text)
  for _, t in ipairs(text) do dlg:label{ text = t }:newrow() end
end

local signIn, refresh, choose, take
local door, room -- (the first window, and the one with the shelf)

-- ask is net.run, and goes back to the door when Aseprite was told to let nothing through.
local function ask(jobs, each, after)
  net.run(jobs, each, function(why)
    if why == "denied" then
      net.forget()
      return door(SAY.denied)
    end
    if why then note = SAY[why] end
    if after then after(why) end
  end)
end

door = function(why)
  window("door")
  if why then
    lines{ why }
    dlg:separator()
  end
  lines{
    "The sprites your AI has drawn, one click away.",
    "",
    "Aseprite will ask if this plugin may go online:",
    'tick "Give full trust to this script" and allow it.',
  }
  dlg:button{ id = "signin", text = prefs.key and "Try again" or "Sign in", focus = true, onclick = function()
    if not prefs.key then return signIn() end
    room()
    refresh()
  end }
  show()
end

-- The letters a code can have, five rows from the top: large enough to be compared with the browser at a glance.
local LETTERS = {
  A = ".X./X.X/XXX/X.X/X.X", B = "XX./X.X/XX./X.X/XX.", C = ".XX/X../X../X../.XX", D = "XX./X.X/X.X/X.X/XX.",
  E = "XXX/X../XX./X../XXX", F = "XXX/X../XX./X../X..", G = ".XX./X.../X.XX/X..X/.XX.", H = "X.X/X.X/XXX/X.X/X.X",
  I = "XXX/.X./.X./.X./XXX", J = "..X/..X/..X/X.X/.X.", K = "X.X/X.X/XX./X.X/X.X", L = "X../X../X../X../XXX",
  M = "X...X/XX.XX/X.X.X/X...X/X...X", N = "X..X/XX.X/X.XX/X..X/X..X", O = ".XX./X..X/X..X/X..X/.XX.",
  P = "XX./X.X/XX./X../X..", Q = ".XX./X..X/X..X/X.X./.X.X", R = "XX./X.X/XX./X.X/X.X", S = ".XX/X../.X./..X/XX.",
  T = "XXX/.X./.X./.X./.X.", U = "X.X/X.X/X.X/X.X/XXX", V = "X.X/X.X/X.X/X.X/.X.", W = "X...X/X...X/X.X.X/XX.XX/X...X",
  X = "X.X/X.X/.X./X.X/X.X", Y = "X.X/X.X/.X./.X./.X.", Z = "XXX/..X/.X./X../XXX", ["2"] = "XX./..X/.X./X../XXX",
  ["3"] = "XX./..X/.X./..X/XX.", ["4"] = "X.X/X.X/XXX/..X/..X", ["5"] = "XXX/X../XX./..X/XX.",
  ["6"] = ".XX/X../XXX/X.X/XXX", ["7"] = "XXX/..X/..X/.X./.X.", ["-"] = "../../XX/../..",
}

local function paintCode(gc)
  local color, k = app.theme.color, 5
  gc.color = color.textbox_face
  gc:fillRect(Rectangle(0, 0, gc.width, gc.height))
  local dots, wide = {}, 0
  for letter in wait.code:gmatch(".") do
    local widest, y = 0, 0
    for row in (LETTERS[letter] or ""):gmatch("[^/]+") do
      for x in row:gmatch("()X") do dots[#dots + 1] = { wide + x - 1, y } end
      widest, y = #row, y + 1
    end
    wide = wide + widest + 1
  end
  gc.color = color.textbox_text
  local left, top = (gc.width - (wide - 1) * k) // 2, (gc.height - 5 * k) // 2
  for _, d in ipairs(dots) do gc:fillRect(Rectangle(left + d[1] * k, top + d[2] * k, k, k)) end
end

local function waiting()
  window("wait")
  lines{ "Your browser shows this code as well.", 'If it is the same, press "Connect" there and come back.' }
  dlg:canvas{ id = "code", width = 220, height = 45, onpaint = function(ev) paintCode(ev.context) end,
    -- (on Windows asking flashes a window, so we ask when the person is back: when the mouse moves in here)
    onmousemove = function() wait.back = true end }
  dlg:newrow()
  if net.windows then dlg:button{ text = "I have pressed it", focus = true, onclick = function() wait.back = true end } end
  dlg:button{ text = "Open the browser again", onclick = function() net.browse(wait.page) end }
  dlg:button{ text = "Cancel", onclick = function() wait = nil net.forget() door() end }
  show()
end

local CELL_W, CELL_H, BOX, FOOT, LINE = 84, 96, 64, 16, 10
local hand = {} -- the mouse on the shelf: over which sprite, pressed on which, holding the scrollbar

local function grid(width)
  local across = math.max(1, (width - 8) // CELL_W)
  return across, math.ceil(#(shelf.sprites or {}) / across) * CELL_H
end

local function fitted(gc, text, width)
  if gc:measureText(text).width <= width then return text end
  local cut = #text
  while cut > 0 do
    cut = utf8.offset(text, -1, cut + 1) and utf8.offset(text, -1, cut + 1) - 1 or cut - 1
    if gc:measureText(text:sub(1, cut) .. "...").width <= width then break end
  end
  return text:sub(1, cut) .. "..."
end

local function centered(gc, text, x, y, width)
  text = fitted(gc, text, width)
  gc:fillText(text, x + (width - gc:measureText(text).width) // 2, y)
end

-- broken is a sentence in lines that fit.
local function broken(gc, text, width)
  local out = {}
  for word in text:gmatch("%S+") do
    local longer = out[#out] and out[#out] .. " " .. word
    if longer and gc:measureText(longer).width <= width then out[#out] = longer else out[#out + 1] = word end
  end
  return out
end

local clock = 0 -- seconds the window has been open

local function frameOf(p)
  local n = math.floor(clock * p.fps)
  -- (one that plays once rests a second on its last picture before it plays again)
  return p.loop and n % p.frames or math.min(n % (p.frames + math.ceil(p.fps)), p.frames - 1)
end

local function paintShelf(gc)
  local color = app.theme.color
  local list = shelf.sprites or {}
  local foot = {}
  if #list > 0 then
    foot = broken(gc, note or (shelf.old or 0) > 0 and "Your AI has drawn something new." or "Click a sprite to open it.", gc.width - 4)
  end
  local w, h = gc.width, gc.height - math.max(FOOT, #foot * LINE + 5)
  hand.w, hand.h = w, h
  gc.color = color.textbox_face
  gc:fillRect(Rectangle(0, 0, w, h))
  -- (half way between paper and ink: what the dark theme calls disabled cannot be read on its paper)
  local ink, paper = color.textbox_text, color.textbox_face
  local quiet = Color((ink.red + paper.red) // 2, (ink.green + paper.green) // 2, (ink.blue + paper.blue) // 2)

  local across, full = grid(w)
  hand.top = math.max(0, math.min(hand.top or 0, full - h))
  local left = (w - 8 - across * CELL_W) // 2
  for i, s in ipairs(list) do
    local x, y = left + (i - 1) % across * CELL_W, (i - 1) // across * CELL_H - hand.top
    if y < h and y + CELL_H > 0 then
      if hand.over == i then
        gc.color = color.menuitem_hot_face
        gc:fillRect(Rectangle(x + 2, y + 2, CELL_W - 4, CELL_H - 4))
      end
      local bx, by = x + (CELL_W - BOX) // 2, y + 6
      gc.color = color.editor_face
      gc:fillRect(Rectangle(bx, by, BOX, BOX))
      local p = s.picture
      if p then
        local k = BOX // math.max(p.w, p.h) -- whole pixels, as large as they fit
        local dw, dh = p.w * k, p.h * k
        gc:drawImage(p.image, Rectangle(frameOf(p) * p.w, 0, p.w, p.h), Rectangle(bx + (BOX - dw) // 2, by + (BOX - dh) // 2, dw, dh))
      end
      gc.color = color.textbox_text
      centered(gc, s.title, x + 3, y + BOX + 9, CELL_W - 6)
      if s.open then
        gc.color = s.old and color.selected or quiet
        centered(gc, s.old and "new version" or "open", x + 3, y + BOX + 19, CELL_W - 6)
      end
    end
  end
  if #list == 0 then
    gc.color = color.textbox_text
    local say = broken(gc, note or shelf.say or "Loading...", w - 16)
    for i, t in ipairs(say) do centered(gc, t, 4, h // 2 + (i - 1 - #say / 2) * (LINE + 2) // 1, w - 8) end
  end
  if full > h then
    gc.color = color.window_face
    gc:fillRect(Rectangle(w - 7, 0, 7, h))
    gc.color = color.disabled
    local long = math.max(12, h * h // full)
    gc:fillRect(Rectangle(w - 6, (h - long) * hand.top // (full - h), 5, long))
  end

  gc.color = color.window_face
  gc:fillRect(Rectangle(0, h, w, gc.height - h))
  gc.color = color.text
  for i, t in ipairs(foot) do gc:fillText(t, 2, h + 5 + (i - 1) * LINE) end
end

local function spriteAt(ev)
  if not hand.w or ev.y >= hand.h or ev.x >= hand.w - 8 then return nil end
  local across = grid(hand.w)
  local column = (ev.x - (hand.w - 8 - across * CELL_W) // 2) // CELL_W
  if column < 0 or column >= across then return nil end
  local i = (ev.y + hand.top) // CELL_H * across + column + 1
  return shelf.sprites and shelf.sprites[i] and i or nil
end

local function drag(ev)
  local _, full = grid(hand.w)
  hand.top = math.floor((ev.y / hand.h) * full - hand.h / 2)
  dlg:repaint()
end

local function labels()
  local list, seen = {}, {}
  for _, p in ipairs(projects) do
    -- (the menu knows its lines by their words only: two games of one name need two)
    local text, n = p.name, 1
    while seen[text] do
      n = n + 1
      text = p.name .. " (" .. n .. ")"
    end
    seen[text], p.label = true, text
    list[#list + 1] = text
  end
  return list
end

local function buttons()
  if showing ~= "shelf" then return end
  local list = shelf.sprites or {}
  dlg:modify{ id = "all", enabled = #list > 0 and not net.busy() }
  dlg:modify{ id = "new", enabled = (shelf.old or 0) > 0 and not net.busy() }
end

room = function()
  window("shelf")
  hand = {}
  local current
  local names = labels()
  for _, p in ipairs(projects) do
    if p.id == shelf.project then current = p.label end
  end
  dlg:combobox{ id = "project", options = #names > 0 and names or { "Loading..." }, option = current,
    onchange = function()
      if shelf.quiet then return end
      for _, p in ipairs(projects) do
        if p.label == dlg.data.project and p.id ~= shelf.project then choose(p) end
      end
    end }
  dlg:newrow()
  -- (two beside each other and up to three rows: narrow enough to stand next to what is being drawn)
  local rows = math.max(1, math.min(3, (app.window.height - 190) // CELL_H))
  dlg:canvas{ id = "shelf", width = 2 * CELL_W + 8, height = rows * CELL_H + FOOT,
    onpaint = function(ev) paintShelf(ev.context) end,
    onwheel = function(ev)
      hand.top = math.floor((hand.top or 0) + ev.deltaY * CELL_H / 3)
      dlg:repaint()
    end,
    onmousemove = function(ev)
      if hand.drag then return drag(ev) end
      local i = spriteAt(ev)
      if i ~= hand.over then
        hand.over = i
        dlg:modify{ id = "shelf", mouseCursor = i and MouseCursor.POINTER or MouseCursor.ARROW }
        dlg:repaint()
      end
    end,
    onmousedown = function(ev)
      hand.down = spriteAt(ev)
      if hand.w and ev.x >= hand.w - 8 and ev.y < hand.h then
        hand.drag = true
        drag(ev)
      end
    end,
    onmouseup = function(ev)
      local i = spriteAt(ev)
      if not hand.drag and i and i == hand.down then take{ shelf.sprites[i] } end
      hand.down, hand.drag = nil, false
    end }
  dlg:newrow()
  dlg:button{ id = "all", text = "Open all", enabled = false, onclick = function() take(shelf.sprites) end }
  dlg:button{ id = "new", text = "Get new versions", enabled = false, onclick = function()
    local list = {}
    look()
    for _, s in ipairs(shelf.sprites) do
      if s.old then list[#list + 1] = s end
    end
    take(list)
  end }
  dlg:newrow()
  dlg:button{ id = "refresh", text = "Refresh", focus = true, onclick = function() refresh() end }
  dlg:button{ id = "signout", text = "Sign out", onclick = function()
    prefs.key, projects, shelf = nil, {}, {}
    net.forget()
    door()
  end }
  -- (at the left, beside the palette: the sprite in the middle and the preview at the right stay in sight)
  local b, w, h = dlg.bounds, app.window.width, app.window.height
  b.x, b.y = math.max(0, math.min(84, w - b.width)), math.max(0, math.min(50, h - b.height))
  if prefs.x and prefs.x >= 0 and prefs.y >= 0 and prefs.x + prefs.w <= w and prefs.y + prefs.h <= h then
    b = Rectangle(prefs.x, prefs.y, prefs.w, prefs.h)
  end
  show(b)
end

-- ---------- signing in ----------

-- wrong turns what a request came to into a sentence, and leads back to the door when the key is not taken any more.
-- It returns true when nothing more is to be done.
local function wrong(status)
  if status == 401 or status == 403 then
    prefs.key, projects, shelf = nil, {}, {}
    net.forget()
    door(SAY.out)
    return true
  end
  note = status == 0 and SAY.offline or status == 404 and SAY.gone or SAY.busy
  return false
end

signIn = function()
  local device = os.getenv("COMPUTERNAME") or os.getenv("HOSTNAME") or app.apiVersion >= 28 and app.os.name or "this computer"
  dlg:modify{ id = "signin", enabled = false }
  local status
  ask({ { path = "/api/app/connect", file = "answer", body = { device = "Aseprite on " .. device } } },
    function(_, s) status = s end,
    function(why)
      local said = status == 200 and net.answer("answer") or {}
      if type(said.code) == "string" and type(said.poll_token) == "string" and net.here(said.verify_url) then
        wait = { code = said.code:sub(1, 12), poll = said.poll_token, page = said.verify_url, asked = clock,
          every = math.max(1, tonumber(said.interval) or 2), ends = os.time() + (tonumber(said.expires_in) or 600) }
        net.browse(wait.page)
        waiting()
      else
        door(why and SAY[why] or status == 0 and SAY.offlineDoor or SAY.busy)
      end
    end)
end

local function askWhetherAllowed()
  if os.time() > wait.ends then
    wait = nil
    return door(SAY.late)
  end
  if net.busy() or clock - wait.asked < wait.every or net.windows and not wait.back then return end
  wait.asked, wait.back = clock, false
  ask({ { path = "/api/app/connect/poll", file = "answer", body = { poll_token = wait.poll } } }, function(_, status)
    local said = status == 200 and net.answer("answer") or {}
    if type(said.key) == "string" and #said.key > 0 then
      net.drop("answer") -- (from now on the key stands in the plugin's settings only)
      wait, prefs.key, note = nil, said.key, nil
      room()
      refresh()
    elseif status == 410 then
      wait = nil
      door(SAY.late)
    end
    -- (202 is "not yet"; no answer at all may be a moment without a connection)
  end)
end

-- ---------- what there is ----------

local work = {} -- pictures still to be read, one after the other

-- pictures gets what the shelf shows of every sprite: the first row of its sheet, which is its first animation.
local function pictures()
  local list, jobs, mine = shelf.sprites, {}, shelf
  work = {}
  local function read(s)
    work[#work + 1] = function(pause)
      local a, cw, ch = s.anims[1], s.cell[1], s.cell[2]
      -- (a very large one is only its first picture: a small box needs no more)
      local frames = cw * ch * a.frames > 1 << 20 and 1 or a.frames
      local shrink = (math.max(cw, ch) + BOX - 1) // BOX
      local ok, image = pcall(picture, net.read(s.sheet) or "", cw, ch, frames, shrink, pause)
      s.picture = ok and { image = image, w = image.width // frames, h = image.height, frames = frames, fps = a.fps, loop = a.loop }
    end
  end
  for _, s in ipairs(list) do
    if s.picture == nil then
      if net.whole(s.sheet) then
        read(s)
      else
        jobs[#jobs + 1] = { path = s.address, file = s.sheet, key = prefs.key, sprite = s }
      end
    end
  end
  if #jobs > 0 then
    ask(jobs, function(job, status)
      if status == 200 and shelf == mine then read(job.sprite) end
      -- (one the server does not have is not asked for again with every look at the list)
      if status >= 400 and status < 500 then job.sprite.picture = false end
    end)
  end
end

-- arrive puts a project's sprites on the shelf. What the server says is checked: a plugin is also open to a server that
-- is newer than itself.
local function arrive(id, said)
  local list, before = {}, {}
  for _, s in ipairs(shelf.project == id and shelf.sprites or {}) do before[s.name .. "\0" .. s.stamp] = s.picture end
  for _, s in ipairs(type(said.sprites) == "table" and said.sprites or {}) do
    local cell, anims = type(s) == "table" and s.cell, {}
    for _, a in ipairs(type(s) == "table" and type(s.anims) == "table" and s.anims or {}) do
      anims[#anims + 1] = { frames = math.max(1, math.tointeger(a.frames) or 1), fps = math.max(0.1, tonumber(a.fps) or 8), loop = a.loop ~= false }
    end
    if type(s.name) == "string" and type(cell) == "table" and math.tointeger(cell[1]) and math.tointeger(cell[2]) and cell[1] > 0
      and cell[2] > 0 and #anims > 0 then
      local stamp = tostring(s.stamp or said.stamp or "")
      local base = net.safe(id) .. "/" .. net.safe(s.name) .. "-" .. net.safe(stamp):sub(1, 16)
      local at = "/api/projects/" .. net.part(id) .. "/sprites/" .. net.part(s.name)
      list[#list + 1] = { name = s.name, title = type(s.title) == "string" and s.title ~= "" and s.title or s.name, stamp = stamp,
        cell = { math.tointeger(cell[1]), math.tointeger(cell[2]) }, anims = anims,
        file = "opening-" .. net.safe(id) .. "/" .. net.safe(s.name) .. ".aseprite", sheet = base .. ".png",
        source = at .. ".aseprite", address = net.here(s.sheet) or at .. ".png", picture = before[s.name .. "\0" .. stamp] }
    end
  end
  shelf = { project = id, sprites = list, say = type(said.say) == "string" and said.say or SAY.none }
  look()
  local needed = {}
  for _, s in ipairs(list) do needed[s.sheet] = true end
  net.tidy(net.safe(id), needed)
  pictures()
end

-- games are the projects somebody would look for: what a game keeps its assets in is a project of its own on the server
-- and none to them.
local function games(said)
  local list, inner = {}, {}
  local rows = type(said.projects) == "table" and said.projects or {}
  for _, p in ipairs(rows) do
    if type(p.shared) == "string" then inner[p.shared] = true end
  end
  for _, p in ipairs(rows) do
    if type(p.id) == "string" and not inner[p.id] and not p.of_game then
      list[#list + 1] = { id = p.id, name = type(p.name) == "string" and p.name ~= "" and p.name or p.id, sprites = tonumber(p.sprites) }
    end
  end
  return list
end

local function spritesOf(id) return { path = "/api/projects/" .. net.part(id) .. "/sprites", file = "list", key = prefs.key } end

local asked = 0 -- when we last asked for the list

local function listed(id)
  return function(_, status)
    asked = clock
    if status == 200 then
      local said = net.answer("list")
      if said then
        note = nil
        return arrive(id, said)
      end
      status = 500
    end
    if status == 404 and shelf.project == id then shelf = { project = id, say = SAY.gone } end
    wrong(status)
  end
end

choose = function(p)
  prefs.project, note = p.id, nil
  net.forget()
  shelf = { project = p.id }
  hand.top = 0
  ask({ spritesOf(p.id) }, listed(p.id))
end

-- refresh asks for everything anew: the projects, and the sprites of the one that was open last.
-- (by itself: the sentence that something is wrong stays until it is not)
refresh = function(byItself)
  if not byItself then note = nil end
  net.forget()
  local id = shelf.project or prefs.project
  local jobs = { { path = "/api/projects", file = "answer", key = prefs.key } }
  if id then jobs[2] = spritesOf(id) end
  ask(jobs, function(job, status)
    if job ~= jobs[1] then
      -- (a project that was deleted since is no news: the first one is opened below)
      if status ~= 404 then listed(id)(job, status) end
      return
    end
    local said = status == 200 and net.answer("answer")
    if not said then return wrong(status == 200 and 500 or status) end
    projects, note = games(said), nil
    local current
    for _, p in ipairs(projects) do
      if p.id == id then current = p end
    end
    if not current then
      -- (the newest that has something to show; a server that does not count them says nothing)
      for _, p in ipairs(projects) do
        if not current and (p.sprites or 0) > 0 then current = p end
      end
      current = current or projects[1]
    end
    local names = labels()
    shelf.quiet = true
    dlg:modify{ id = "project", options = #names > 0 and names or { "-" }, option = current and current.label or "-" }
    shelf.quiet = nil
    if not current then
      shelf = { say = SAY.noProject }
    elseif current.id ~= id then
      choose(current)
    end
  end)
end

-- ---------- opening ----------

-- put opens a file that is here as a sprite of the person's own; old is the one it takes the place of.
local function put(s, old)
  local mine = net.open(s.file, net.safe(s.name) .. ".aseprite")
  if not mine then return false end
  if old then old:close() end
  opened[#opened + 1] = { sprite = mine, project = shelf.project, name = s.name, stamp = s.stamp }
  if app.apiVersion >= 38 then
    local p = mine.properties(MARK)
    p.project, p.name, p.stamp = shelf.project, s.name, s.stamp
  end
  app.sprite = mine
  -- (as large as there is room for beside the shelf: at its own size a sprite is a stamp in the middle of the screen)
  local k = math.min(app.window.width // 3 // mine.width, app.window.height // 2 // mine.height, 32)
  if k > 1 then app.command.Zoom{ action = "set", percentage = k * 100, focus = "center" } end
  return true
end

-- bring puts one that is here where it belongs: in front, in place of an old one, or, when the person has worked on
-- that, wherever they say.
local function bring(s)
  look()
  if s.open and not s.old then
    app.sprite = s.open
    return true
  end
  local old = s.open
  if old and changed(old) then
    app.sprite = old
    local answer = app.alert{ title = "pixelart.studio", text = { "There is a new version of " .. s.title .. ",", "and you have worked on yours." },
      buttons = { "Keep both", "Replace mine", "Cancel" } }
    if answer ~= 1 and answer ~= 2 then
      net.drop(s.file)
      return true
    end
    if answer == 1 then old = nil end
  end
  return put(s, old)
end

take = function(list)
  if not list or #list == 0 then return end
  look()
  local id, jobs, names, bad = shelf.project, {}, {}, nil
  for _, s in ipairs(list) do
    if s.open and not s.old then
      app.sprite = s.open
    else
      jobs[#jobs + 1] = { path = s.source, file = s.file, key = prefs.key, name = s.name }
    end
  end
  note = nil
  if #jobs == 0 then return end
  note = #jobs == 1 and "Opening..." or "Opening " .. #jobs .. " sprites..."
  ask(jobs, function(job, status)
    if status == 200 and net.whole(job.file) then names[#names + 1] = job.name else bad = bad or status end
  end, function(why)
    if why then return end
    note = nil
    if bad and bad ~= 200 and wrong(bad) then return end
    if bad == 200 then note = SAY.broken end
    if shelf.project ~= id then return end
    for _, name in ipairs(names) do
      -- (by name, because the list may have come anew meanwhile)
      for _, s in ipairs(shelf.sprites or {}) do
        if s.name == name and not bring(s) then note = SAY.broken end
      end
    end
    look()
  end)
end

-- ---------- the clock ----------

local STEP = 0.05
local inside = false
local reading

-- (a question to the person, and a file that opens slowly, keep the clock running: it must not start anything meanwhile)
tick = function()
  if inside or not dlg then return end
  inside = true
  local ok, why = pcall(function()
    clock = clock + STEP
    local before = showing
    net.tick()
    if showing ~= before or not dlg then return end
    if showing == "wait" then
      askWhetherAllowed()
    elseif showing == "shelf" then
      if not reading and #work > 0 then reading = coroutine.create(table.remove(work, 1)) end
      if reading then
        local since = os.clock()
        coroutine.resume(reading, function()
          if os.clock() - since > 0.015 then
            coroutine.yield()
            since = os.clock()
          end
        end)
        if coroutine.status(reading) == "dead" then reading = nil end
      end
      if clock // 1 ~= (clock - STEP) // 1 then look() end
      -- (new pictures come by themselves, except where asking flashes a window)
      if not net.windows and clock - asked > 15 and not net.busy() then
        asked = clock
        -- (no project yet, or no connection when the window opened)
        if #projects == 0 then refresh(true) else ask({ spritesOf(shelf.project) }, listed(shelf.project)) end
      end
      buttons()
      dlg:repaint()
    end
  end)
  inside = false
  if not ok then
    -- (said once, and not twenty times a second)
    close()
    error(why, 0)
  end
end

function init(plugin)
  prefs = plugin.preferences
  -- (what the version before this one kept, when a key was still typed by hand)
  prefs.api_key, prefs.base_url, prefs.import_layout, prefs.project_id = nil, nil, nil, nil

  plugin:newCommand{ id = "PixelartStudio", title = "pixelart.studio...", group = "file_open", onclick = function()
    if not app.apiVersion or app.apiVersion < 25 then
      return app.alert{ title = "pixelart.studio", text = "This plugin needs Aseprite 1.3 or later." }
    end
    if not net then
      net = dofile(app.fs.joinPath(plugin.path, "client.lua"))
      picture = dofile(app.fs.joinPath(plugin.path, "png.lua"))
      timer = Timer{ interval = STEP, ontick = function() tick() end }
    end
    net.setup(plugin.path, prefs.server or HOME)
    wait, note = nil, nil
    if prefs.key then
      shelf = { project = prefs.project }
      room()
      refresh()
    else
      door()
    end
  end }
end

function exit()
  close()
end
