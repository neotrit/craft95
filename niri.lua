-- niri.lua - scrollable-tiling window manager for CC:Tweaked
-- Inspired by niri (https://github.com/YaLTeR/niri). Mod key = Alt.
--
-- Usage:  niri            start the window manager
--         niri --help     short help
-- Config: /.config/niri.lua (created on first run)

local VERSION = "0.1.0"
local CONFIG_PATH = "/.config/niri.lua"

local tArgs = { ... }
local parentShell = shell
local native = term.current()
local W, H = native.getSize()
local COLOR = native.isColour()

if tArgs[1] == "--help" or tArgs[1] == "-h" then
  print("niri " .. VERSION .. " - scrollable tiling for CraftOS")
  print("Mod = Alt. Alt+Shift+/ shows all hotkeys.")
  print("Alt+T terminal, Alt+D launcher, Alt+Q close,")
  print("Alt+Shift+E exit. Config: " .. CONFIG_PATH)
  return
end

------------------------------------------------------------------ utils
local function clamp(v, lo, hi)
  if v < lo then return lo elseif v > hi then return hi end
  return v
end

local function pad(s, w, ch)
  ch = ch or " "
  if w <= 0 then return "" end
  if #s >= w then return s:sub(1, w) end
  return s .. string.rep(ch, w - #s)
end

local function deepcopy(t)
  if type(t) ~= "table" then return t end
  local r = {}
  for k, v in pairs(t) do r[k] = deepcopy(v) end
  return r
end

local function isArray(t) return type(t) == "table" and t[1] ~= nil end

local function merge(dst, src)
  for k, v in pairs(src) do
    if type(v) == "table" and type(dst[k]) == "table" and not isArray(v) and not isArray(dst[k]) then
      merge(dst[k], v)
    else
      dst[k] = v
    end
  end
end

------------------------------------------------------------------ defaults
local DEFAULT = {
  gap = 1,
  bar = true,
  clock = "ingame",            -- "ingame" | "local" | false
  animations = true,
  anim_speed = 0.5,
  center_focused_column = "never", -- "never" | "always" | "on-overflow"
  default_column_width = 1 / 2,
  preset_column_widths = { 1 / 3, 1 / 2, 2 / 3 },
  preset_window_heights = { 1 / 3, 1 / 2, 2 / 3 },
  terminal = "shell",
  spawn_at_startup = { "shell" },
  hotkey_overlay_at_startup = true,
  colors = {
    background = colors.black,
    active_title_bg = colors.lightBlue, active_title_fg = colors.black,
    inactive_title_bg = colors.gray, inactive_title_fg = colors.lightGray,
    active_fill = " ", inactive_fill = " ",
    bar_bg = colors.black, bar_fg = colors.white, bar_dim = colors.gray,
    bar_active_bg = colors.lightBlue, bar_active_fg = colors.black,
    overlay_bg = colors.gray, overlay_fg = colors.white,
    overlay_key = colors.yellow, overlay_title = colors.lightBlue,
    sel_bg = colors.lightBlue, sel_fg = colors.black,
  },
  -- basic (black & white) computers: only white and black are used
  bw_colors = {
    background = colors.black,
    active_title_bg = colors.white, active_title_fg = colors.black,
    inactive_title_bg = colors.black, inactive_title_fg = colors.white,
    active_fill = " ", inactive_fill = "-",
    bar_bg = colors.black, bar_fg = colors.white, bar_dim = colors.white,
    bar_active_bg = colors.white, bar_active_fg = colors.black,
    overlay_bg = colors.white, overlay_fg = colors.black,
    overlay_key = colors.black, overlay_title = colors.black,
    sel_bg = colors.black, sel_fg = colors.white,
  },
}

-- niri's default binds, Mod = Alt
local DEFAULT_BINDS = {
  { "Mod+Shift+Slash", "show-hotkey-overlay" },
  { "Mod+T", "spawn-terminal" },
  { "Mod+D", "launcher" },
  { "Mod+O", "toggle-overview" },
  { "Mod+Q", "close-window" },

  { "Mod+Left", "focus-column-left" },
  { "Mod+Down", "focus-window-down" },
  { "Mod+Up", "focus-window-up" },
  { "Mod+Right", "focus-column-right" },
  { "Mod+H", "focus-column-left" },
  { "Mod+J", "focus-window-down" },
  { "Mod+K", "focus-window-up" },
  { "Mod+L", "focus-column-right" },

  { "Mod+Ctrl+Left", "move-column-left" },
  { "Mod+Ctrl+Down", "move-window-down" },
  { "Mod+Ctrl+Up", "move-window-up" },
  { "Mod+Ctrl+Right", "move-column-right" },
  { "Mod+Ctrl+H", "move-column-left" },
  { "Mod+Ctrl+J", "move-window-down" },
  { "Mod+Ctrl+K", "move-window-up" },
  { "Mod+Ctrl+L", "move-column-right" },

  { "Mod+Home", "focus-column-first" },
  { "Mod+End", "focus-column-last" },
  { "Mod+Ctrl+Home", "move-column-to-first" },
  { "Mod+Ctrl+End", "move-column-to-last" },

  { "Mod+Page_Down", "focus-workspace-down" },
  { "Mod+Page_Up", "focus-workspace-up" },
  { "Mod+U", "focus-workspace-down" },
  { "Mod+I", "focus-workspace-up" },
  { "Mod+Ctrl+Page_Down", "move-column-to-workspace-down" },
  { "Mod+Ctrl+Page_Up", "move-column-to-workspace-up" },
  { "Mod+Ctrl+U", "move-column-to-workspace-down" },
  { "Mod+Ctrl+I", "move-column-to-workspace-up" },
  { "Mod+Shift+Page_Down", "move-workspace-down" },
  { "Mod+Shift+Page_Up", "move-workspace-up" },
  { "Mod+Shift+U", "move-workspace-down" },
  { "Mod+Shift+I", "move-workspace-up" },

  { "Mod+WheelScrollDown", "focus-workspace-down" },
  { "Mod+WheelScrollUp", "focus-workspace-up" },
  { "Mod+Ctrl+WheelScrollDown", "move-column-to-workspace-down" },
  { "Mod+Ctrl+WheelScrollUp", "move-column-to-workspace-up" },
  { "Mod+Shift+WheelScrollDown", "focus-column-right" },
  { "Mod+Shift+WheelScrollUp", "focus-column-left" },
  { "Mod+Ctrl+Shift+WheelScrollDown", "move-column-right" },
  { "Mod+Ctrl+Shift+WheelScrollUp", "move-column-left" },

  { "Mod+BracketLeft", "consume-or-expel-window-left" },
  { "Mod+BracketRight", "consume-or-expel-window-right" },
  { "Mod+Comma", "consume-window-into-column" },
  { "Mod+Period", "expel-window-from-column" },

  { "Mod+R", "switch-preset-column-width" },
  { "Mod+Shift+R", "switch-preset-window-height" },
  { "Mod+Ctrl+R", "reset-window-height" },
  { "Mod+F", "maximize-column" },
  { "Mod+Shift+F", "fullscreen-window" },
  { "Mod+Ctrl+F", "expand-column-to-available-width" },
  { "Mod+C", "center-column" },
  { "Mod+Ctrl+C", "center-visible-columns" },
  { "Mod+Minus", "set-column-width", "-10%" },
  { "Mod+Equal", "set-column-width", "+10%" },
  { "Mod+Shift+Minus", "set-window-height", "-10%" },
  { "Mod+Shift+Equal", "set-window-height", "+10%" },

  { "Mod+V", "toggle-window-floating" },
  { "Mod+Shift+V", "switch-focus-between-floating-and-tiling" },
  { "Mod+W", "toggle-column-tabbed-display" },

  { "Mod+Escape", "toggle-keyboard-shortcuts-inhibit" },
  { "Mod+Shift+E", "quit" },
  { "Ctrl+Alt+Delete", "quit" },
  { "Mod+Shift+P", "power-off-monitors" },
}
for i = 1, 9 do
  DEFAULT_BINDS[#DEFAULT_BINDS + 1] = { "Mod+" .. i, "focus-workspace", i }
end
for i = 1, 9 do
  DEFAULT_BINDS[#DEFAULT_BINDS + 1] = { "Mod+Ctrl+" .. i, "move-column-to-workspace", i }
end

local DESC = {
  ["show-hotkey-overlay"] = "Show important hotkeys",
  ["spawn-terminal"] = "Open a terminal",
  ["spawn"] = "Run",
  ["launcher"] = "Run an application",
  ["toggle-overview"] = "Open the overview",
  ["close-window"] = "Close focused window",
  ["focus-column-left"] = "Focus column left",
  ["focus-column-right"] = "Focus column right",
  ["focus-window-down"] = "Focus window down",
  ["focus-window-up"] = "Focus window up",
  ["move-column-left"] = "Move column left",
  ["move-column-right"] = "Move column right",
  ["move-window-down"] = "Move window down",
  ["move-window-up"] = "Move window up",
  ["focus-column-first"] = "Focus first column",
  ["focus-column-last"] = "Focus last column",
  ["move-column-to-first"] = "Move column to start",
  ["move-column-to-last"] = "Move column to end",
  ["focus-workspace-down"] = "Workspace down",
  ["focus-workspace-up"] = "Workspace up",
  ["move-column-to-workspace-down"] = "Move column to ws down",
  ["move-column-to-workspace-up"] = "Move column to ws up",
  ["move-workspace-down"] = "Move workspace down",
  ["move-workspace-up"] = "Move workspace up",
  ["focus-workspace"] = "Focus workspace N",
  ["move-column-to-workspace"] = "Move column to ws N",
  ["consume-or-expel-window-left"] = "Consume/expel left",
  ["consume-or-expel-window-right"] = "Consume/expel right",
  ["consume-window-into-column"] = "Consume window into col",
  ["expel-window-from-column"] = "Expel window from col",
  ["switch-preset-column-width"] = "Cycle column width",
  ["switch-preset-window-height"] = "Cycle window height",
  ["reset-window-height"] = "Reset window heights",
  ["maximize-column"] = "Maximize column",
  ["fullscreen-window"] = "Fullscreen window",
  ["expand-column-to-available-width"] = "Expand column to fill",
  ["center-column"] = "Center column",
  ["center-visible-columns"] = "Center visible columns",
  ["set-column-width"] = "Column width",
  ["set-window-height"] = "Window height",
  ["toggle-window-floating"] = "Toggle floating",
  ["switch-focus-between-floating-and-tiling"] = "Focus floating/tiling",
  ["toggle-column-tabbed-display"] = "Toggle tabbed column",
  ["toggle-keyboard-shortcuts-inhibit"] = "Inhibit shortcuts",
  ["quit"] = "Exit niri",
  ["power-off-monitors"] = "Turn screen off",
}

local CONFIG_TEMPLATE = [==[
-- niri for CraftOS: configuration. Plain Lua, must return a table.
-- Delete this file to get the defaults back. Mod = Alt.
return {
  -- gap between columns in characters (0 or 1)
  gap = 1,
  -- top bar with workspaces, focused window and clock
  bar = true,
  -- "ingame", "local" or false
  clock = "ingame",
  animations = true,
  -- "never" | "always" | "on-overflow"
  center_focused_column = "never",
  default_column_width = 1/2,
  preset_column_widths = { 1/3, 1/2, 2/3 },
  preset_window_heights = { 1/3, 1/2, 2/3 },
  terminal = "shell",
  spawn_at_startup = { "shell" },
  hotkey_overlay_at_startup = true,

  -- Advanced (colour) computers
  colors = {
    -- active_title_bg = colors.lightBlue,
    -- inactive_title_bg = colors.gray,
  },
  -- basic (black & white) computers: use only colors.white / colors.black
  bw_colors = {},

  -- Add or override binds. false removes a bind.
  -- Actions use niri's names, e.g. "focus-column-left".
  binds = {
    -- ["Mod+E"] = { "spawn", "edit startup.lua" },
    -- ["Mod+Q"] = false,
  },
}
]==]

------------------------------------------------------------------ key combos
local KEYNAMES = {
  page_up = "pageUp", pageup = "pageUp", page_down = "pageDown", pagedown = "pageDown",
  bracketleft = "leftBracket", bracketright = "rightBracket",
  equal = "equals", ["return"] = "enter", del = "delete",
  ["0"] = "zero", ["1"] = "one", ["2"] = "two", ["3"] = "three", ["4"] = "four",
  ["5"] = "five", ["6"] = "six", ["7"] = "seven", ["8"] = "eight", ["9"] = "nine",
  wheelscrolldown = "WHEEL_DOWN", wheelscrollup = "WHEEL_UP",
}

local function parseCombo(s)
  local m, c, sh, key = false, false, false, nil
  for part in tostring(s):gmatch("[^+]+") do
    local l = part:lower()
    if l == "mod" or l == "alt" or l == "super" then m = true
    elseif l == "ctrl" or l == "control" then c = true
    elseif l == "shift" then sh = true
    else key = l end
  end
  if not key then return nil end
  local name = KEYNAMES[key] or key
  local code
  if name == "WHEEL_DOWN" or name == "WHEEL_UP" then code = name
  else code = keys[name] end
  if type(code) ~= "number" and type(code) ~= "string" then return nil end
  return (m and "M" or "") .. (c and "C" or "") .. (sh and "S" or "") .. ":" .. tostring(code)
end

local PRETTY = {
  mod = "Alt", page_down = "PgDn", page_up = "PgUp", bracketleft = "[", bracketright = "]",
  comma = ",", period = ".", minus = "-", equal = "=", slash = "/",
  ["return"] = "Enter", delete = "Del", escape = "Esc",
}
local function prettyCombo(s)
  local out = {}
  for part in s:gmatch("[^+]+") do out[#out + 1] = PRETTY[part:lower()] or part end
  return table.concat(out, "+")
end

------------------------------------------------------------------ state
local cfg
local screen
local procs, procList, nextId = {}, {}, 1
local current = nil
local workspaces, cur = {}, 1
local mods = { alt = false, ctrl = false, shift = false }
local swallowChar = false
local running = true
local dirty, floatDirty = true, false
local mode = nil -- nil | "overview" | "hotkeys" | "confirm" | "launcher" | "blank"
local inhibit = false
local animTimer, clockTimer = nil, nil
local mouseCapture, drag = nil, nil
local warnings = {}
local binds, bindList = {}, {}
local barZones = {}
local ov = { ws = 1, col = 0, zones = {} }
local hk = { scroll = 0, max = 0 }
local L = { input = "", sel = 1, items = {}, all = {}, cx = 1, cy = 1, zones = {} }
local shim, niriApi

local function comboId(code)
  return (mods.alt and "M" or "") .. (mods.ctrl and "C" or "") .. (mods.shift and "S" or "") .. ":" .. tostring(code)
end

------------------------------------------------------------------ workspaces
local function newWorkspace()
  return { columns = {}, focusCol = 0, scroll = 0, target = 0, floating = {}, layer = "tile" }
end
local function ws() return workspaces[cur] end
local function wsEmpty(w) return #w.columns == 0 and #w.floating == 0 end
local function topRow() return cfg.bar and 2 or 1 end
local function areaH() return H - topRow() + 1 end

local function presetIndex(list, v)
  for i, p in ipairs(list) do if math.abs(p - v) < 0.01 then return i end end
end

local function newColumn(p)
  local f = cfg.default_column_width
  p.floating = false
  return { wins = { p }, focusWin = 1, frac = f, preset = presetIndex(cfg.preset_column_widths, f),
           maximized = false, tabbed = false }
end

local function wsFocused(w)
  if not w then return nil end
  if w.layer == "float" and #w.floating > 0 then return w.floating[#w.floating] end
  local col = w.columns[w.focusCol]
  if col then return col.wins[col.focusWin] end
  if #w.floating > 0 then return w.floating[#w.floating] end
end
local function focusedProc() return wsFocused(ws()) end

-- niri keeps exactly one empty workspace at the end; empty ones elsewhere vanish
local function normalizeWorkspaces()
  if #workspaces == 0 then workspaces[1] = newWorkspace(); cur = 1 end
  if not wsEmpty(workspaces[#workspaces]) then workspaces[#workspaces + 1] = newWorkspace() end
  local i = 1
  while i < #workspaces do
    if i ~= cur and wsEmpty(workspaces[i]) then
      table.remove(workspaces, i)
      if cur > i then cur = cur - 1 end
    else
      i = i + 1
    end
  end
  cur = clamp(cur, 1, #workspaces)
  for _, w in ipairs(workspaces) do
    if w.layer == "float" and #w.floating == 0 then w.layer = "tile" end
    if w.layer == "tile" and #w.columns == 0 and #w.floating > 0 then w.layer = "float" end
    if #w.columns == 0 then w.focusCol = 0 else w.focusCol = clamp(w.focusCol, 1, #w.columns) end
  end
end

------------------------------------------------------------------ geometry
local function colWidth(col)
  local g = cfg.gap
  local maxW = math.max(1, W - 2 * g)
  local w
  if col.maximized then w = maxW
  else w = math.floor((W - g) * col.frac + 0.5) - g end
  return clamp(w, math.min(6, maxW), maxW)
end

-- left edge of column idx on the infinite strip (strip starts at 0)
local function colX(w, idx)
  local g = cfg.gap
  local x = g
  for i = 1, idx - 1 do x = x + colWidth(w.columns[i]) + g end
  return x
end
local function laneWidth(w) return colX(w, #w.columns + 1) end

local function computeHeights(col, total)
  local n = #col.wins
  local hs, fixed, autos = {}, 0, 0
  for i, p in ipairs(col.wins) do
    if p.hfrac then
      hs[i] = math.max(2, math.floor(total * p.hfrac + 0.5))
      fixed = fixed + hs[i]
    else
      autos = autos + 1
    end
  end
  if autos == 0 then fixed = fixed - hs[n]; hs[n] = nil; autos = 1 end
  local rest = total - fixed
  local each = math.max(2, math.floor(rest / autos))
  local leftover = math.max(0, rest - each * autos)
  local k = 0
  for i = 1, n do
    if not hs[i] then
      k = k + 1
      hs[i] = each + ((k == autos) and leftover or 0)
    end
  end
  return hs
end

------------------------------------------------------------------ scrolling
local function startAnim()
  if not animTimer then animTimer = os.startTimer(0.05) end
end

local function setTarget(w, t, instant)
  w.target = t
  if instant or not cfg.animations or w ~= ws() then
    w.scroll = t
  else
    startAnim()
  end
  dirty = true
end

local function animStep()
  animTimer = nil
  local busy = false
  for _, w in ipairs(workspaces) do
    if w.scroll ~= w.target then
      local d = w.target - w.scroll
      if w ~= ws() or math.abs(d) < 1 then
        w.scroll = w.target
      else
        w.scroll = w.scroll + d * cfg.anim_speed
        busy = true
      end
      dirty = true
    end
  end
  if busy then startAnim() end
end

-- move the view as little as possible so the focused column is fully visible
local function ensureVisible(w, instant)
  w = w or ws()
  local c = w.focusCol
  if c < 1 or c > #w.columns then setTarget(w, 0, instant) return end
  local g = cfg.gap
  local x, cw = colX(w, c), colWidth(w.columns[c])
  local t = w.target
  local fits = (x - g >= t) and (x + cw + g <= t + W)
  local m = cfg.center_focused_column
  if m == "always" or (m == "on-overflow" and not fits) then
    t = x - math.floor((W - cw) / 2)
  elseif not fits then
    if x - g < t then t = x - g else t = x + cw + g - W end
  end
  if m ~= "always" then
    local maxS = math.max(0, laneWidth(w) - W)
    if t > maxS then t = maxS end
    if t < 0 then t = 0 end
  end
  if t ~= w.target then setTarget(w, t, instant)
  elseif instant then w.scroll = t end
  dirty = true
end

------------------------------------------------------------------ processes
local function shellPath()
  if parentShell and parentShell.resolveProgram then
    local p = parentShell.resolveProgram("shell")
    if p then return p end
  end
  return "rom/programs/shell.lua"
end

local function createProc(env, path, argv, title)
  local id = nextId
  nextId = nextId + 1
  local win = window.create(screen, 1, topRow() + 1, math.max(1, W - 2), math.max(1, areaH() - 1), false)
  local p = { id = id, win = win, term = win, title = title or "?", queue = {},
              started = false, dead = false, floating = false, visible = false }
  argv = argv or { n = 0 }
  p.co = coroutine.create(function()
    local ok = os.run(env, path, table.unpack(argv, 1, argv.n or #argv))
    if not ok then
      if term.isColour() then term.setTextColour(colors.yellow) end
      print("Press any key to close")
      while true do
        local e = os.pullEvent()
        if e == "key" or e == "mouse_click" then break end
      end
    end
  end)
  procs[id] = p
  procList[#procList + 1] = p
  return p
end

local function resume(p, ev)
  if p.dead then return end
  if p.started and p.filter ~= nil and p.filter ~= ev[1] and ev[1] ~= "terminate" then return end
  local prevCur = current
  current = p
  local prevTerm = term.redirect(p.term)
  local ok, res
  if p.started then
    ok, res = coroutine.resume(p.co, table.unpack(ev, 1, ev.n or #ev))
  else
    p.started = true
    ok, res = coroutine.resume(p.co)
  end
  p.term = term.current()
  term.redirect(prevTerm)
  current = prevCur
  if not ok then
    p.dead = true
    warnings[#warnings + 1] = tostring(p.title) .. ": " .. tostring(res)
  elseif coroutine.status(p.co) == "dead" then
    p.dead = true
  else
    p.filter = res
  end
  -- output of a window may have painted over things drawn above it
  if mode == "hotkeys" or mode == "launcher" or mode == "confirm" then
    dirty = true
  elseif mode == nil and not p.floating and #ws().floating > 0 then
    floatDirty = true
  end
end

------------------------------------------------------------------ layout ops
local function locate(p)
  for wi, w in ipairs(workspaces) do
    for ci, col in ipairs(w.columns) do
      for i, q in ipairs(col.wins) do
        if q == p then return w, wi, "tile", ci, i end
      end
    end
    for i, q in ipairs(w.floating) do
      if q == p then return w, wi, "float", i end
    end
  end
end

local function removeColumnAt(w, i)
  table.remove(w.columns, i)
  if #w.columns == 0 then w.focusCol = 0
  elseif w.focusCol > i then w.focusCol = w.focusCol - 1
  elseif w.focusCol == i then w.focusCol = math.max(1, i - 1) end
  if w.focusCol > #w.columns then w.focusCol = #w.columns end
end

local function addTile(p, w, focus)
  w = w or ws()
  local idx = w.focusCol + 1
  table.insert(w.columns, idx, newColumn(p))
  if focus ~= false then
    w.focusCol = idx
    w.layer = "tile"
  elseif w.focusCol == 0 then
    w.focusCol = idx
  end
  normalizeWorkspaces()
  ensureVisible(w)
  dirty = true
end

local function detach(p)
  local w, _, kind, a, b = locate(p)
  if not w then return end
  if kind == "tile" then
    local col = w.columns[a]
    table.remove(col.wins, b)
    if #col.wins == 0 then
      removeColumnAt(w, a)
    else
      if col.focusWin > b then col.focusWin = col.focusWin - 1 end
      col.focusWin = clamp(col.focusWin, 1, #col.wins)
    end
  else
    table.remove(w.floating, a)
  end
  p.hfrac, p.hpreset = nil, nil
  return w
end

local function removeProc(p)
  local w = detach(p)
  procs[p.id] = nil
  for i, q in ipairs(procList) do
    if q == p then table.remove(procList, i) break end
  end
  p.win.setVisible(false)
  p.dead = true
  if mouseCapture == p then mouseCapture = nil end
  if drag and drag.p == p then drag = nil end
  normalizeWorkspaces()
  if w == ws() then ensureVisible(w) end
  dirty = true
end

local function focusProc(p)
  local w, wi, kind, a, b = locate(p)
  if not w then return end
  cur = wi
  if kind == "tile" then
    w.focusCol = a
    w.columns[a].focusWin = b
    w.layer = "tile"
  else
    table.remove(w.floating, a)
    table.insert(w.floating, p)
    w.layer = "float"
  end
  normalizeWorkspaces()
  ensureVisible(ws())
  dirty = true
end

local function procEnv()
  return { shell = parentShell, multishell = shim, niri = niriApi }
end

local function spawnCommand(cmd, focus)
  cmd = cmd or cfg.terminal
  local argv = { n = 0 }
  for word in tostring(cmd):gmatch("%S+") do
    argv.n = argv.n + 1
    argv[argv.n] = word
  end
  if argv.n == 0 then return end
  local title = argv[1]
  if argv.n == 1 and (argv[1] == "shell" or argv[1] == "sh") then
    argv = { n = 0 }
    title = "shell"
  end
  local p = createProc(procEnv(), shellPath(), argv, title)
  addTile(p, nil, focus)
  return p
end

-- multishell-compatible API, so shell's bg/fg and tab titles just work
shim = {
  getCurrent = function()
    local p = current or focusedProc()
    return p and p.id
  end,
  getCount = function() return #procList end,
  launch = function(env, path, ...)
    local argv = table.pack(...)
    local title = (fs.getName(path):gsub("%.lua$", ""))
    local p = createProc(type(env) == "table" and env or {}, path, argv, title)
    addTile(p, nil, false)
    return p.id
  end,
  setFocus = function(id)
    local p = procs[id]
    if p then focusProc(p) return true end
    return false
  end,
  getFocus = function()
    local p = focusedProc()
    return p and p.id
  end,
  setTitle = function(id, t)
    local p = procs[id]
    if p and type(t) == "string" and p.title ~= t then p.title = t; dirty = true end
  end,
  getTitle = function(id)
    local p = procs[id]
    return p and p.title
  end,
}

niriApi = {
  version = VERSION,
  spawn = function(cmd)
    local p = spawnCommand(cmd)
    return p and p.id
  end,
}

------------------------------------------------------------------ overview / launcher state
local function overviewApply()
  mode = nil
  cur = clamp(ov.ws, 1, #workspaces)
  local w = ws()
  if ov.col >= 1 and ov.col <= #w.columns then
    w.focusCol = ov.col
    w.layer = "tile"
  end
  normalizeWorkspaces()
  ensureVisible(ws(), true)
  dirty = true
end

local function ovClampCol()
  local n = #workspaces[ov.ws].columns
  if n == 0 then ov.col = 0 else ov.col = clamp(ov.col, 1, n) end
end
local function ovSetWs(n)
  ov.ws = clamp(n, 1, #workspaces)
  ov.col = workspaces[ov.ws].focusCol
  ovClampCol()
end

local function fuzzy(s, q)
  if q == "" then return 0 end
  local ls, lq = s:lower(), q:lower()
  if ls:sub(1, #lq) == lq then return 1000 - #s end
  local found = ls:find(lq, 1, true)
  if found then return 500 - found end
  local si, score = 1, 0
  for i = 1, #lq do
    local pos = ls:find(lq:sub(i, i), si, true)
    if not pos then return nil end
    score = score - (pos - si)
    si = pos + 1
  end
  return score
end

local function filterLauncher()
  local q = L.input:match("^%s*(%S*)") or ""
  local res = {}
  for _, name in ipairs(L.all) do
    local sc = fuzzy(name, q)
    if sc then res[#res + 1] = { name, sc } end
  end
  table.sort(res, function(a, b)
    if a[2] ~= b[2] then return a[2] > b[2] end
    return a[1] < b[1]
  end)
  L.items = {}
  for i, r in ipairs(res) do L.items[i] = r[1] end
  L.sel = 1
end

local function openLauncher()
  local set, all = {}, {}
  local sh = parentShell
  if sh then
    local ok, progs = pcall(sh.programs, false)
    if ok and type(progs) == "table" then
      for _, name in ipairs(progs) do
        if not set[name] then set[name] = true; all[#all + 1] = name end
      end
    end
    local ok2, aliases = pcall(sh.aliases)
    if ok2 and type(aliases) == "table" then
      for name in pairs(aliases) do
        if not set[name] then set[name] = true; all[#all + 1] = name end
      end
    end
  end
  table.sort(all)
  L.all, L.input = all, ""
  filterLauncher()
  mode = "launcher"
end

local function launcherRun()
  local cmd
  if L.input:find("%S%s+%S") then cmd = L.input
  else cmd = L.items[L.sel] or L.input end
  mode = nil
  if cmd and cmd:find("%S") then spawnCommand(cmd) end
end

------------------------------------------------------------------ actions
local A = {}

local function fcol()
  local w = ws()
  return w.columns[w.focusCol]
end
local function floatTop()
  local w = ws()
  if w.layer == "float" then return w.floating[#w.floating] end
end

local function parsePercent(v)
  if type(v) == "number" then return v end
  local s = tostring(v or ""):gsub("^%+", "")
  local num = tonumber((s:gsub("%%", "")))
  if not num then return 0 end
  if s:find("%%") then num = num / 100 end
  return num
end

local function clampFloat(p)
  p.fw = clamp(p.fw, math.min(6, W), W)
  p.fh = clamp(p.fh, math.min(3, areaH()), areaH())
  p.fx = clamp(p.fx, 3 - p.fw, W - 2)
  p.fy = clamp(p.fy, topRow(), H - 1)
end

local function moveFloat(dx, dy)
  local p = floatTop()
  if p then
    p.fx, p.fy = p.fx + dx, p.fy + dy
    clampFloat(p)
  end
end

local function focusWorkspace(n)
  n = clamp(n, 1, #workspaces)
  if n == cur then return end
  cur = n
  normalizeWorkspaces()
  ensureVisible(ws(), true)
end

local function moveColumnToWorkspace(n)
  n = clamp(n, 1, #workspaces)
  if n == cur then return end
  local w, t = ws(), workspaces[n]
  if w.layer == "float" then
    local p = table.remove(w.floating)
    if not p then return end
    table.insert(t.floating, p)
    t.layer = "float"
  else
    local i = w.focusCol
    local col = w.columns[i]
    if not col then return end
    removeColumnAt(w, i)
    local ti = t.focusCol + 1
    table.insert(t.columns, ti, col)
    t.focusCol = ti
    t.layer = "tile"
  end
  ensureVisible(w, true)
  cur = n
  normalizeWorkspaces()
  ensureVisible(ws(), true)
end

A["spawn-terminal"] = function() spawnCommand(cfg.terminal) end
A["spawn"] = function(cmd) spawnCommand(cmd) end
A["launcher"] = function()
  if mode == "launcher" then mode = nil else openLauncher() end
end
A["toggle-overview"] = function()
  if mode == "overview" then overviewApply()
  else
    mode = "overview"
    ov.ws, ov.col = cur, ws().focusCol
  end
end
A["show-hotkey-overlay"] = function()
  if mode == "hotkeys" then mode = nil else mode = "hotkeys"; hk.scroll = 0 end
end
A["close-window"] = function()
  local p = focusedProc()
  if p then removeProc(p) end
end

A["focus-column-left"] = function()
  local w = ws()
  if w.layer == "float" then
    if #w.floating > 1 then table.insert(w.floating, 1, table.remove(w.floating)) end
    return
  end
  if w.focusCol > 1 then w.focusCol = w.focusCol - 1; ensureVisible(w) end
end
A["focus-column-right"] = function()
  local w = ws()
  if w.layer == "float" then
    if #w.floating > 1 then table.insert(w.floating, table.remove(w.floating, 1)) end
    return
  end
  if w.focusCol < #w.columns then w.focusCol = w.focusCol + 1; ensureVisible(w) end
end
A["focus-window-down"] = function()
  local c = fcol()
  if ws().layer == "tile" and c and c.focusWin < #c.wins then c.focusWin = c.focusWin + 1 end
end
A["focus-window-up"] = function()
  local c = fcol()
  if ws().layer == "tile" and c and c.focusWin > 1 then c.focusWin = c.focusWin - 1 end
end
A["focus-column-first"] = function()
  local w = ws()
  if w.layer == "tile" and #w.columns > 0 then w.focusCol = 1; ensureVisible(w) end
end
A["focus-column-last"] = function()
  local w = ws()
  if w.layer == "tile" and #w.columns > 0 then w.focusCol = #w.columns; ensureVisible(w) end
end

A["move-column-left"] = function()
  local w = ws()
  if w.layer == "float" then return moveFloat(-2, 0) end
  local i = w.focusCol
  if i > 1 then
    w.columns[i], w.columns[i - 1] = w.columns[i - 1], w.columns[i]
    w.focusCol = i - 1
    ensureVisible(w)
  end
end
A["move-column-right"] = function()
  local w = ws()
  if w.layer == "float" then return moveFloat(2, 0) end
  local i = w.focusCol
  if i >= 1 and i < #w.columns then
    w.columns[i], w.columns[i + 1] = w.columns[i + 1], w.columns[i]
    w.focusCol = i + 1
    ensureVisible(w)
  end
end
A["move-window-down"] = function()
  if ws().layer == "float" then return moveFloat(0, 1) end
  local c = fcol()
  if c and c.focusWin < #c.wins then
    local j = c.focusWin
    c.wins[j], c.wins[j + 1] = c.wins[j + 1], c.wins[j]
    c.focusWin = j + 1
  end
end
A["move-window-up"] = function()
  if ws().layer == "float" then return moveFloat(0, -1) end
  local c = fcol()
  if c and c.focusWin > 1 then
    local j = c.focusWin
    c.wins[j], c.wins[j - 1] = c.wins[j - 1], c.wins[j]
    c.focusWin = j - 1
  end
end
A["move-column-to-first"] = function()
  local w = ws()
  local i = w.focusCol
  if w.layer == "tile" and i > 1 then
    table.insert(w.columns, 1, table.remove(w.columns, i))
    w.focusCol = 1
    ensureVisible(w)
  end
end
A["move-column-to-last"] = function()
  local w = ws()
  local i = w.focusCol
  if w.layer == "tile" and i >= 1 and i < #w.columns then
    table.insert(w.columns, table.remove(w.columns, i))
    w.focusCol = #w.columns
    ensureVisible(w)
  end
end

A["focus-workspace-down"] = function() focusWorkspace(cur + 1) end
A["focus-workspace-up"] = function() focusWorkspace(cur - 1) end
A["focus-workspace"] = function(n) focusWorkspace(tonumber(n) or 1) end
A["move-column-to-workspace-down"] = function() moveColumnToWorkspace(cur + 1) end
A["move-column-to-workspace-up"] = function() moveColumnToWorkspace(cur - 1) end
A["move-column-to-workspace"] = function(n) moveColumnToWorkspace(tonumber(n) or 1) end
A["move-workspace-down"] = function()
  if cur < #workspaces then
    workspaces[cur], workspaces[cur + 1] = workspaces[cur + 1], workspaces[cur]
    cur = cur + 1
    normalizeWorkspaces()
  end
end
A["move-workspace-up"] = function()
  if cur > 1 then
    workspaces[cur], workspaces[cur - 1] = workspaces[cur - 1], workspaces[cur]
    cur = cur - 1
    normalizeWorkspaces()
  end
end

A["consume-or-expel-window-left"] = function()
  local w = ws()
  if w.layer ~= "tile" then return end
  local i = w.focusCol
  local col = w.columns[i]
  if not col then return end
  if #col.wins > 1 then
    local p = table.remove(col.wins, col.focusWin)
    col.focusWin = clamp(col.focusWin, 1, #col.wins)
    p.hfrac, p.hpreset = nil, nil
    table.insert(w.columns, i, newColumn(p))
    w.focusCol = i
  elseif i > 1 then
    local p = col.wins[1]
    table.remove(w.columns, i)
    local left = w.columns[i - 1]
    table.insert(left.wins, p)
    left.focusWin = #left.wins
    w.focusCol = i - 1
  end
  ensureVisible(w)
end
A["consume-or-expel-window-right"] = function()
  local w = ws()
  if w.layer ~= "tile" then return end
  local i = w.focusCol
  local col = w.columns[i]
  if not col then return end
  if #col.wins > 1 then
    local p = table.remove(col.wins, col.focusWin)
    col.focusWin = clamp(col.focusWin, 1, #col.wins)
    p.hfrac, p.hpreset = nil, nil
    table.insert(w.columns, i + 1, newColumn(p))
    w.focusCol = i + 1
  elseif i < #w.columns then
    local p = col.wins[1]
    table.remove(w.columns, i)
    local right = w.columns[i]
    table.insert(right.wins, p)
    right.focusWin = #right.wins
    w.focusCol = i
  end
  ensureVisible(w)
end
A["consume-window-into-column"] = function()
  local w = ws()
  if w.layer ~= "tile" then return end
  local i = w.focusCol
  local col, right = w.columns[i], w.columns[i + 1]
  if not col or not right then return end
  local p = table.remove(right.wins, 1)
  p.hfrac, p.hpreset = nil, nil
  if #right.wins == 0 then table.remove(w.columns, i + 1)
  else right.focusWin = clamp(right.focusWin - 1, 1, #right.wins) end
  table.insert(col.wins, p)
  ensureVisible(w)
end
A["expel-window-from-column"] = function()
  local w = ws()
  if w.layer ~= "tile" then return end
  local i = w.focusCol
  local col = w.columns[i]
  if not col or #col.wins < 2 then return end
  local p = table.remove(col.wins, col.focusWin)
  col.focusWin = clamp(col.focusWin, 1, #col.wins)
  p.hfrac, p.hpreset = nil, nil
  table.insert(w.columns, i + 1, newColumn(p))
  w.focusCol = i + 1
  ensureVisible(w)
end

A["switch-preset-column-width"] = function()
  local P = cfg.preset_column_widths
  local p = floatTop()
  if p then
    p.wpreset = ((p.wpreset or 0) % #P) + 1
    p.fw = math.floor(W * P[p.wpreset] + 0.5)
    clampFloat(p)
    return
  end
  local col = fcol()
  if not col then return end
  local idx
  if col.preset then
    idx = col.preset % #P + 1
  else
    idx = 1
    for k, v in ipairs(P) do
      if v > col.frac + 0.01 then idx = k break end
    end
  end
  col.frac, col.preset, col.maximized = P[idx], idx, false
  ensureVisible()
end
A["switch-preset-window-height"] = function()
  local P = cfg.preset_window_heights
  local p = focusedProc()
  if not p then return end
  p.hpreset = ((p.hpreset or 0) % #P) + 1
  if p.floating then
    p.fh = math.floor(areaH() * P[p.hpreset] + 0.5)
    clampFloat(p)
  else
    p.hfrac = P[p.hpreset]
  end
end
A["reset-window-height"] = function()
  local p = focusedProc()
  if not p then return end
  if p.floating then
    p.fh = math.floor(areaH() * 0.6)
    p.hpreset = nil
    clampFloat(p)
    return
  end
  local c = fcol()
  if c then for _, q in ipairs(c.wins) do q.hfrac, q.hpreset = nil, nil end end
end
A["maximize-column"] = function()
  local c = fcol()
  if c and ws().layer == "tile" then c.maximized = not c.maximized; ensureVisible() end
end
A["fullscreen-window"] = function()
  local p = focusedProc()
  if p then p.fullscreen = not p.fullscreen end
end
A["expand-column-to-available-width"] = function()
  local w = ws()
  local i = w.focusCol
  local col = w.columns[i]
  if w.layer ~= "tile" or not col then return end
  local g, t = cfg.gap, w.target
  local used, x = 0, g
  for k, c in ipairs(w.columns) do
    local cw = colWidth(c)
    if k ~= i and x - g >= t and x + cw + g <= t + W then used = used + cw + g end
    x = x + cw + g
  end
  local avail = W - 2 * g - used
  if avail < 6 then return end
  col.maximized, col.preset = false, nil
  col.frac = (avail + g) / (W - g)
  ensureVisible(w)
end
A["center-column"] = function()
  local w = ws()
  local i = w.focusCol
  if w.layer ~= "tile" or not w.columns[i] then return end
  setTarget(w, colX(w, i) - math.floor((W - colWidth(w.columns[i])) / 2))
end
A["center-visible-columns"] = function()
  local w = ws()
  local g, t = cfg.gap, w.target
  local minX, maxX
  local x = g
  for _, c in ipairs(w.columns) do
    local cw = colWidth(c)
    if x - g >= t and x + cw + g <= t + W then
      minX = minX or x
      maxX = x + cw
    end
    x = x + cw + g
  end
  if minX then setTarget(w, minX - math.floor((W - (maxX - minX)) / 2)) end
end
A["set-column-width"] = function(v)
  local d = parsePercent(v)
  local p = floatTop()
  if p then
    p.fw = p.fw + math.floor(d * W + (d >= 0 and 0.5 or -0.5))
    clampFloat(p)
    return
  end
  local c = fcol()
  if not c then return end
  c.frac = clamp(c.frac + d, 0.1, 1)
  c.preset = presetIndex(cfg.preset_column_widths, c.frac)
  c.maximized = false
  ensureVisible()
end
A["set-window-height"] = function(v)
  local d = parsePercent(v)
  local p = focusedProc()
  if not p then return end
  if p.floating then
    p.fh = p.fh + math.floor(d * areaH() + (d >= 0 and 0.5 or -0.5))
    clampFloat(p)
    return
  end
  local c = fcol()
  if not c or #c.wins < 2 then return end
  local hs = computeHeights(c, areaH())
  p.hfrac = clamp(hs[c.focusWin] / areaH() + d, 0.1, 0.9)
  p.hpreset = nil
end
A["toggle-window-floating"] = function()
  local w = ws()
  local p = focusedProc()
  if not p then return end
  if p.floating then
    table.remove(w.floating)
    local i = w.focusCol + 1
    table.insert(w.columns, i, newColumn(p))
    w.focusCol = i
    w.layer = "tile"
  else
    detach(p)
    if not p.fw then
      p.fw = math.floor(W * 0.6)
      p.fh = math.floor(areaH() * 0.6)
      p.fx = math.floor((W - p.fw) / 2) + 1
      p.fy = topRow() + math.floor((areaH() - p.fh) / 2)
    end
    clampFloat(p)
    p.floating = true
    table.insert(w.floating, p)
    w.layer = "float"
  end
  p.fullscreen = false
  normalizeWorkspaces()
  ensureVisible()
end
A["switch-focus-between-floating-and-tiling"] = function()
  local w = ws()
  if w.layer == "float" then
    if #w.columns > 0 then w.layer = "tile" end
  elseif #w.floating > 0 then
    w.layer = "float"
  end
end
A["toggle-column-tabbed-display"] = function()
  local c = fcol()
  if c and ws().layer == "tile" then c.tabbed = not c.tabbed end
end
A["toggle-keyboard-shortcuts-inhibit"] = function() inhibit = not inhibit end
A["quit"] = function() mode = "confirm" end
A["power-off-monitors"] = function() mode = "blank" end

------------------------------------------------------------------ config
local function loadConfig()
  local c = deepcopy(DEFAULT)
  local user
  if not fs.exists(CONFIG_PATH) then
    pcall(function()
      local dir = fs.getDir(CONFIG_PATH)
      if dir ~= "" and not fs.exists(dir) then fs.makeDir(dir) end
      local h = fs.open(CONFIG_PATH, "w")
      h.write(CONFIG_TEMPLATE)
      h.close()
    end)
  else
    local env = setmetatable({}, { __index = _ENV })
    local fn, err = loadfile(CONFIG_PATH, nil, env)
    if not fn then
      warnings[#warnings + 1] = "config: " .. tostring(err)
    else
      local ok, res = pcall(fn)
      if ok and type(res) == "table" then user = res
      else warnings[#warnings + 1] = "config: " .. (ok and "must return a table" or tostring(res)) end
    end
  end
  if user then
    for k, v in pairs(user) do
      if k ~= "binds" and k ~= "replace_binds" then
        if type(v) == "table" and type(c[k]) == "table" and not isArray(v) then merge(c[k], v)
        else c[k] = v end
      end
    end
  end
  if not COLOR then c.colors = c.bw_colors end
  c.gap = clamp(tonumber(c.gap) or 1, 0, 3)
  if type(c.preset_column_widths) ~= "table" or #c.preset_column_widths == 0 then
    c.preset_column_widths = DEFAULT.preset_column_widths
  end
  if type(c.preset_window_heights) ~= "table" or #c.preset_window_heights == 0 then
    c.preset_window_heights = DEFAULT.preset_window_heights
  end
  c.default_column_width = clamp(tonumber(c.default_column_width) or 0.5, 0.1, 1)
  c.anim_speed = clamp(tonumber(c.anim_speed) or 0.5, 0.1, 1)
  return c, user
end

local function buildBinds(user)
  local list = {}
  if not (user and user.replace_binds) then
    for _, b in ipairs(DEFAULT_BINDS) do
      list[#list + 1] = { combo = b[1], action = b[2], arg = b[3] }
    end
  end
  if user and type(user.binds) == "table" then
    for combo, act in pairs(user.binds) do
      local id = parseCombo(combo)
      if not id then
        warnings[#warnings + 1] = "bad key: " .. tostring(combo)
      else
        for i = #list, 1, -1 do
          if parseCombo(list[i].combo) == id then table.remove(list, i) end
        end
        if act then
          if type(act) == "string" then act = { act } end
          list[#list + 1] = { combo = combo, action = act[1], arg = act[2] }
        end
      end
    end
  end
  binds, bindList = {}, {}
  for _, b in ipairs(list) do
    local id = parseCombo(b.combo)
    if id and A[b.action] then
      binds[id] = b
      bindList[#bindList + 1] = b
    elseif id then
      warnings[#warnings + 1] = "unknown action: " .. tostring(b.action)
    end
  end
end

------------------------------------------------------------------ drawing
local function drawText(x, y, text, fg, bg)
  screen.setCursorPos(x, y)
  screen.setTextColor(fg)
  screen.setBackgroundColor(bg)
  screen.write(text)
end

local function box(x, y, w, h, bg)
  local s = string.rep(" ", w)
  for i = 0, h - 1 do drawText(x, y + i, s, cfg.colors.overlay_fg, bg) end
end

local function titleString(label, w, focused)
  local c = cfg.colors
  local f = focused and c.active_fill or c.inactive_fill
  local s
  if f == " " then s = " " .. label .. " " else s = f .. " " .. label .. " " end
  return pad(s, w, f)
end

local function titleLabel(p, col, i)
  local t = p.title or "?"
  if col and col.tabbed and #col.wins > 1 then t = "[" .. i .. "/" .. #col.wins .. "] " .. t end
  return t
end

local function drawTitle(p, focused, label)
  local c = cfg.colors
  local bg = focused and c.active_title_bg or c.inactive_title_bg
  local fg = focused and c.active_title_fg or c.inactive_title_fg
  drawText(p.tx, p.ty, titleString(label, p.tw, focused), fg, bg)
end

local function setGeom(p, x, y, w, h, vis)
  if w < 1 then w = 1 end
  if h < 1 then h = 1 end
  if p.cx ~= x or p.cy ~= y or p.cw ~= w or p.ch ~= h then
    local resized = p.cw ~= w or p.ch ~= h
    p.win.reposition(x, y, w, h)
    p.cx, p.cy, p.cw, p.ch = x, y, w, h
    if resized and p.started then p.queue[#p.queue + 1] = { "term_resize", n = 1 } end
  end
  if p.visible ~= vis then
    p.win.setVisible(vis)
    p.visible = vis
  end
  p.laidOut = true
end

local function layout()
  local T, AH, g = topRow(), areaH(), cfg.gap
  for wi, w in ipairs(workspaces) do
    local active = (wi == cur) and mode ~= "overview" and mode ~= "blank"
    local scroll = math.floor(w.scroll + 0.5)
    local f = wsFocused(w)
    local fsp = (active and f and f.fullscreen) and f or nil
    local x = g
    for _, col in ipairs(w.columns) do
      local cw = colWidth(col)
      local sx = x - scroll + 1
      local onScreen = sx + cw - 1 >= 1 and sx <= W
      if col.tabbed or #col.wins == 1 then
        for i, p in ipairs(col.wins) do
          p.tx, p.ty, p.tw = sx, T, cw
          if p == fsp then setGeom(p, 1, 1, W, H, true)
          else setGeom(p, sx, T + 1, cw, AH - 1, active and onScreen and i == col.focusWin and not fsp) end
        end
      else
        local hs = computeHeights(col, AH)
        local y = T
        for i, p in ipairs(col.wins) do
          local h = hs[i]
          p.tx, p.ty, p.tw = sx, y, cw
          if p == fsp then setGeom(p, 1, 1, W, H, true)
          else setGeom(p, sx, y + 1, cw, h - 1, active and onScreen and not fsp and y + 1 <= H and h >= 2) end
          y = y + h
        end
      end
      x = x + cw + g
    end
    for _, p in ipairs(w.floating) do
      if p == fsp then
        setGeom(p, 1, 1, W, H, true)
      else
        clampFloat(p)
        p.tx, p.ty, p.tw = p.fx, p.fy, p.fw
        setGeom(p, p.fx, p.fy + 1, p.fw, p.fh - 1, active and not fsp)
      end
    end
  end
end

local function clockText()
  if cfg.clock == "ingame" then return textutils.formatTime(os.time(), true)
  elseif cfg.clock == "local" then return os.date("%H:%M") end
  return ""
end

local function drawBar()
  local c = cfg.colors
  drawText(1, 1, string.rep(" ", W), c.bar_fg, c.bar_bg)
  barZones = {}
  local x = 1
  for i, w in ipairs(workspaces) do
    local label = " " .. i .. " "
    local fg, bg = c.bar_fg, c.bar_bg
    if i == cur then fg, bg = c.bar_active_fg, c.bar_active_bg
    elseif wsEmpty(w) then fg = c.bar_dim end
    drawText(x, 1, label, fg, bg)
    barZones[#barZones + 1] = { x, x + #label - 1, i }
    x = x + #label
  end
  local right = clockText()
  if inhibit then right = "INHIBIT " .. right end
  local w = ws()
  local f = wsFocused(w)
  local mid = ""
  if f then
    if f.floating then mid = "~ " .. (f.title or "")
    else mid = w.focusCol .. "/" .. #w.columns .. " " .. (f.title or "") end
  end
  local space = W - x - #right - 1
  if space > 1 then drawText(x + 1, 1, pad(mid, space), c.bar_fg, c.bar_bg) end
  if #right > 0 then drawText(W - #right + 1, 1, right, c.bar_fg, c.bar_bg) end
end

local function hotkeyLines()
  local lines, seen = {}, {}
  for _, msg in ipairs(warnings) do lines[#lines + 1] = { "!", msg } end
  for _, b in ipairs(bindList) do
    local key = b.action .. "|" .. tostring(b.arg)
    local combo = prettyCombo(b.combo)
    local desc = DESC[b.action] or b.action
    local skip = false
    if b.action == "focus-workspace" or b.action == "move-column-to-workspace" then
      if tostring(b.arg) == "1" then
        combo = (combo:gsub("1$", "1..9"))
        key = b.action
      else
        skip = true
      end
    elseif b.action == "spawn" then
      desc = "Run " .. tostring(b.arg)
    elseif b.arg ~= nil then
      desc = desc .. " " .. tostring(b.arg)
    end
    if not skip and not seen[key] then
      seen[key] = true
      lines[#lines + 1] = { combo, desc }
    end
  end
  return lines
end

local function drawHotkeys()
  local c = cfg.colors
  local x, y, w, h = 2, 2, W - 2, H - 2
  if W < 30 then x, w = 1, W end
  if H < 12 then y, h = 1, H end
  box(x, y, w, h, c.overlay_bg)
  local title = "Important Hotkeys"
  drawText(x + math.max(0, math.floor((w - #title) / 2)), y, title, c.overlay_title, c.overlay_bg)
  local lines = hotkeyLines()
  local narrow = w < 40
  if narrow then
    -- small screens (pocket computers): key on one line, description below
    local two = {}
    for _, ln in ipairs(lines) do
      two[#two + 1] = { ln[1], nil }
      two[#two + 1] = { nil, "  " .. ln[2] }
    end
    lines = two
  end
  local rows = h - 3
  hk.max = math.max(0, #lines - rows)
  hk.scroll = clamp(hk.scroll, 0, hk.max)
  local kw = math.min(20, math.floor((w - 3) * 0.45))
  for i = 1, rows do
    local ln = lines[i + hk.scroll]
    if ln and narrow then
      if ln[1] then drawText(x + 1, y + 1 + i, pad(ln[1], w - 2), c.overlay_key, c.overlay_bg)
      else drawText(x + 1, y + 1 + i, pad(ln[2], w - 2), c.overlay_fg, c.overlay_bg) end
    elseif ln then
      drawText(x + 1, y + 1 + i, pad(ln[1], kw), c.overlay_key, c.overlay_bg)
      drawText(x + 2 + kw, y + 1 + i, pad(ln[2], w - kw - 3), c.overlay_fg, c.overlay_bg)
    end
  end
  local foot = hk.max > 0 and "Up/Down: scroll, other key: close" or "Press any key to close"
  if narrow and hk.max > 0 then foot = "Up/Down: scroll" end
  drawText(x + 1, y + h - 1, pad(foot, w - 2), c.overlay_title, c.overlay_bg)
end

local function drawConfirm()
  local c = cfg.colors
  local l1, l2 = "Exit niri?", "Enter: yes   other key: no"
  local w = math.min(W, math.max(#l1, #l2) + 4)
  local h = 4
  local x = math.floor((W - w) / 2) + 1
  local y = math.floor((H - h) / 2) + 1
  box(x, y, w, h, c.overlay_bg)
  drawText(x + 2, y + 1, l1, c.overlay_title, c.overlay_bg)
  drawText(x + 2, y + 2, l2:sub(1, w - 3), c.overlay_fg, c.overlay_bg)
end

local function drawLauncher()
  local c = cfg.colors
  local w = math.min(W - 2, 36)
  local h = math.min(H - 2, 12)
  local x = math.floor((W - w) / 2) + 1
  local y = math.floor((H - h) / 2) + 1
  box(x, y, w, h, c.overlay_bg)
  local maxIn = w - 2
  local shown = "> " .. L.input
  if #shown > maxIn - 1 then shown = shown:sub(-(maxIn - 1)) end
  drawText(x + 1, y, pad(shown, maxIn), c.overlay_title, c.overlay_bg)
  L.cx, L.cy = x + 1 + #shown, y
  L.zones = {}
  local rows = h - 1
  local first = 1
  if L.sel > rows then first = L.sel - rows + 1 end
  for i = 0, rows - 1 do
    local idx = first + i
    local item = L.items[idx]
    if item then
      local sel = idx == L.sel
      drawText(x + 1, y + 1 + i, pad(" " .. item, w - 2),
        sel and c.sel_fg or c.overlay_fg, sel and c.sel_bg or c.overlay_bg)
      L.zones[#L.zones + 1] = { x, x + w - 1, y + 1 + i, idx }
    end
  end
  L.box = { x, y, w, h }
end

local function drawOverview()
  local c = cfg.colors
  drawText(1, 1, pad(" Overview   arrows: select   Enter: go", W), c.bar_fg, c.bar_bg)
  ov.zones = {}
  local bandH = 3
  local per = math.max(1, math.floor((H - 1) / bandH))
  local first = 1
  if ov.ws > per then first = ov.ws - per + 1 end
  local y = 2
  for wi = first, math.min(#workspaces, first + per - 1) do
    local w = workspaces[wi]
    local sel = wi == ov.ws
    local label = (sel and ">" or " ") .. " Workspace " .. wi
    if wi == cur then label = label .. " *" end
    if #w.floating > 0 then label = label .. "  +" .. #w.floating .. " floating" end
    drawText(1, y, pad(label, W), sel and c.active_title_bg or c.inactive_title_fg, c.background)
    ov.zones[#ov.zones + 1] = { 1, W, y, y, wi, w.focusCol }
    if #w.columns == 0 then
      drawText(3, y + 1, "(empty)", c.inactive_title_fg, c.background)
    else
      local xs, bws = {}, {}
      local x = 2
      for ci, col in ipairs(w.columns) do
        local bw = math.max(6, math.floor(colWidth(col) / 2))
        xs[ci], bws[ci] = x, bw
        x = x + bw + 1
      end
      local tc = sel and ov.col or w.focusCol
      local off = 0
      if tc >= 1 and xs[tc] + bws[tc] - 1 > W then off = xs[tc] + bws[tc] - W end
      for ci, col in ipairs(w.columns) do
        local sx = xs[ci] - off
        if sx + bws[ci] - 1 >= 1 and sx <= W then
          local isSel = sel and ci == ov.col
          local fg = isSel and c.active_title_fg or c.inactive_title_fg
          local bg = isSel and c.active_title_bg or c.inactive_title_bg
          local p = col.wins[col.focusWin]
          drawText(sx, y + 1, titleString(p.title or "?", bws[ci], isSel), fg, bg)
          local extra = #col.wins > 1 and (" +" .. (#col.wins - 1) .. " more") or ""
          drawText(sx, y + 2, pad(extra, bws[ci], isSel and c.active_fill or c.inactive_fill), fg, bg)
          ov.zones[#ov.zones + 1] = { sx, sx + bws[ci] - 1, y + 1, y + 2, wi, ci }
        end
      end
    end
    y = y + bandH
  end
end

local function restoreCursor()
  if mode == "launcher" then
    screen.setCursorPos(L.cx, L.cy)
    screen.setTextColor(cfg.colors.overlay_title)
    screen.setCursorBlink(true)
    return
  end
  if mode then screen.setCursorBlink(false) return end
  local f = focusedProc()
  if f and f.visible then f.win.restoreCursor() else screen.setCursorBlink(false) end
end

local function redraw()
  layout()
  local c = cfg.colors
  screen.setVisible(false)
  screen.setBackgroundColor(c.background)
  screen.clear()
  if mode == "blank" then
    screen.setBackgroundColor(colors.black)
    screen.clear()
  elseif mode == "overview" then
    drawOverview()
  else
    local w = ws()
    local f = wsFocused(w)
    if f and f.fullscreen then
      f.win.redraw()
    else
      for _, col in ipairs(w.columns) do
        for i, p in ipairs(col.wins) do
          if p.visible then
            p.win.redraw()
            drawTitle(p, p == f, titleLabel(p, col, i))
          end
        end
      end
      for _, p in ipairs(w.floating) do
        if p.visible then
          p.win.redraw()
          drawTitle(p, p == f, titleLabel(p))
        end
      end
      if cfg.bar then drawBar() end
    end
    if mode == "hotkeys" then drawHotkeys()
    elseif mode == "confirm" then drawConfirm()
    elseif mode == "launcher" then drawLauncher() end
  end
  screen.setVisible(true)
  dirty = false
  floatDirty = false
  restoreCursor()
end

local function redrawFloating()
  floatDirty = false
  if mode then return end
  local w = ws()
  local f = wsFocused(w)
  if f and f.fullscreen then return end
  for _, p in ipairs(w.floating) do
    if p.visible then
      p.win.redraw()
      drawTitle(p, p == f, titleLabel(p))
    end
  end
end

------------------------------------------------------------------ input
local function isModifier(k)
  return k == keys.leftAlt or k == keys.rightAlt or k == keys.leftCtrl or k == keys.rightCtrl
      or k == keys.leftShift or k == keys.rightShift
end

local INPUT = {
  key = true, key_up = true, char = true, paste = true, terminate = true,
  mouse_click = true, mouse_up = true, mouse_drag = true, mouse_scroll = true,
}

local DIGITS = {}
for i, name in ipairs({ "one", "two", "three", "four", "five", "six", "seven", "eight", "nine" }) do
  if keys[name] then DIGITS[keys[name]] = i end
end

local function runBind(b)
  local f = A[b.action]
  if f then f(b.arg) end
  dirty = true
end

local function hitTest(x, y)
  local w = ws()
  local f = wsFocused(w)
  if f and f.fullscreen then return f, "content" end
  for i = #w.floating, 1, -1 do
    local p = w.floating[i]
    if p.visible and x >= p.fx and x < p.fx + p.fw and y >= p.fy and y < p.fy + p.fh then
      return p, (y == p.fy) and "title" or "content"
    end
  end
  for _, col in ipairs(w.columns) do
    for _, p in ipairs(col.wins) do
      if p.visible and x >= p.tx and x < p.tx + p.tw then
        if y == p.ty then return p, "title" end
        if y >= p.cy and y < p.cy + p.ch then return p, "content" end
      end
    end
  end
end

local function sendMouse(p, e, btn, x, y)
  resume(p, { e, btn, x - p.cx + 1, y - p.cy + 1, n = 4 })
end

local function handleMode(ev)
  local e = ev[1]
  if not INPUT[e] then return false end
  dirty = true
  if e == "key" then
    local k = ev[2]
    if isModifier(k) then return true end
    local b = binds[comboId(k)]
    if mode == "blank" then
      mode = nil
    elseif mode == "confirm" then
      if k == keys.enter or k == keys.numPadEnter then running = false end
      mode = nil
    elseif mode == "hotkeys" then
      if not mods.alt and (k == keys.up or k == keys.k) then hk.scroll = hk.scroll - 1; return true end
      if not mods.alt and (k == keys.down or k == keys.j) then hk.scroll = hk.scroll + 1; return true end
      if not mods.alt and k == keys.pageUp then hk.scroll = hk.scroll - 5; return true end
      if not mods.alt and k == keys.pageDown then hk.scroll = hk.scroll + 5; return true end
      mode = nil
      -- a real hotkey closes the overlay and still does its thing
      if b and b.action ~= "show-hotkey-overlay" then return false end
    elseif mode == "overview" then
      if b and b.action == "toggle-overview" then overviewApply()
      elseif k == keys.left or k == keys.h then ov.col = ov.col - 1; ovClampCol()
      elseif k == keys.right or k == keys.l then ov.col = ov.col + 1; ovClampCol()
      elseif k == keys.up or k == keys.k or k == keys.pageUp or k == keys.i then ovSetWs(ov.ws - 1)
      elseif k == keys.down or k == keys.j or k == keys.pageDown or k == keys.u then ovSetWs(ov.ws + 1)
      elseif k == keys.home then ov.col = 1; ovClampCol()
      elseif k == keys["end"] then ov.col = #workspaces[ov.ws].columns; ovClampCol()
      elseif k == keys.enter or k == keys.space or k == keys.numPadEnter then overviewApply()
      elseif DIGITS[k] then ovSetWs(DIGITS[k]) end
    elseif mode == "launcher" then
      if b and b.action == "launcher" then mode = nil
      elseif k == keys.enter or k == keys.numPadEnter then launcherRun()
      elseif k == keys.backspace then
        if L.input == "" then mode = nil
        else L.input = L.input:sub(1, -2); filterLauncher() end
      elseif k == keys.up then L.sel = math.max(1, L.sel - 1)
      elseif k == keys.down then L.sel = clamp(L.sel + 1, 1, math.max(1, #L.items))
      elseif k == keys.tab then
        if L.items[L.sel] then L.input = L.items[L.sel] .. " "; filterLauncher() end
      end
      return true -- chars still needed for typing
    end
    swallowChar = true
    return true
  elseif e == "char" or e == "paste" then
    if mode == "launcher" and not mods.alt then
      L.input = L.input .. ev[2]
      filterLauncher()
    end
    return true
  elseif e == "mouse_click" then
    local x, y = ev[3], ev[4]
    if mode == "overview" then
      for i = #ov.zones, 1, -1 do
        local z = ov.zones[i]
        if x >= z[1] and x <= z[2] and y >= z[3] and y <= z[4] then
          ov.ws, ov.col = z[5], z[6]
          ovClampCol()
          overviewApply()
          break
        end
      end
    elseif mode == "launcher" then
      local hit = false
      for _, z in ipairs(L.zones) do
        if x >= z[1] and x <= z[2] and y == z[3] then
          L.sel = z[4]
          L.input = ""
          launcherRun()
          hit = true
          break
        end
      end
      local bx = L.box
      if not hit and bx and not (x >= bx[1] and x < bx[1] + bx[3] and y >= bx[2] and y < bx[2] + bx[4]) then
        mode = nil
      end
    else
      mode = nil
    end
    return true
  elseif e == "mouse_scroll" then
    if mode == "hotkeys" then hk.scroll = hk.scroll + ev[2]
    elseif mode == "overview" then ovSetWs(ov.ws + ev[2])
    elseif mode == "launcher" then L.sel = clamp(L.sel + ev[2], 1, math.max(1, #L.items)) end
    return true
  end
  return true
end

local function deliverFocused(ev)
  local p = focusedProc()
  if p then resume(p, ev) end
end

local function broadcast(ev)
  local snapshot = {}
  for i, p in ipairs(procList) do snapshot[i] = p end
  for _, p in ipairs(snapshot) do resume(p, ev) end
end

local function handle(ev)
  local e = ev[1]
  if e == "char" and swallowChar then swallowChar = false return end
  swallowChar = false

  if e == "key" or e == "key_up" then
    local k, down = ev[2], e == "key"
    if k == keys.leftAlt or k == keys.rightAlt then mods.alt = down
    elseif k == keys.leftCtrl or k == keys.rightCtrl then mods.ctrl = down
    elseif k == keys.leftShift or k == keys.rightShift then mods.shift = down end
  end

  if e == "timer" then
    if ev[2] == animTimer then animStep() return end
    if ev[2] == clockTimer then
      clockTimer = os.startTimer(1)
      if cfg.bar and mode == nil and not dirty then
        local f = focusedProc()
        if not (f and f.fullscreen) then drawBar(); restoreCursor() end
      end
      return
    end
  end

  if e == "term_resize" then
    W, H = native.getSize()
    screen.reposition(1, 1, W, H)
    for _, w in ipairs(workspaces) do ensureVisible(w, true) end
    dirty = true
    return
  end

  if mode and handleMode(ev) then return end

  if e == "key" then
    local b = binds[comboId(ev[2])]
    if b and (not inhibit or b.action == "toggle-keyboard-shortcuts-inhibit") then
      runBind(b)
      swallowChar = true
      return
    end
    deliverFocused(ev)
  elseif e == "char" or e == "key_up" or e == "paste" or e == "terminate" then
    deliverFocused(ev)
  elseif e == "mouse_click" then
    local btn, x, y = ev[2], ev[3], ev[4]
    local w = ws()
    local f = wsFocused(w)
    if cfg.bar and y == 1 and not (f and f.fullscreen) then
      for _, z in ipairs(barZones) do
        if x >= z[1] and x <= z[2] then focusWorkspace(z[3]); dirty = true; break end
      end
      return
    end
    local p, part = hitTest(x, y)
    if not p then return end
    if p ~= f then focusProc(p) end
    if p.floating and (part == "title" or mods.alt) then
      drag = { p = p, ox = x - p.fx, oy = y - p.fy }
      return
    end
    if part == "title" then return end
    mouseCapture = p
    sendMouse(p, e, btn, x, y)
  elseif e == "mouse_drag" then
    local btn, x, y = ev[2], ev[3], ev[4]
    if drag then
      drag.p.fx, drag.p.fy = x - drag.ox, y - drag.oy
      clampFloat(drag.p)
      dirty = true
    elseif mouseCapture and not mouseCapture.dead then
      sendMouse(mouseCapture, e, btn, x, y)
    end
  elseif e == "mouse_up" then
    if drag then drag = nil return end
    if mouseCapture and not mouseCapture.dead then sendMouse(mouseCapture, e, ev[2], ev[3], ev[4]) end
    mouseCapture = nil
  elseif e == "mouse_scroll" then
    local dir, x, y = ev[2], ev[3], ev[4]
    local b = binds[comboId(dir > 0 and "WHEEL_DOWN" or "WHEEL_UP")]
    if b and not inhibit then runBind(b) return end
    local p, part = hitTest(x, y)
    if p and part == "content" then sendMouse(p, e, dir, x, y) end
  else
    broadcast(ev)
  end
end

------------------------------------------------------------------ main loop
local function flush()
  local snapshot = {}
  for i, p in ipairs(procList) do snapshot[i] = p end
  for _, p in ipairs(snapshot) do
    if not p.dead and not p.started and p.laidOut then resume(p) end
    while not p.dead and p.started and #p.queue > 0 do
      resume(p, table.remove(p.queue, 1))
    end
  end
  for _, p in ipairs(snapshot) do
    if p.dead and procs[p.id] then removeProc(p) end
  end
end

local function settle()
  for _ = 1, 8 do
    if dirty then redraw() end
    flush()
    if not dirty then break end
  end
  if floatDirty then redrawFloating() end
  restoreCursor()
end

local function main()
  local user
  cfg, user = loadConfig()
  buildBinds(user)
  screen = window.create(native, 1, 1, W, H, true)
  workspaces, cur = { newWorkspace() }, 1
  normalizeWorkspaces()
  for _, cmd in ipairs(cfg.spawn_at_startup or {}) do spawnCommand(cmd) end
  if cfg.hotkey_overlay_at_startup or #warnings > 0 then mode = "hotkeys" end
  clockTimer = os.startTimer(1)
  dirty = true
  settle()
  while running do
    local ev = table.pack(os.pullEventRaw())
    handle(ev)
    settle()
  end
end

local ok, err = pcall(main)
term.redirect(native)
native.setCursorBlink(false)
native.setBackgroundColor(colors.black)
native.setTextColor(colors.white)
native.clear()
native.setCursorPos(1, 1)
if not ok then
  if native.isColour() then native.setTextColor(colors.red) end
  print("niri crashed:")
  print(tostring(err))
  native.setTextColor(colors.white)
else
  print("niri exited")
end
