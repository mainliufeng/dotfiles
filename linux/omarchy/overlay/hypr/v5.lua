-- Personal Omarchy V5. Loaded after stock toggles and saved workspace modes.
local paths = require("default.hypr.paths")
local modes_dir = paths.state_home .. "/omarchy/workspace-layouts"

hl.config({
  general = { layout = "master" },
  master = { orientation = "left", new_status = "master" },
})

local function mode_file(id)
  return ("%s/%d.lua"):format(modes_dir, id)
end

local function read_file(path)
  local file = io.open(path, "r")
  if not file then return nil end
  local content = file:read("*a")
  file:close()
  return content
end

local function current_mode(workspace)
  local saved = read_file(mode_file(workspace.id))
  return (saved and saved:match('mode%s*=%s*"([a-z]+)"')) or workspace.tiled_layout
end

-- Read-only status for the bar, keyed by each monitor's own workspace.
function DotfilesCurrentLayout(id)
  if FengDeck and FengDeck.active(id) then return "cascade" end
  for _, workspace in ipairs(hl.get_workspaces()) do
    if workspace.id == id then return current_mode(workspace) end
  end
  return ""
end

local function refresh_layout_bar()
  hl.exec_cmd("omarchy-shell -q liufeng.layout refresh")
end

local function note(message)
  hl.exec_cmd("omarchy-notification-send -g omarchy-v5-layout '" .. message .. "'")
end

-- Use the same state path and o.workspace_mode as Omarchy. Floating is a
-- real window mode, not a tiled layout. Write only this workspace's file.
local function write_mode(path, content)
  local temporary = path .. ".v5-tmp"
  local file = io.open(temporary, "w")
  if not file then return nil end
  local wrote = file:write(content)
  local closed = file:close()
  if wrote and closed and os.rename(temporary, path) then return true end
  os.remove(temporary)
  return nil
end

local next_mode = { master = "scrolling", scrolling = "floating", floating = "master" }
local function cycle_layout()
  if hl.get_active_special_workspace() then return end
  local workspace = hl.get_active_workspace()
  if not workspace or workspace.id < 1 then return end

  local id = workspace.id
  local deck = FengDeck
  local in_cascade = deck and deck.active(id)
  local mode = current_mode(workspace)
  -- Cascade overlays an already-tiled Master workspace. Do not rewrite its
  -- saved mode when entering: Hyprland watches that file, and its automatic
  -- reload would discard the Lua deck immediately after the key handler.
  if deck and not in_cascade and mode == "master" then
    if deck.start() then refresh_layout_bar() end
    return
  end
  local target = in_cascade and "scrolling" or (next_mode[mode] or "master")
  local path = mode_file(id)
  local original = read_file(path)
  local quoted_dir = "'" .. modes_dir:gsub("'", "'\\''") .. "'"
  if not o.shell_succeeds("mkdir -p -- " .. quoted_dir)
      or not write_mode(path, ('o.workspace_mode({ workspace = "%d", mode = "%s" })\n'):format(id, target)) then
    note("Workspace layout could not be saved")
    return
  end

  if in_cascade then deck.stop(id) end

  local ok = pcall(o.workspace_mode, { workspace = tostring(id), mode = target })
  if not ok then
    if original then write_mode(path, original) else os.remove(path) end
    hl.dispatch(hl.dsp.reload_config())
    note("Workspace layout could not be applied")
    return
  end

  if target == "floating" then
    local loaded = false
    for _, plugin in ipairs(hl.get_loaded_plugins()) do
      if plugin.name == "hyprbars" then loaded = true end
    end
    -- The official titlebar plugin can only be loaded during config loading.
    if not loaded then hl.exec_cmd("omarchy-restart-hyprctl") end
  end
  hl.exec_cmd("omarchy-shell -q omarchy.workspaces refresh; omarchy-shell -q omarchy.dock refresh")
  refresh_layout_bar()
end

DotfilesCycleLayout = cycle_layout

local function master_only(message)
  return function()
    if hl.get_active_special_workspace() then return end
    local workspace = hl.get_active_workspace()
    if workspace and workspace.id > 0 and workspace.tiled_layout == "master"
        and current_mode(workspace) == "master" then
      hl.dispatch(hl.dsp.layout(message))
    end
  end
end

-- The old layoutmsg-active used the Master split factor, not window resize.
local function horizontal_key(direction, delta)
  local spatial = hl.dsp.focus({ direction = direction })
  local split = hl.dsp.layout("mfact " .. delta)
  local scroll = hl.dsp.layout("focus " .. direction)
  return function()
    local workspace = hl.get_active_workspace()
    local mode = workspace and workspace.id > 0 and not hl.get_active_special_workspace()
        and current_mode(workspace)
    if mode == "master" and workspace.tiled_layout == "master" then
      hl.dispatch(split)
    elseif mode == "scrolling" and workspace.tiled_layout == "scrolling" then
      local active = hl.get_active_window()
      hl.dispatch(active and not active.floating and scroll or spatial)
    else
      hl.dispatch(spatial)
    end
  end
end

local function fullscreen_state(window, internal, client)
  hl.dispatch(hl.dsp.window.fullscreen_state({
    window = window, internal = internal, client = client, action = "set", layout_aware = false,
  }))
end

