--[[
  Craft95 v1.0 - a Windows 95 style desktop for CraftOS 1.9
  (CC: Tweaked / CraftOS-PC, Advanced Computer required)

  Usage:   craft95
  Autorun: save as /startup.lua or add  shell.run("craft95")  to it.

  Features: desktop with icons, Start menu, taskbar with clock,
  movable / resizable / minimizable / maximizable windows,
  real multitasking (every window is its own coroutine).
  Apps: My Computer (file explorer), MS-DOS Prompt (real CraftOS shell),
  Notepad, Calculator, Minesweeper, Run..., Shut Down...
]]

local VERSION = "1.1"

if not term.isColour or not term.isColour() then
  printError("Craft95 needs an Advanced Computer (colour screen).")
  return
end

local native = term.current()
local W, H = native.getSize()
local screen = window.create(native, 1, 1, W, H, false) -- back buffer
local parentShell = shell

------------------------------------------------------------------------
-- Common helpers
------------------------------------------------------------------------
local toBlit = {}
for i = 0, 15 do toBlit[2 ^ i] = ("0123456789abcdef"):sub(i + 1, i + 1) end

local WALLPAPERS = { colors.cyan, colors.blue, colors.green, colors.purple,
                     colors.gray, colors.brown, colors.black }
local wallIdx = tonumber(settings.get("craft95.wallpaper")) or 1
if not WALLPAPERS[wallIdx] then wallIdx = 1 end

local function fit(s, n)
  s = tostring(s)
  if n <= 0 then return "" end
  if #s <= n then return s end
  if n <= 2 then return s:sub(1, n) end
  return s:sub(1, n - 2) .. ".."
end

local function fmtSize(n)
  if type(n) ~= "number" then return tostring(n) end
  if n < 1024 then return string.format("%dB", n) end
  if n < 1024 * 1024 then return string.format("%dKB", math.floor(n / 1024)) end
  return string.format("%.1fMB", n / 1024 / 1024)
end

