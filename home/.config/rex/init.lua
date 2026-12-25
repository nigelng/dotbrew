-- Rex config. Reload after editing: rex api call server.config_reload

local TERMINAL = "com.superlogical.terminal"
local SHELL = "com.superlogical.terminal.shell"

-- Program Resume: after a restart Rex restarts claude --resume (flags kept)
-- by itself, but only in panes whose directory is under these trees.
rex.set("resume.trust.claude.dir", { "~/Workspaces" })

-- True when dir or a parent holds a .git (directory or worktree file).
local function in_git(dir)
  local d = dir
  while d and d ~= "" do
    local f = io.open(d .. "/.git", "r")
    if f then f:close(); return true end
    local parent = d:match("^(.*)/[^/]+$")
    if parent == d then break end
    d = parent
  end
  return false
end

-- The working directory of the program in a block.
local function block_dir(block_id)
  local proc = rex.block.call(TERMINAL, "process", { block_id = block_id }) or {}
  return (proc.foreground and proc.foreground.cwd)
    or (proc.ancestors and proc.ancestors[1] and proc.ancestors[1].cwd)
    or proc.home
end

-- The window holding a block, so a float cannot land in whichever window
-- happens to be active.
local function window_of(block_id)
  local info = rex.session.describe_block{ block_id = block_id }
  return info and info.block and info.block.window_id
end

-- Dev floats: one block each, labelled with the name, docked bottom right
-- at 75% of the window's width and height ([x, y, w, h] fractions, so they
-- stay docked when the window resizes). Only one is shown at a time.
local FLOATS = { "Changes", "Terminal", "File Tree" }
local DOCK = { 0.25, 0.25, 0.75, 0.75 }

-- The label a dev float gets: Terminal names its folder, as in
-- "Terminal - my-repo"; the others are just the name.
local function float_label(name, dir)
  if name == "Terminal" then
    return name .. " - " .. ((dir or ""):match("([^/]+)/*$") or dir or "")
  end
  return name
end