local function vertical_key(direction, cycle, deck_direction)
  local spatial = hl.dsp.focus({ direction = direction })
  local ordered = hl.dsp.layout(cycle .. " loop")
  local enter_master = hl.dsp.layout("focusmaster master")
  return function()
    local workspace = hl.get_active_workspace()
    local special = hl.get_active_special_workspace()
    if workspace and not special and FengDeck and FengDeck.active(workspace.id) then
      FengDeck.cycle(deck_direction)
      return
    end
    if not workspace or workspace.id < 1 or special
        or workspace.tiled_layout ~= "master" or current_mode(workspace) ~= "master" then
      hl.dispatch(spatial)
      return
    end
    local before = hl.get_active_window()
    if not before or not before.workspace or before.workspace.id ~= workspace.id then return end
    local jump = before.floating and enter_master or ordered
    local internal, client = before.fullscreen or 0, before.fullscreen_client or 0
    if internal == 0 then
      hl.dispatch(jump)
      return
    end

    -- Old cycle-focus-fullscreen carried both state values to the new focus.
    -- Uncover the stack first, then restore on the destination (or original
    -- if no focus change was possible). All dispatches stay in this callback.
    for _, other in ipairs(hl.get_workspace_windows(tostring(workspace.id))) do
      if other.address ~= before.address and other.mapped and not other.hidden and not other.floating then
        fullscreen_state(before, 0, 0)
        local ok = pcall(hl.dispatch, jump)
        local after = ok and hl.get_active_window()
        fullscreen_state(after and after.workspace and after.workspace.id == workspace.id
            and after or before, internal, client)
        return
      end
    end
  end
end

for _, chord in ipairs({
  "SUPER + ALT + L", "SUPER + S", "SUPER + ALT + S", "SUPER + CTRL + TAB",
  "ALT + SHIFT + TAB", "SUPER + C", "SUPER + V", "SUPER + X",
  "CTRL + SPACE", "SUPER + SHIFT + I", "SUPER + CTRL + U",
}) do
  hl.unbind(chord)
end

-- Stock physical code:20 conflicts with the Minus keysym. Remove all the
-- previous keyboard resize steps, keeping mouse resize and unrelated binds.
for _, mods in ipairs({ "", "SHIFT + ", "ALT + ", "SHIFT + ALT + ",
                        "CTRL + ", "CTRL + SHIFT + " }) do
  for _, key in ipairs({ "code:20", "code:21" }) do
    hl.unbind("SUPER + " .. mods .. key)
  end
end
for _, mods in ipairs({ "", "SHIFT + " }) do
  hl.unbind("SUPER + " .. mods .. "minus")
end

o.rebind("SUPER + T", "V5: Cycle Master / Cascade / Scrolling / Floating", cycle_layout)
o.rebind("SUPER + H", "V5: Narrow master / focus left", horizontal_key("l", "-0.025"))
o.rebind("SUPER + L", "V5: Widen master / focus right", horizontal_key("r", "+0.025"))
o.rebind("SUPER + J", "V5: Next in Master or Cascade / focus down", vertical_key("d", "cyclenext", 1))
o.rebind("SUPER + K", "V5: Previous in Master or Cascade / focus up", vertical_key("u", "cycleprev", -1))
for _, mapping in ipairs({ { "H", "l", "left" }, { "J", "d", "down" },
                            { "K", "u", "up" }, { "L", "r", "right" } }) do
  local key, direction, label = table.unpack(mapping)
  o.rebind("SUPER + SHIFT + " .. key, "V5: Swap " .. label, hl.dsp.window.swap({ direction = direction }))
end
o.rebind("SUPER + I", "V5: Add master window", master_only("addmaster"))
o.rebind("SUPER + D", "V5: Remove master window", master_only("removemaster"))
o.rebind("SUPER + RETURN", "V5: Swap with master", master_only("swapwithmaster"))
o.rebind("SUPER + SHIFT + RETURN", "V5: Terminal", o.launch_terminal())
o.rebind("SUPER + F", "V5: Toggle window floating/tiling", hl.dsp.window.float({ action = "toggle" }))
o.rebind("SUPER + M", "V5: Maximize window (keep bar)", hl.dsp.window.fullscreen({ mode = "maximized", layout_aware = false }))
o.rebind("SUPER + SHIFT + M", "V5: Fullscreen window", hl.dsp.window.fullscreen({ mode = "fullscreen", layout_aware = false }))
o.rebind("SUPER + R", "V5: Apps", "omarchy-shell omarchy.dock apps")
o.bind("SUPER + code:20", "V5: Toggle scratchpad", hl.dsp.workspace.toggle_special("scratchpad"))
o.bind("SUPER + SHIFT + code:20", "V5: Send window to scratchpad", hl.dsp.window.move({ workspace = "special:scratchpad", follow = false }))
o.rebind("ALT + TAB", "V5: Focus current or last window", hl.dsp.focus({ last = true }))
o.rebind("SUPER + CTRL + slash", "V5: Keybindings", "omarchy-menu-keybindings")

o.rebind("SUPER + SHIFT + R", "V5: Enter resize mode", hl.dsp.submap("resize"))
hl.define_submap("resize", function()
  for _, mapping in ipairs({ { "H", -30, 0, "Shrink width" }, { "L", 30, 0, "Grow width" },
                              { "K", 0, -30, "Shrink height" }, { "J", 0, 30, "Grow height" } }) do
    local key, x, y, label = table.unpack(mapping)
    o.bind(key, "V5: " .. label, hl.dsp.window.resize({ x = x, y = y, relative = true }), { repeating = true })
  end
  o.bind("ESCAPE", "V5: Leave resize mode", hl.dsp.submap("reset"))
  o.bind("RETURN", "V5: Leave resize mode", hl.dsp.submap("reset"))
end)