local function wrapText(text, width)
  local out = {}
  for para in (text .. "\n"):gmatch("(.-)\n") do
    local line = ""
    for word in para:gmatch("%S+") do
      while #word > width do
        if #line > 0 then out[#out + 1] = line; line = "" end
        out[#out + 1] = word:sub(1, width)
        word = word:sub(width + 1)
      end
      if #line == 0 then line = word
      elseif #line + 1 + #word <= width then line = line .. " " .. word
      else out[#out + 1] = line; line = word end
    end
    out[#out + 1] = line
  end
  return out
end

local function inRect(px, py, x, y, w, h)
  return px >= x and py >= y and px < x + w and py < y + h
end

local function clockText(fmt)
  local ok, s = pcall(os.date, fmt)
  if ok and type(s) == "string" then return s end
  return textutils.formatTime(os.time(), true)
end

------------------------------------------------------------------------
-- Sounds (speaker peripheral; silently does nothing without one)
------------------------------------------------------------------------
local soundOn = settings.get("craft95.sound") ~= false
local soundTimers = {}

-- each note: { time (s), instrument, pitch 0-24, volume }
local TUNES = {
  startup  = { {0, "harp", 6, 0.8}, {0, "bell", 6}, {0.2, "bell", 10}, {0.4, "bell", 13},
               {0.6, "bell", 18}, {0.6, "chime", 18, 0.6}, {1.0, "chime", 22, 0.7},
               {1.0, "bell", 13, 0.6}, {1.0, "harp", 6, 0.6}, {1.4, "chime", 24, 0.5} },
  shutdown = { {0, "bell", 18}, {0.25, "bell", 13}, {0.5, "bell", 10},
               {0.75, "chime", 6, 0.8}, {0.75, "harp", 1, 0.6} },
  ding     = { {0, "chime", 18}, {0, "bell", 18, 0.5} },
  error    = { {0, "harp", 6}, {0, "harp", 10}, {0, "harp", 13}, {0, "bass", 6, 0.8} },
  menu     = { {0, "hat", 20, 0.3} },
  minimize = { {0, "xylophone", 16, 0.4}, {0.05, "xylophone", 11, 0.4} },
  maximize = { {0, "xylophone", 11, 0.4}, {0.05, "xylophone", 16, 0.4} },
  click    = { {0, "hat", 16, 0.25} },
  boom     = { {0, "basedrum", 0}, {0, "snare", 4}, {0.1, "basedrum", 0, 0.7} },
  win      = { {0, "pling", 12}, {0.15, "pling", 16}, {0.3, "pling", 19}, {0.45, "pling", 24} },
}

local function speaker()
  if not soundOn then return nil end
  return (peripheral.find("speaker"))
end

local function note(spk, n)
  pcall(spk.playNote, n[2], n[4] or 1, n[3])
end

-- non-blocking: later notes are played from the main loop via timers
local function sfx(name)
  local spk, tune = speaker(), TUNES[name]
  if not spk or not tune then return end
  local groups = {}
  for _, n in ipairs(tune) do
    if n[1] <= 0 then
      note(spk, n)
    else
      groups[n[1]] = groups[n[1]] or {}
      table.insert(groups[n[1]], n)
    end
  end
  for t, list in pairs(groups) do soundTimers[os.startTimer(t)] = list end
end

-- blocking: for the boot / shutdown screens; returns tune length
local function sfxSync(name)
  local spk, tune = speaker(), TUNES[name]
  if not spk or not tune then return 0 end
  local now = 0
  for _, n in ipairs(tune) do
    if n[1] > now then sleep(n[1] - now); now = n[1] end
    note(spk, n)
  end
  return now
end

-- drawing on the back buffer (window manager)
local function fill(x, y, w, h, bg)
  if w <= 0 or h <= 0 then return end
  screen.setBackgroundColor(bg)
  local s = (" "):rep(w)
  for i = 0, h - 1 do screen.setCursorPos(x, y + i); screen.write(s) end
end

local function put(x, y, s, fg, bg)
  screen.setCursorPos(x, y)
  if fg then screen.setTextColor(fg) end
  if bg then screen.setBackgroundColor(bg) end
  screen.write(s)
end

-- drawing inside an app (term is redirected to the app window)
local function tfill(x, y, w, h, bg)
  if w <= 0 or h <= 0 then return end
  term.setBackgroundColor(bg)
  local s = (" "):rep(w)
  for i = 0, h - 1 do term.setCursorPos(x, y + i); term.write(s) end
end

local function tput(x, y, s, fg, bg)
  term.setCursorPos(x, y)
  if fg then term.setTextColor(fg) end
  if bg then term.setBackgroundColor(bg) end
  term.write(s)
end

-- Win95-like push button with a thin shadow (needs 1 extra column + row)
local function button(x, y, label, fg, bg)
  bg = bg or colors.lightGray
  tput(x, y, label, fg or colors.black, colors.lightGray)
  tput(x + #label, y, "\149", colors.gray, bg)
  tput(x, y + 1, ("\131"):rep(#label), colors.gray, bg)
  tput(x + #label, y + 1, "\129", colors.gray, bg)
end

------------------------------------------------------------------------
-- Window manager state
------------------------------------------------------------------------
local wins = {}      -- z-order, last = topmost
local order = {}     -- creation order (taskbar)
local focused, current = nil, nil
local menu, drag, mouseTarget, selIcon = nil, nil, nil, nil
local lastClick = { t = 0 }
local running, exitMode = true, nil
local cascade = 0
local clockTimer

local api = {}
function api.setTitle(t) if current then current.title = t end end

local msgBox
local openExplorer, openDos, openNotepad, openCalc, openMines, openRun, openShutdown, openAbout

local function topVisible()
  for i = #wins, 1, -1 do
    if not wins[i].minimized then return wins[i] end
  end
end

local function focus(w)
  for i, v in ipairs(wins) do
    if v == w then table.remove(wins, i) break end
  end
  table.insert(wins, w)
  w.minimized = false
  focused = w
end

local function closeWindow(w)
  if w.dead then return end
  w.dead = true
  for i, v in ipairs(wins) do if v == w then table.remove(wins, i) break end end
  for i, v in ipairs(order) do if v == w then table.remove(order, i) break end end
  if mouseTarget == w then mouseTarget = nil end
  if drag and drag.win == w then drag = nil end
  if focused == w then focused = topVisible() end
end

local function resume(w, ev)
  if w.dead then return end
  if w.filter ~= nil and w.filter ~= ev[1] and ev[1] ~= "terminate" then return end
  local prevCur = current
  current = w
  local prevTerm = term.redirect(w.term)
  local ok, res = coroutine.resume(w.co, table.unpack(ev, 1, ev.n or #ev))
  w.term = term.redirect(prevTerm)
  current = prevCur
  if not ok then
    closeWindow(w)
    if res ~= "Terminated" then msgBox(w.title, tostring(res), "error") end
  elseif coroutine.status(w.co) == "dead" then
    closeWindow(w)
  else
    w.filter = res
  end
end

local function broadcast(ev)
  local list = { table.unpack(wins) }
  for _, w in ipairs(list) do resume(w, ev) end
end

local function applyGeometry(w)
  w.content.reposition(w.x + 1, w.y + 1, math.max(1, w.w - 2), math.max(1, w.h - 2))
end

local function launch(title, fn, opt, ...)
  opt = opt or {}
  local w = math.min(opt.w or 30, W)
  local h = math.min(opt.h or 12, H - 1)
  local x, y
  if opt.center then
    x = math.floor((W - w) / 2) + 1
    y = math.floor((H - 1 - h) / 2) + 1
  else
    x, y = 3 + cascade * 3, 1 + cascade
    cascade = (cascade + 1) % 5
    if x + w - 1 > W then x = math.max(1, W - w + 1) end
    if y + h - 1 > H - 1 then y = math.max(1, H - h) end
  end
  local win = {
    title = title, x = x, y = y, w = w, h = h,
    resizable = opt.resizable ~= false,
    minimizable = opt.minimizable ~= false,
    minW = opt.minW or 16, minH = opt.minH or 5,
  }
  win.content = window.create(screen, x + 1, y + 1, w - 2, h - 2, false)
  win.term = win.content
  local args = table.pack(...)
  win.co = coroutine.create(function() return fn(table.unpack(args, 1, args.n)) end)
  table.insert(order, win)
  focus(win)
  resume(win, { n = 0 })
  return win
end

local function toggleMax(w)
  if w.maximized then
    w.x, w.y, w.w, w.h = table.unpack(w.saved)
    w.maximized = false
  else
    w.saved = { w.x, w.y, w.w, w.h }
    w.x, w.y, w.w, w.h = 1, 1, W, H - 1
    w.maximized = true
  end
  applyGeometry(w)
  sfx(w.maximized and "maximize" or "minimize")
  resume(w, { "term_resize", n = 1 })
end

local function titleButtons(w)
  local b = { { w.w - 1, "close" } }
  local p = w.w - 3
  if w.resizable then b[#b + 1] = { p, "max" }; p = p - 1 end
  if w.minimizable then b[#b + 1] = { p, "min" } end
  return b
end

------------------------------------------------------------------------
-- Desktop, windows, taskbar, menus - rendering
------------------------------------------------------------------------
local icons -- defined later

local function iconPos(i)
  local per = math.max(1, math.floor((H - 2) / 4))
  local col = math.floor((i - 1) / per)
  local row = (i - 1) % per
  return 1 + col * 12, 2 + row * 4
end

local function drawDesktop()
  local bg = WALLPAPERS[wallIdx]
  fill(1, 1, W, H - 1, bg)
  local bh = toBlit[bg]
  for i, ic in ipairs(icons) do
    local x, y = iconPos(i)
    for r = 1, 2 do
      local row = ic.art[r]
      screen.setCursorPos(x + 4, y + r - 1)
      screen.blit(row[1], row[2], (row[3]:gsub("%-", bh)))
    end
    local label = ic.label
    local lx = x + math.floor((11 - #label) / 2) + 1
    if selIcon == i then put(lx, y + 2, label, colors.white, colors.blue)
    else put(lx, y + 2, label, colors.white, bg) end
  end
end

local function drawWindow(w)
  local active = (w == focused)
  local tb = active and colors.blue or colors.gray
  local tf = active and colors.white or colors.lightGray
  fill(w.x, w.y, w.w, 1, tb)
  put(w.x + 1, w.y, fit(w.title, w.w - 7), tf, tb)
  for _, b in ipairs(titleButtons(w)) do
    local g = b[2] == "close" and "\215" or b[2] == "min" and "_" or (w.maximized and "\18" or "\30")
    put(w.x + b[1] - 1, w.y, g, colors.black, colors.lightGray)
  end
  -- 3D border
  for yy = w.y + 1, w.y + w.h - 2 do
    put(w.x, yy, "\149", colors.white, colors.lightGray)
    put(w.x + w.w - 1, yy, "\149", colors.lightGray, colors.gray)
  end
  put(w.x, w.y + w.h - 1, ("\143"):rep(w.w), colors.lightGray, colors.gray)
  if w.resizable and not w.maximized then
    put(w.x + w.w - 1, w.y + w.h - 1, "\127", colors.gray, colors.lightGray)
  end
  -- content
  w.content.setVisible(true)
  w.content.setVisible(false)
end

local function taskButtons()
  local list = {}
  local n = #order
  if n == 0 then return list end
  local startX, endX = 11, W - 8
  local avail = endX - startX + 1
  local bw = math.min(14, math.floor(avail / n))
  if bw < 3 then bw = 3 end
  for i, w in ipairs(order) do
    local x = startX + (i - 1) * bw
    if x + bw - 2 > endX then break end
    list[#list + 1] = { win = w, x = x, w = bw - 1 }
  end
  return list
end

local function drawTaskbar()
  fill(1, H, W, 1, colors.lightGray)
  local pressed = menu and menu.start
  local sbg = pressed and colors.gray or colors.lightGray
  local sfg = pressed and colors.white or colors.black
  fill(1, H, 9, 1, sbg)
  screen.setCursorPos(2, H)
  screen.blit("\143\143", "ed", "b4")
  put(5, H, "Start", sfg, sbg)
  put(10, H, "\149", colors.gray, colors.lightGray)
  for _, b in ipairs(taskButtons()) do
    local active = (b.win == focused and not b.win.minimized)
    local bg = active and colors.gray or colors.lightGray
    local fg = active and colors.white or colors.black
    fill(b.x, H, b.w, 1, bg)
    put(b.x, H, "\149", active and colors.black or colors.white, bg)
    put(b.x + 1, H, fit(b.win.title, b.w - 1), fg, bg)
  end
  put(W - 7, H, "\149", colors.gray, colors.lightGray)
  put(W - 6, H, " " .. clockText("%H:%M") .. " ", colors.black, colors.lightGray)
end

local function drawMenu()
  local m = menu
  fill(m.x, m.y, m.w, m.h, colors.lightGray)
  local ox = m.x
  if m.strip then
    fill(m.x, m.y, 1, m.h, colors.gray)
    local s = "Craft95"
    for i = 1, #s do
      local yy = m.y + m.h - #s + i - 1
      if yy >= m.y then
        put(m.x, yy, s:sub(i, i), i > 5 and colors.white or colors.lightGray, colors.gray)
      end
    end
    ox = ox + 1
  end
  local iw = m.w - (ox - m.x)
  for i, it in ipairs(m.items) do
    local yy = m.y + i - 1
    if it.sep then
      put(ox, yy, ("\140"):rep(iw), colors.gray, colors.lightGray)
    else
      local sel = (m.sel == i)
      local bg = sel and colors.blue or colors.lightGray
      local fg = sel and colors.white or colors.black
      fill(ox, yy, iw, 1, bg)
      local lx = ox + 1
      if it.icon then
        put(lx, yy, it.icon[1], it.icon[2], it.icon[3])
        lx = lx + 2
      end
      put(lx, yy, it.label, fg, bg)
    end
  end
end

local function draw()
  drawDesktop()
  for _, w in ipairs(wins) do
    if not w.minimized then drawWindow(w) end
  end
  drawTaskbar()
  if menu then drawMenu() end
  -- hardware cursor follows the focused app
  local blink, cfg = false, colors.white
  local f = focused
  if f and not f.minimized and not menu then
    local cx, cy = f.content.getCursorPos()
    if f.content.getCursorBlink() and cx >= 1 and cy >= 1 and cx <= f.w - 2 and cy <= f.h - 2
       and f.y + cy < H then
      screen.setCursorPos(f.x + cx, f.y + cy)
      cfg = f.content.getTextColor()
      blink = true
    end
  end
  screen.setTextColor(cfg)
  screen.setCursorBlink(blink)
  screen.setVisible(true)
  screen.setVisible(false)
end

------------------------------------------------------------------------
-- Menus
------------------------------------------------------------------------
local function openMenu(items, x, y, opts)
  opts = opts or {}
  local mw = 0
  for _, it in ipairs(items) do
    if it.label then mw = math.max(mw, #it.label + (it.icon and 2 or 0)) end
  end
  local w = mw + 3 + (opts.strip and 1 or 0)
  local h = #items
  if x + w - 1 > W then x = math.max(1, W - w + 1) end
  if y + h - 1 > H - 1 then y = H - h end
  if y < 1 then y = 1 end
  menu = { items = items, x = x, y = y, w = w, h = h, strip = opts.strip, start = opts.start }
end

local function menuHit(mx, my)
  if menu and inRect(mx, my, menu.x, menu.y, menu.w, menu.h) then return my - menu.y + 1 end
end

local function activateMenuItem(i)
  local it = menu and menu.items[i]
  if it and not it.sep then
    menu = nil
    if it.action then it.action() end
  end
end

local function menuKey(k)
  local m = menu
  if k == keys.escape then menu = nil return end
  if k == keys.enter and m.sel then activateMenuItem(m.sel) return end
  local dir = (k == keys.down and 1) or (k == keys.up and -1)
  if not dir then return end
  local i = m.sel or (dir == 1 and 0 or #m.items + 1)
  for _ = 1, #m.items do
    i = i + dir
    if i < 1 then i = #m.items elseif i > #m.items then i = 1 end
    if not m.items[i].sep then m.sel = i return end
  end
end

local function openStartMenu()
  local items = {
    { label = "My Computer",   icon = { " ", colors.white, colors.blue },     action = function() openExplorer("") end },
    { label = "MS-DOS Prompt", icon = { ">", colors.white, colors.black },    action = function() openDos() end },
    { label = "Notepad",       icon = { "\140", colors.gray, colors.white },  action = function() openNotepad() end },
    { label = "Calculator",    icon = { "#", colors.white, colors.gray },     action = function() openCalc() end },
    { label = "Minesweeper",   icon = { "\7", colors.black, colors.white },   action = function() openMines() end },
    { sep = true },
    { label = "Run...",        icon = { "\26", colors.white, colors.green },  action = function() openRun() end },
    { label = "Help / About",  icon = { "?", colors.white, colors.blue },     action = function() openAbout() end },
    { sep = true },
    { label = "Shut Down...",  icon = { "\4", colors.white, colors.red },     action = function() openShutdown() end },
  }
  openMenu(items, 1, H - #items, { strip = true, start = true })
  sfx("menu")
end

local function desktopMenu()
  return {
    { label = "Next wallpaper", action = function()
        wallIdx = wallIdx % #WALLPAPERS + 1
        settings.set("craft95.wallpaper", wallIdx)
        pcall(settings.save)
      end },
    { label = "Refresh" },
    { label = soundOn and "Sounds: On" or "Sounds: Off", action = function()
        soundOn = not soundOn
        settings.set("craft95.sound", soundOn)
        pcall(settings.save)
        sfx("ding")
      end },
    { sep = true },
    { label = "Properties", action = function() openAbout() end },
  }
end

------------------------------------------------------------------------
-- Input handling
------------------------------------------------------------------------
local function isDouble(key)
  local t = os.epoch("utc")
  local d = (t - lastClick.t) < 500 and lastClick.key == key
  if d then lastClick = { t = 0 } else lastClick = { t = t, key = key } end
  return d
end

local function windowAt(mx, my)
  for i = #wins, 1, -1 do
    local w = wins[i]
    if not w.minimized and inRect(mx, my, w.x, w.y, w.w, w.h) then return w end
  end
end

local function sendMouse(w, e, b, mx, my)
  resume(w, { e, b, mx - w.x, my - w.y, n = 4 })
end

local function onClick(btn, mx, my)
  if menu then
    local i = menuHit(mx, my)
    if i then activateMenuItem(i) return end
    menu = nil
    return
  end

  if my == H then -- taskbar
    if mx <= 9 then openStartMenu() return end
    if mx >= W - 6 then
      msgBox("Date/Time Properties", clockText("%A, %d %B %Y") .. "\n" .. clockText("%H:%M:%S")
        .. "\nMinecraft time: " .. textutils.formatTime(os.time(), true)
        .. ", day " .. os.day(), "info")
      return
    end
    for _, b in ipairs(taskButtons()) do
      if mx >= b.x and mx < b.x + b.w then
        if focused == b.win and not b.win.minimized then
          b.win.minimized = true
          focused = topVisible()
          sfx("minimize")
        else
          if b.win.minimized then sfx("maximize") end
          focus(b.win)
        end
        return
      end
    end
    return
  end

  local w = windowAt(mx, my)
  if w then
    if focused ~= w then focus(w) end
    local rx, ry = mx - w.x + 1, my - w.y + 1
    if ry == 1 then -- title bar
      for _, b in ipairs(titleButtons(w)) do
        if rx == b[1] then
          if b[2] == "close" then closeWindow(w)
          elseif b[2] == "max" then toggleMax(w)
          elseif b[2] == "min" then w.minimized = true; focused = topVisible(); sfx("minimize") end
          return
        end
      end
      if btn == 1 then
        if isDouble(w) and w.resizable then toggleMax(w) return end
        if not w.maximized then drag = { win = w, mode = "move", ox = mx - w.x } end
      end
      return
    end
    if w.resizable and not w.maximized and rx == w.w and ry == w.h then
      drag = { win = w, mode = "resize" }
      return
    end
    if rx > 1 and rx < w.w and ry < w.h then
      mouseTarget = w
      sendMouse(w, "mouse_click", btn, mx, my)
    end
    return
  end

  -- desktop
  local hit
  for i in ipairs(icons) do
    local x, y = iconPos(i)
    if inRect(mx, my, x, y, 12, 3) then hit = i end
  end
  selIcon = hit
  if btn == 1 then
    if hit and isDouble("icon" .. hit) then icons[hit].open() end
  elseif btn == 2 then
    if hit then
      openMenu({ { label = "Open", action = icons[hit].open },
                 { sep = true },
                 { label = "Properties", action = function() openAbout() end } }, mx, my)
    else
      openMenu(desktopMenu(), mx, my)
    end
  end
end

local function onDrag(btn, mx, my)
  if drag then
    local w = drag.win
    if drag.mode == "move" then
      w.x = math.min(math.max(mx - drag.ox, 6 - w.w), W - 4)
      w.y = math.min(math.max(my, 1), H - 1)
      w.content.reposition(w.x + 1, w.y + 1)
    else
      local nw = math.max(w.minW, math.min(mx - w.x + 1, W - w.x + 1))
      local nh = math.max(w.minH, math.min(my - w.y + 1, H - w.y))
      if nw ~= w.w or nh ~= w.h then
        w.w, w.h = nw, nh
        applyGeometry(w)
        resume(w, { "term_resize", n = 1 })
      end
    end
  elseif mouseTarget and not mouseTarget.dead then
    sendMouse(mouseTarget, "mouse_drag", btn, mx, my)
  end
end

local function onResize()
  W, H = native.getSize()
  screen.reposition(1, 1, W, H)
  for _, w in ipairs(wins) do
    if w.maximized then
      w.x, w.y, w.w, w.h = 1, 1, W, H - 1
    else
      w.x = math.min(w.x, math.max(1, W - 4))
      w.y = math.min(w.y, H - 1)
    end
    applyGeometry(w)
  end
  menu = nil
end

local function handle(ev)
  local e = ev[1]
  if e == "mouse_click" then
    onClick(ev[2], ev[3], ev[4])
  elseif e == "mouse_drag" then
    onDrag(ev[2], ev[3], ev[4])
  elseif e == "mouse_up" then
    if drag then
      drag = nil
    elseif mouseTarget then
      local w = mouseTarget
      mouseTarget = nil
      if not w.dead then sendMouse(w, "mouse_up", ev[2], ev[3], ev[4]) end
    end
  elseif e == "mouse_scroll" then
    if menu then return end
    local w = windowAt(ev[3], ev[4])
    if w then
      local rx, ry = ev[3] - w.x + 1, ev[4] - w.y + 1
      if rx > 1 and rx < w.w and ry > 1 and ry < w.h then
        sendMouse(w, "mouse_scroll", ev[2], ev[3], ev[4])
      end
    end
  elseif e == "mouse_move" then -- CraftOS-PC only
    if menu and ev[3] then
      local i = menuHit(ev[3], ev[4])
      if i and not menu.items[i].sep then menu.sel = i end
    end
  elseif e == "key" or e == "char" or e == "key_up" or e == "paste" or e == "terminate" then
    if menu then
      if e == "key" then menuKey(ev[2]) end
      return
    end
    if focused and not focused.minimized then resume(focused, ev) end
  elseif e == "term_resize" then
    onResize()
    broadcast(ev)
  elseif e == "timer" and ev[2] == clockTimer then
    clockTimer = os.startTimer(1)
  elseif e == "timer" and soundTimers[ev[2]] then
    local list = soundTimers[ev[2]]
    soundTimers[ev[2]] = nil
    local spk = speaker()
    if spk then for _, n in ipairs(list) do note(spk, n) end end
  else
    broadcast(ev)
  end
end

------------------------------------------------------------------------
-- Apps
------------------------------------------------------------------------

-- Message box ---------------------------------------------------------
msgBox = function(title, text, kind)
  local maxw = math.max(10, math.min(34, W - 12))
  local lines = wrapText(text, maxw)
  local mw = 0
  for _, l in ipairs(lines) do mw = math.max(mw, #l) end
  local w = math.max(mw + 8, #title + 8, 18)
  local h = math.min(#lines + 6, H - 1)
  sfx(kind == "error" and "error" or "ding")
  launch(title, function()
    while true do
      local cw, ch = term.getSize()
      term.setBackgroundColor(colors.lightGray)
      term.clear()
      term.setCursorBlink(false)
      if kind == "error" then tput(2, 2, " X ", colors.white, colors.red)
      else tput(2, 2, " i ", colors.white, colors.blue) end
      for i, l in ipairs(lines) do tput(6, i + 1, l, colors.black, colors.lightGray) end
      local bx, by = math.floor((cw - 6) / 2) + 1, ch - 1
      button(bx, by, "  OK  ")
      local e, a, b, c = os.pullEvent()
      if e == "mouse_click" and c == by and b >= bx and b < bx + 6 then return end
      if e == "key" and (a == keys.enter or a == keys.space or a == keys.escape) then return end
    end
  end, { w = w, h = h, center = true, resizable = false, minimizable = false })
end

-- MS-DOS Prompt (real CraftOS shell) ------------------------------------
local function appDos(cmd)
  term.setBackgroundColor(colors.black)
  term.setTextColor(colors.white)
  term.clear()
  term.setCursorPos(1, 1)
  local env = { shell = parentShell }
  if cmd then
    api.setTitle("MS-DOS - " .. cmd)
    os.run(env, "/rom/programs/shell.lua", cmd)
    term.setTextColor(colors.yellow)
    term.setBackgroundColor(colors.black)
    print()
    write("[Finished - press any key to close]")
    os.pullEvent("key")
  else
    print("Craft95 MS-DOS Prompt. Type 'exit' to close.")
    os.run(env, "/rom/programs/shell.lua")
  end
end

-- Notepad ------------------------------------------------------------
local function appNotepad(path)
  local lines = { "" }
  local cx, cy, sx, sy = 1, 1, 0, 0
  local modified, status, ctrl = false, nil, false
  local mbar = { { label = "New" }, { label = "Open" }, { label = "Save" }, { label = "Save As" } }

  local function resolve(p) if parentShell then return parentShell.resolve(p) end return p end
  local function updTitle()
    api.setTitle((path and fs.getName(path) or "Untitled") .. (modified and "*" or "") .. " - Notepad")
  end
  local function load(p)
    lines = {}
    local f = fs.open(p, "r")
    if f then
      local l = f.readLine()
      while l do
        lines[#lines + 1] = (l:gsub("\t", "  "))
        l = f.readLine()
      end
      f.close()
    end
    if #lines == 0 then lines = { "" } end
    path = p
    cx, cy, sx, sy = 1, 1, 0, 0
    modified = false
    updTitle()
  end
  local function save(p)
    if fs.isReadOnly(p) then status = "Read-only!" return false end
    local f = fs.open(p, "w")
    if not f then status = "Cannot save!" return false end
    f.write(table.concat(lines, "\n"))
    f.close()
    path = p
    modified = false
    status = "Saved"
    updTitle()
    return true
  end
  local function prompt(msg, default)
    local w = term.getSize()
    tfill(1, 1, w, 1, colors.blue)
    tput(1, 1, msg, colors.white, colors.blue)
    term.setCursorBlink(true)
    return read(nil, nil, function(t)
      return fs.complete(t, parentShell and parentShell.dir() or "", true, true)
    end, default)
  end
  local function clampScroll()
    local w, h = term.getSize()
    local vh = h - 1
    if cx - sx > w then sx = cx - w elseif cx - sx < 1 then sx = cx - 1 end
    if cy - sy > vh then sy = cy - vh elseif cy - sy < 1 then sy = cy - 1 end
  end
  local function draw()
    clampScroll()
    local w, h = term.getSize()
    tfill(1, 1, w, 1, colors.lightGray)
    local x = 2
    for _, m in ipairs(mbar) do
      m.x = x
      tput(x, 1, m.label, colors.black, colors.lightGray)
      x = x + #m.label + 2
    end
    local st = status or ("Ln " .. cy .. ", Col " .. cx)
    if x + #st <= w then tput(w - #st, 1, st, colors.gray, colors.lightGray) end
    term.setBackgroundColor(colors.white)
    term.setTextColor(colors.black)
    for r = 2, h do
      term.setCursorPos(1, r)
      term.clearLine()
      local l = lines[sy + r - 1]
      if l then term.write(l:sub(sx + 1, sx + w)) end
    end
    term.setCursorPos(cx - sx, cy - sy + 1)
    term.setTextColor(colors.black)
    term.setCursorBlink(true)
  end
  local function insert(s)
    local l = lines[cy]
    lines[cy] = l:sub(1, cx - 1) .. s .. l:sub(cx)
    cx = cx + #s
    modified = true
  end
  local function saveAs()
    local p = prompt("Save as: ", path and ("/" .. path) or nil)
    if p and p ~= "" then save(resolve(p)) end
  end
  local actions = {
    ["New"] = function() lines = { "" }; path = nil; cx, cy, sx, sy = 1, 1, 0, 0; modified = false; updTitle() end,
    ["Open"] = function()
      local p = prompt("Open: ")
      if p and p ~= "" then
        p = resolve(p)
        if fs.exists(p) and not fs.isDir(p) then load(p) else status = "Not found" end
      end
    end,
    ["Save"] = function() if path then save(path) else saveAs() end end,
    ["Save As"] = saveAs,
  }

  if path then
    path = resolve(path)
    if fs.exists(path) and not fs.isDir(path) then load(path) else updTitle() end
  else
    updTitle()
  end

  while true do
    draw()
    local e, a, b, c = os.pullEvent()
    if e ~= "timer" then status = nil end
    local _, h = term.getSize()
    if e == "char" then
      insert(a)
    elseif e == "paste" then
      insert((a:gsub("[\r\n]", " ")))
    elseif e == "key" then
      if a == keys.leftCtrl or a == keys.rightCtrl then ctrl = true
      elseif ctrl and a == keys.s then actions["Save"]()
      elseif ctrl and a == keys.o then actions["Open"]()
      elseif ctrl and a == keys.n then actions["New"]()
      elseif a == keys.left then
        if cx > 1 then cx = cx - 1 elseif cy > 1 then cy = cy - 1; cx = #lines[cy] + 1 end
      elseif a == keys.right then
        if cx <= #lines[cy] then cx = cx + 1 elseif cy < #lines then cy = cy + 1; cx = 1 end
      elseif a == keys.up then
        if cy > 1 then cy = cy - 1; cx = math.min(cx, #lines[cy] + 1) end
      elseif a == keys.down then
        if cy < #lines then cy = cy + 1; cx = math.min(cx, #lines[cy] + 1) end
      elseif a == keys.pageUp then
        cy = math.max(1, cy - (h - 1)); cx = math.min(cx, #lines[cy] + 1)
      elseif a == keys.pageDown then
        cy = math.min(#lines, cy + (h - 1)); cx = math.min(cx, #lines[cy] + 1)
      elseif a == keys.home then cx = 1
      elseif a == keys["end"] then cx = #lines[cy] + 1
      elseif a == keys.tab then insert("  ")
      elseif a == keys.enter or a == keys.numPadEnter then
        local l = lines[cy]
        lines[cy] = l:sub(1, cx - 1)
        table.insert(lines, cy + 1, l:sub(cx))
        cy, cx = cy + 1, 1
        modified = true
      elseif a == keys.backspace then
        if cx > 1 then
          local l = lines[cy]
          lines[cy] = l:sub(1, cx - 2) .. l:sub(cx)
          cx = cx - 1
          modified = true
        elseif cy > 1 then
          cx = #lines[cy - 1] + 1
          lines[cy - 1] = lines[cy - 1] .. lines[cy]
          table.remove(lines, cy)
          cy = cy - 1
          modified = true
        end
      elseif a == keys.delete then
        local l = lines[cy]
        if cx <= #l then
          lines[cy] = l:sub(1, cx - 1) .. l:sub(cx + 1)
          modified = true
        elseif cy < #lines then
          lines[cy] = l .. lines[cy + 1]
          table.remove(lines, cy + 1)
          modified = true
        end
      end
      updTitle()
    elseif e == "key_up" then
      if a == keys.leftCtrl or a == keys.rightCtrl then ctrl = false end
    elseif e == "mouse_click" then
      if c == 1 then
        for _, m in ipairs(mbar) do
          if m.x and b >= m.x and b < m.x + #m.label then actions[m.label]() end
        end
      else
        cy = math.min(#lines, sy + c - 1)
        cx = math.min(#lines[cy] + 1, sx + b)
      end
    elseif e == "mouse_scroll" then
      sy = math.max(0, math.min(sy + a, #lines - 1))
      cy = math.max(sy + 1, math.min(cy, sy + h - 1, #lines))
      cx = math.min(cx, #lines[cy] + 1)
    end
  end
end

-- My Computer (explorer) ---------------------------------------------
local function appExplorer(start)
  local dir = start or ""
  local items, sel, scroll = {}, 1, 0
  local lastT, lastI = 0, nil
  local msg
  local tools = { { label = "Up" }, { label = "Open" }, { label = "Edit" }, { label = "New" }, { label = "Delete" } }

  local function full(it) return fs.combine(dir, it.name) end

  local function refresh()
    items = {}
    if dir ~= "" then items[1] = { name = "..", isDir = true, up = true } end
    local ok, list = pcall(fs.list, dir == "" and "/" or dir)
    if not ok then list = {} end
    table.sort(list, function(a, b) return a:lower() < b:lower() end)
    local files = {}
    for _, n in ipairs(list) do
      local p = fs.combine(dir, n)
      if fs.isDir(p) then items[#items + 1] = { name = n, isDir = true }
      else files[#files + 1] = { name = n, size = fs.getSize(p) } end
    end
    for _, f in ipairs(files) do items[#items + 1] = f end
    if sel > #items then sel = #items end
    if sel < 1 then sel = 1 end
    api.setTitle(dir == "" and "My Computer (C:)" or ("C:\\" .. dir:gsub("/", "\\")))
  end

  local function ensureVisible()
    local _, h = term.getSize()
    local lh = h - 3
    if sel <= scroll then scroll = sel - 1 elseif sel > scroll + lh then scroll = sel - lh end
    if scroll < 0 then scroll = 0 end
  end

  local function draw()
    local w, h = term.getSize()
    term.setCursorBlink(false)
    tfill(1, 1, w, 1, colors.lightGray)
    local x = 1
    for _, t in ipairs(tools) do
      t.x = x
      tput(x, 1, " " .. t.label .. " ", colors.black, colors.lightGray)
      x = x + #t.label + 2
      tput(x, 1, "\149", colors.gray, colors.lightGray)
      x = x + 1
    end
    tfill(1, 2, w, 1, colors.white)
    tput(1, 2, "Address", colors.black, colors.lightGray)
    tput(9, 2, fit("C:\\" .. (dir:gsub("/", "\\")), w - 9), colors.black, colors.white)
    local lh = h - 3
    for r = 1, lh do
      local i = scroll + r
      local it = items[i]
      local y = r + 2
      tfill(1, y, w, 1, colors.white)
      if it then
        local ic, icf, icb
        if it.isDir then ic, icf, icb = "\143", colors.orange, colors.yellow
        elseif it.name:match("%.lua$") then ic, icf, icb = ">", colors.white, colors.blue
        else ic, icf, icb = "\140", colors.gray, colors.lightGray end
        tput(2, y, ic, icf, icb)
        local fg, bg = colors.black, colors.white
        if i == sel then fg, bg = colors.white, colors.blue end
        local size = it.isDir and (it.up and "" or "<DIR>") or fmtSize(it.size)
        tput(4, y, fit(it.name, w - #size - 5), fg, bg)
        tput(w - #size, y, size, colors.gray, colors.white)
      end
    end
    tfill(1, h, w, 1, colors.lightGray)
    local left = msg or (#items - (dir ~= "" and 1 or 0)) .. " object(s)"
    local ok, free = pcall(fs.getFreeSpace, dir == "" and "/" or dir)
    local right = ok and (fmtSize(free) .. " free") or ""
    tput(2, h, fit(left, w - #right - 3), colors.black, colors.lightGray)
    if #left + #right + 3 <= w then tput(w - #right, h, right, colors.black, colors.lightGray) end
  end

  local function statusInput(text)
    local w, h = term.getSize()
    tfill(1, h, w, 1, colors.white)
    tput(1, h, text, colors.black, colors.white)
    term.setCursorBlink(true)
    local s = read()
    term.setCursorBlink(false)
    return s
  end

  local function activate(it)
    if not it then return end
    if it.up then
      dir = fs.getDir(dir)
      if dir == ".." then dir = "" end
      sel, scroll = 1, 0
      refresh()
      return
    end
    local p = full(it)
    if it.isDir then
      dir = p
      sel, scroll = 1, 0
      refresh()
    elseif p:match("%.lua$") then
      openDos("/" .. p)
    else
      openNotepad("/" .. p)
    end
  end

  local toolActions = {
    Up = function() if dir ~= "" then activate({ up = true }) end end,
    Open = function() activate(items[sel]) end,
    Edit = function()
      local it = items[sel]
      if it and not it.isDir then openNotepad("/" .. full(it)) end
    end,
    New = function()
      local name = statusInput("New folder: ")
      if name and name ~= "" then
        local ok, err = pcall(fs.makeDir, fs.combine(dir, name))
        msg = ok and "Folder created" or tostring(err)
        refresh()
      end
    end,
    Delete = function()
      local it = items[sel]
      if not it or it.up then return end
      local a = statusInput("Delete " .. it.name .. "? (y/n) ")
      if a and a:lower():sub(1, 1) == "y" then
        local ok, err = pcall(fs.delete, full(it))
        msg = ok and "Deleted" or tostring(err)
        refresh()
      end
    end,
  }

  refresh()
  while true do
    ensureVisible()
    draw()
    local e, a, b, c = os.pullEvent()
    local _, h = term.getSize()
    if e ~= "timer" then msg = nil end
    if e == "mouse_click" then
      if c == 1 then
        for _, t in ipairs(tools) do
          if b >= t.x and b <= t.x + #t.label + 1 then toolActions[t.label]() end
        end
      elseif c >= 3 and c < h then
        local i = scroll + c - 2
        if items[i] then
          local now = os.epoch("utc")
          if a == 1 and lastI == i and now - lastT < 500 then
            lastI = nil
            activate(items[i])
          else
            sel, lastI, lastT = i, i, now
          end
        end
      end
    elseif e == "mouse_scroll" then
      local _, hh = term.getSize()
      scroll = math.max(0, math.min(scroll + a, #items - (hh - 3)))
      sel = math.max(scroll + 1, math.min(sel, scroll + hh - 3))
    elseif e == "key" then
      if a == keys.up and sel > 1 then sel = sel - 1
      elseif a == keys.down and sel < #items then sel = sel + 1
      elseif a == keys.enter then activate(items[sel])
      elseif a == keys.backspace then toolActions.Up()
      elseif a == keys.delete then toolActions.Delete()
      elseif a == keys.f5 then refresh() end
    elseif e == "disk" or e == "disk_eject" then
      refresh()
    end
  end
end

-- Calculator -----------------------------------------------------------
local function appCalc()
  local disp, acc, op, fresh = "0", nil, nil, true
  local grid = {
    { "C", "<", "%", "/" },
    { "7", "8", "9", "*" },
    { "4", "5", "6", "-" },
    { "1", "2", "3", "+" },
    { "0", ".", "\177", "=" },
  }
  local btns = {}
  local function fmt(n)
    if n ~= n or n == math.huge or n == -math.huge then return "Error" end
    if n == math.floor(n) and math.abs(n) < 1e15 then return string.format("%.0f", n) end
    return string.format("%.10g", n)
  end
  local function calc(a, o, b)
    if o == "+" then return a + b
    elseif o == "-" then return a - b
    elseif o == "*" then return a * b
    elseif o == "/" then if b == 0 then return 0 / 0 end return a / b end
    return b
  end
  local function press(k)
    if disp == "Error" then disp, acc, op, fresh = "0", nil, nil, true end
    if k:match("^%d$") then
      if fresh then disp = k; fresh = false
      elseif #disp < 15 then disp = (disp == "0") and k or disp .. k end
    elseif k == "." then
      if fresh then disp = "0."; fresh = false
      elseif not disp:find("%.") then disp = disp .. "." end
    elseif k == "C" then
      disp, acc, op, fresh = "0", nil, nil, true
    elseif k == "<" then
      if not fresh then
        disp = disp:sub(1, -2)
        if disp == "" or disp == "-" then disp = "0" end
      end
    elseif k == "\177" then
      if disp:sub(1, 1) == "-" then disp = disp:sub(2) elseif disp ~= "0" then disp = "-" .. disp end
    elseif k == "%" then
      local v = tonumber(disp) or 0
      v = acc and (acc * v / 100) or (v / 100)
      disp, fresh = fmt(v), true
    elseif k == "=" then
      if op and acc then
        disp = fmt(calc(acc, op, tonumber(disp) or 0))
        acc, op = nil, nil
      end
      fresh = true
    else
      local v = tonumber(disp) or 0
      if op and acc and not fresh then
        v = calc(acc, op, v)
        disp = fmt(v)
      end
      acc, op, fresh = v, k, true
    end
  end
  local function draw()
    term.setBackgroundColor(colors.lightGray)
    term.clear()
    term.setCursorBlink(false)
    tfill(2, 2, 19, 1, colors.white)
    local d = disp
    if #d > 16 then d = d:sub(1, 16) end
    tput(20 - #d, 2, d, colors.black, colors.white)
    if op then tput(2, 2, op, colors.gray, colors.white) end
    btns = {}
    for r, row in ipairs(grid) do
      for col, k in ipairs(row) do
        local x, y = 2 + (col - 1) * 5, 2 + r * 2
        local fg = (k:match("[%d%.]") or k == "\177") and colors.blue or colors.red
        button(x, y, " " .. k .. " ", fg)
        btns[#btns + 1] = { x = x, y = y, k = k }
      end
    end
  end
  local charMap = { c = "C", C = "C", ["="] = "=", ["+"] = "+", ["-"] = "-", ["*"] = "*",
                    ["/"] = "/", ["%"] = "%", ["."] = ".", [","] = "." }
  while true do
    draw()
    local e, a, b, c = os.pullEvent()
    if e == "mouse_click" then
      for _, bt in ipairs(btns) do
        if c == bt.y and b >= bt.x and b <= bt.x + 2 then press(bt.k) end
      end
    elseif e == "char" then
      if a:match("%d") then press(a) elseif charMap[a] then press(charMap[a]) end
    elseif e == "key" then
      if a == keys.enter or a == keys.numPadEnter then press("=")
      elseif a == keys.backspace then press("<")
      elseif a == keys.delete then press("C") end
    end
  end
end

-- Minesweeper ----------------------------------------------------------
local function appMines()
  local N, M = 9, 10
  local cells, state, first, flags, revealed, t0, elapsed, tmr
  local numCol = { colors.blue, colors.green, colors.red, colors.purple,
                   colors.brown, colors.cyan, colors.black, colors.gray }
  local function reset()
    cells = {}
    for y = 1, N do
      cells[y] = {}
      for x = 1, N do cells[y][x] = { mine = false, open = false, flag = false, n = 0 } end
    end
    state, first, flags, revealed, t0, elapsed, tmr = "play", true, 0, 0, nil, 0, nil
  end
  local function place(sx, sy)
    local placed = 0
    while placed < M do
      local x, y = math.random(N), math.random(N)
      if not cells[y][x].mine and (math.abs(x - sx) > 1 or math.abs(y - sy) > 1) then
        cells[y][x].mine = true
        placed = placed + 1
      end
    end
    for y = 1, N do
      for x = 1, N do
        local n = 0
        for dy = -1, 1 do
          for dx = -1, 1 do
            local r = cells[y + dy]
            if r and r[x + dx] and r[x + dx].mine then n = n + 1 end
          end
        end
        cells[y][x].n = n
      end
    end
  end
  local function open(x, y)
    local stack = { { x, y } }
    while #stack > 0 do
      local p = table.remove(stack)
      local row = cells[p[2]]
      local c = row and row[p[1]]
      if c and not c.open and not c.flag then
        c.open = true
        revealed = revealed + 1
        if c.mine then c.boom = true; state = "lost" return end
        if c.n == 0 then
          for dy = -1, 1 do
            for dx = -1, 1 do
              if dx ~= 0 or dy ~= 0 then stack[#stack + 1] = { p[1] + dx, p[2] + dy } end
            end
          end
        end
      end
    end
    if revealed == N * N - M then
      state = "won"
      flags = M
      for yy = 1, N do for xx = 1, N do
        if cells[yy][xx].mine then cells[yy][xx].flag = true end
      end end
    end
  end
  local function draw()
    term.setBackgroundColor(colors.lightGray)
    term.clear()
    term.setCursorBlink(false)
    tput(2, 1, string.format("%03d", math.max(-99, M - flags)), colors.red, colors.black)
    local face = (state == "lost" and ":(") or (state == "won" and "B)") or ":)"
    tput(10, 1, face, colors.black, colors.yellow)
    tput(17, 1, string.format("%03d", math.min(999, elapsed)), colors.red, colors.black)
    for y = 1, N do
      for x = 1, N do
        local c = cells[y][x]
        term.setCursorPos(2 + (x - 1) * 2, y + 1)
        if c.open then
          if c.mine then term.blit("\7 ", "ff", c.boom and "ee" or "88")
          elseif c.n > 0 then term.blit(tostring(c.n) .. " ", toBlit[numCol[c.n]] .. "f", "88")
          else term.blit("  ", "ff", "88") end
        elseif c.flag then
          if state == "lost" and not c.mine then term.blit("x\149", "e8", "87")
          else term.blit("\16\149", "e8", "87") end
        elseif state == "lost" and c.mine then
          term.blit("\7\149", "f8", "87")
        else
          term.blit("\149\149", "08", "87")
        end
      end
    end
  end
  reset()
  while true do
    draw()
    local e, a, b, c = os.pullEvent()
    if e == "mouse_click" then
      if c == 1 and b >= 10 and b <= 11 then
        reset()
      elseif state == "play" and c >= 2 and c <= N + 1 and b >= 2 and b <= 2 * N + 1 then
        local x, y = math.floor((b - 2) / 2) + 1, c - 1
        local cell = cells[y][x]
        if a == 1 and not cell.flag then
          if first then
            place(x, y)
            first = false
            t0 = os.epoch("utc")
            tmr = os.startTimer(1)
          end
          open(x, y)
          if state == "lost" then sfx("boom")
          elseif state == "won" then sfx("win")
          else sfx("click") end
        elseif a == 2 and not cell.open then
          cell.flag = not cell.flag
          flags = flags + (cell.flag and 1 or -1)
          sfx("click")
        end
      end
    elseif e == "timer" and a == tmr then
      if state == "play" then
        elapsed = math.floor((os.epoch("utc") - t0) / 1000)
        tmr = os.startTimer(1)
      end
    elseif e == "key" and a == keys.f2 then
      reset()
    end
  end
end

-- Run dialog -----------------------------------------------------------
local function appRun()
  local text = ""
  local okX, cancelX, by
  local function go()
    if text == "" then return end
    local first = text:match("^%S+") or text
    local prog = parentShell and parentShell.resolveProgram(first)
    local p = parentShell and parentShell.resolve(first) or first
    if prog then openDos(text)
    elseif fs.isDir(p) then openExplorer(p)
    elseif fs.exists(p) then openNotepad("/" .. p)
    else openDos(text) end
  end
  while true do
    local w, h = term.getSize()
    term.setBackgroundColor(colors.lightGray)
    term.clear()
    tput(2, 2, " \26 ", colors.white, colors.green)
    tput(6, 2, "Type the name of a program,", colors.black, colors.lightGray)
    tput(6, 3, "folder or file to open.", colors.black, colors.lightGray)
    tput(2, 5, "Open:", colors.black, colors.lightGray)
    local fw = w - 9
    tfill(8, 5, fw, 1, colors.white)
    local shown = #text >= fw and text:sub(-(fw - 1)) or text
    tput(8, 5, shown, colors.black, colors.white)
    by = h - 1
    okX, cancelX = w - 18, w - 9
    button(okX, by, "  OK  ")
    button(cancelX, by, "Cancel")
    term.setCursorPos(8 + #shown, 5)
    term.setTextColor(colors.black)
    term.setCursorBlink(true)
    local e, a, b, c = os.pullEvent()
    if e == "char" then text = text .. a
    elseif e == "paste" then text = text .. a
    elseif e == "key" then
      if a == keys.backspace then text = text:sub(1, -2)
      elseif a == keys.enter or a == keys.numPadEnter then go() return
      elseif a == keys.escape then return end
    elseif e == "mouse_click" and c == by then
      if b >= okX and b < okX + 6 then go() return end
      if b >= cancelX and b < cancelX + 6 then return end
    end
  end
end

-- Shut Down dialog ------------------------------------------------------
local function appShutdown()
  local opts = {
    { "Shut down the computer?", "shutdown" },
    { "Restart the computer?", "reboot" },
    { "Exit to CraftOS prompt?", "exit" },
  }
  local sel = 1
  while true do
    local _, h = term.getSize()
    term.setBackgroundColor(colors.lightGray)
    term.clear()
    term.setCursorBlink(false)
    term.setCursorPos(2, 2); term.blit("    ", "0000", "8bb8")
    term.setCursorPos(2, 3); term.blit("\143\143\143\143", "7777", "8888")
    tput(8, 2, "Are you sure you want to:", colors.black, colors.lightGray)
    for i, o in ipairs(opts) do
      tput(8, 3 + i, i == sel and "\7" or " ", colors.black, colors.white)
      tput(10, 3 + i, o[1], colors.black, colors.lightGray)
    end
    local by = h - 1
    button(9, by, " Yes ")
    button(17, by, "  No  ")
    local e, a, b, c = os.pullEvent()
    if e == "mouse_click" then
      if c >= 4 and c <= 3 + #opts and b >= 8 then sel = c - 3
      elseif c == by and b >= 9 and b < 14 then exitMode = opts[sel][2]; running = false return
      elseif c == by and b >= 17 and b < 23 then return end
    elseif e == "key" then
      if a == keys.up then sel = math.max(1, sel - 1)
      elseif a == keys.down then sel = math.min(#opts, sel + 1)
      elseif a == keys.enter then exitMode = opts[sel][2]; running = false return
      elseif a == keys.escape then return end
    end
  end
end

------------------------------------------------------------------------
-- Launchers and desktop icons
------------------------------------------------------------------------
openExplorer = function(p) launch("My Computer", appExplorer, { w = 38, h = 14, minW = 24, minH = 7 }, p or "") end
openDos      = function(cmd) launch("MS-DOS Prompt", appDos, { w = 43, h = 15, minW = 20 }, cmd) end
openNotepad  = function(p) launch("Notepad", appNotepad, { w = 40, h = 14, minW = 24, minH = 5 }, p) end
openCalc     = function() launch("Calculator", appCalc, { w = 23, h = 15, resizable = false }) end
openMines    = function() launch("Minesweeper", appMines, { w = 22, h = 12, resizable = false }) end
openRun      = function() launch("Run", appRun, { w = 40, h = 10, center = true, resizable = false, minimizable = false }) end
openShutdown = function() launch("Shut Down Craft95", appShutdown, { w = 36, h = 11, center = true, resizable = false, minimizable = false }) end
openAbout    = function()
  local free = fs.getFreeSpace("/")
  msgBox("About Craft95",
    "Craft95 v" .. VERSION .. "\nA Windows 95 style shell for " .. os.version()
    .. "\n\nComputer ID: " .. os.getComputerID()
    .. (os.getComputerLabel() and ("\nLabel: " .. os.getComputerLabel()) or "")
    .. "\nFree space: " .. fmtSize(free)
    .. "\nSound: " .. (not soundOn and "off" or (peripheral.find("speaker") and "on" or "no speaker")), "info")
end

icons = {
  { label = "My Computer", open = function() openExplorer("") end,
    art = { { "    ", "0000", "8bb8" }, { "\143\143\143\143", "7777", "----" } } },
  { label = "MS-DOS", open = function() openDos() end,
    art = { { "C:\\_", "0000", "ffff" }, { "\143\143\143\143", "7777", "----" } } },
  { label = "Notepad", open = function() openNotepad() end,
    art = { { "\140\140\140\140", "8888", "0000" }, { "\140\140\140\140", "8888", "0000" } } },
  { label = "Calculator", open = function() openCalc() end,
    art = { { " 42 ", "ffff", "5555" }, { "+-*/", "eeee", "8888" } } },
  { label = "Minesweeper", open = function() openMines() end,
    art = { { "\16 \7 ", "e0f0", "8888" }, { " 1 2", "0b0d", "0000" } } },
}

------------------------------------------------------------------------
-- Boot / shutdown screens
------------------------------------------------------------------------
local function logo(t, x, y)
  t.setCursorPos(x, y);     t.blit("    ", "0000", "eedd")
  t.setCursorPos(x, y + 1); t.blit("    ", "0000", "bb44")
end

local function centered(t, y, s, fg, bg)
  t.setCursorPos(math.floor((W - #s) / 2) + 1, y)
  t.setTextColor(fg)
  t.setBackgroundColor(bg)
  t.write(s)
end

local function splash()
  native.setBackgroundColor(colors.lightBlue)
  native.clear()
  native.setCursorBlink(false)
  local cy = math.floor(H / 2) - 2
  logo(native, math.floor(W / 2) - 1, cy)
  centered(native, cy + 3, "Craft95", colors.white, colors.lightBlue)
  centered(native, cy + 5, "Starting Craft95...", colors.blue, colors.lightBlue)
  centered(native, H, os.version(), colors.blue, colors.lightBlue)
  local t = sfxSync("startup")
  sleep(math.max(0.3, 1.6 - t))
end

local function goodbye()
  native.setBackgroundColor(colors.lightBlue)
  native.clear()
  native.setCursorBlink(false)
  local cy = math.floor(H / 2) - 2
  logo(native, math.floor(W / 2) - 1, cy)
  centered(native, cy + 4, "Craft95 is shutting down...", colors.white, colors.lightBlue)
  sfxSync("shutdown")
  sleep(0.6)
end

------------------------------------------------------------------------
-- Main
------------------------------------------------------------------------
local ok, err = pcall(function()
  splash()
  clockTimer = os.startTimer(1)
  draw()
  while running do
    local ev = table.pack(os.pullEventRaw())
    handle(ev)
    if running then draw() end
  end
end)

for i = 0, 15 do
  native.setPaletteColour(2 ^ i, term.nativePaletteColour(2 ^ i))
end
native.setCursorBlink(true)

if not ok then
  native.setBackgroundColor(colors.blue)
  native.setTextColor(colors.white)
  native.clear()
  native.setCursorPos(1, 1)
  print("Craft95 has performed an illegal operation\nand will be shut down.\n")
  print(tostring(err))
  native.setBackgroundColor(colors.black)
  print()
  return
end

if exitMode == "shutdown" then
  goodbye()
  native.setBackgroundColor(colors.black)
  native.clear()
  centered(native, math.floor(H / 2), "It's now safe to turn off", colors.orange, colors.black)
  centered(native, math.floor(H / 2) + 1, "your computer.", colors.orange, colors.black)
  sleep(2)
  os.shutdown()
elseif exitMode == "reboot" then
  goodbye()
  os.reboot()
else
  native.setBackgroundColor(colors.black)
  native.setTextColor(colors.yellow)
  native.clear()
  native.setCursorPos(1, 1)
  print("Thanks for using Craft95!")
  native.setTextColor(colors.white)
end