-- True when a block label belongs to the dev float called name.
local function is_float(label, name)
  return label == name or (label or ""):sub(1, #name + 3) == name .. " - "
end

-- The window's dev floats by label, and its focused block.
local function dev_floats(session_id, window_id)
  local found, focused = {}, nil
  local view = rex.session.view{ session_id = session_id }
  for _, w in ipairs(view and view.windows or {}) do
    if w.window_id == window_id then
      focused = w.focused_block_id
      for _, layer in ipairs(w.layers or {}) do
        local blocks = layer.blocks or {}
        if layer.kind == "floating" and #blocks == 1 then
          for _, name in ipairs(FLOATS) do
            if is_float(blocks[1].label, name) then found[name] = layer end
          end
        end
      end
    end
  end
  return found, focused
end

-- How to start each dev float in dir; nil when it does not apply there.
local function float_spec(name, dir)
  if name == "Terminal" then
    return { options = { cwd = dir } }
  elseif name == "File Tree" then
    -- REXDEV_YAZI_ROOT keeps yazi inside dir (~/.config/yazi/init.lua).
    return { options = { command = { "yazi", dir }, cwd = dir, env = { REXDEV_YAZI_ROOT = dir } } }
  elseif name == "Changes" and in_git(dir) then
    return { options = { command = { "lazygit" }, cwd = dir } }
  end
end

-- Start one dev float in the window, docked and unfocused; minimized when
-- hidden. Returns the layer and block ids, or nil and an error.
local function new_float(session_id, window_id, name, dir, hidden)
  local spec = float_spec(name, dir)
  if not spec then return nil, name .. " needs a git repo" end
  local res, err = rex.session.new_layer{
    session_id = session_id, window_id = window_id, bounds = DOCK, focus = false,
    layout = { block = { flavor = SHELL, label = float_label(name, dir), options = spec.options } },
  }
  if err ~= nil then return nil, err end
  if hidden then
    rex.session.set_layer_state{ session_id = session_id, layer_id = res.layer_id, state = "minimized" }
  end
  return { layer_id = res.layer_id, block_id = res.block_ids[1] }
end

-- Dev layout around a block (args.dir, else the block's directory): the
-- block stays the main pane, plus the dev floats, none focused. Changes
-- (lazygit, git repos only) is shown; Terminal and File Tree start
-- minimized. Floats already in the window are kept, so running it again
-- adds none. rexdev runs this with -b "$REX_BLOCK" dir=...; it only
-- arranges panes.
rex.action{
  name = "dev_layout",
  title = "Dev Layout (Changes | Terminal | File Tree floats)",
  category = "Layout",
  run = function(ctx, args)
    local dir = (args and args.dir) or block_dir(ctx.block_id)
    local window_id = window_of(ctx.block_id)
    local have = dev_floats(ctx.session_id, window_id)
    local made = {}
    for _, name in ipairs({ "Terminal", "File Tree", "Changes" }) do
      if not have[name] and float_spec(name, dir) then
        local f, err = new_float(ctx.session_id, window_id, name, dir, name ~= "Changes")
        if f then made[name] = f.block_id else rex.log("dev_layout: " .. name .. " failed: " .. tostring(err)) end
      end
    end
    return { floats = made, cwd = dir }
  end,
}

rex.bind("cmd+shift+d", "dev_layout")

-- Toggle one dev float in the focused block's window: show, snap back to
-- the dock and focus it, minimizing the other dev floats; if it is shown
-- and focused, minimize it instead. A missing float is started first, in
-- the focused block's directory, so the keys work without dev_layout.
local function toggle_float(ctx, name)
  local window_id = window_of(ctx.block_id)
  local floats, focused = dev_floats(ctx.session_id, window_id)
  local target = floats[name]
  if not target then
    local f, err = new_float(ctx.session_id, window_id, name, block_dir(ctx.block_id), true)
    if not f then error(tostring(err), 0) end
    target = { layer_id = f.layer_id, state = "minimized", blocks = { { block_id = f.block_id } } }
  end
  local sid = ctx.session_id
  if target.state ~= "minimized" and focused == target.blocks[1].block_id then
    rex.session.set_layer_state{ session_id = sid, layer_id = target.layer_id, state = "minimized" }
    return { [name] = "minimized" }
  end
  for other, layer in pairs(floats) do
    if other ~= name and layer.state ~= "minimized" then
      rex.session.set_layer_state{ session_id = sid, layer_id = layer.layer_id, state = "minimized" }
    end
  end
  rex.session.resize_layer{ session_id = sid, layer_id = target.layer_id, bounds = DOCK }
  local _, err = rex.session.set_layer_state{ session_id = sid, layer_id = target.layer_id, state = "normal", focus = true }
  if err ~= nil then error(err, 0) end
  return { [name] = "shown" }
end

for _, t in ipairs({
  { "toggle_changes", "Changes", "cmd+shift+g" },
  { "toggle_terminal", "Terminal", "cmd+shift+t" },
  { "toggle_file_tree", "File Tree", "cmd+shift+e" },
}) do
  rex.action{
    name = t[1],
    title = "Toggle " .. t[2] .. " float",
    category = "Layout",
    run = function(ctx) return toggle_float(ctx, t[2]) end,
  }
  rex.bind(t[3], t[1])
end

-- Horizontal split of the focused pane: fzf browse with fview previews.
rex.action{
  name = "browse",
  title = "Browse files (fzf + previews)",
  category = "Files",
  run = function(ctx, args)
    local proc = rex.block.call(TERMINAL, "process", { block_id = ctx.block_id }) or {}
    local dir = (proc.foreground and proc.foreground.cwd)
      or (proc.ancestors and proc.ancestors[1] and proc.ancestors[1].cwd)
      or proc.home
    local split, err = rex.session.new_split{
      session_id = ctx.session_id, anchor_id = ctx.block_id,
      direction = "horizontal", side = "after", ratio = 0.45, focus = true,
      layout = { block = { flavor = SHELL, label = "browse", options = { command = { "zsh", "-ic", "browse" }, cwd = dir } } },
    }
    if err ~= nil then error(err, 0) end
    return { browse = split.block_ids[1], cwd = dir }
  end,
}

rex.bind("cmd+shift+o", "browse")
