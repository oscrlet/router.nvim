-- File navigator (P1): chip-scoped recursive-fuzzy + flat browsing.
-- The breadcrumb chip stack IS the location. Two sibling nodes share
-- ctx.nav.scope:
--   files_explore       — recursive fuzzy over the scope (source = "files")
--   files_explore_flat  — one directory level (scandir items)
-- Dive (router_dive) descends into the selected item's directory; ascend
-- reuses router.go_back; reveal seeds the scope from the current buffer.
local explore = require("router.explore")
local actions = require("router.explore_actions")

local MODE_TWIN = {
  files_explore       = "files_explore_flat",
  files_explore_flat  = "files_explore",
  dirs_explore        = "dirs_explore_flat",
  dirs_explore_flat   = "dirs_explore",
}

local TARGET_TWIN = {
  files_explore       = "dirs_explore",
  files_explore_flat  = "dirs_explore_flat",
  dirs_explore        = "files_explore",
  dirs_explore_flat   = "files_explore_flat",
}

local function scope_dirs(ctx)
  return (ctx.nav and ctx.nav.scope) or { vim.uv.cwd() }
end

local function open_move_overlay(items, ctx, label)
  local R = require("router")
  local source_node = R.current_node_id()
  local source_nav  = vim.deepcopy(ctx.nav or {})
  source_nav.pending = nil  -- never propagate stale pending to the restored frame
  local new_nav = {
    scope   = source_nav.scope or { vim.uv.cwd() },
    mode    = source_nav.mode or "recursive",
    target  = "dir",
    pending = {
      kind        = "move",
      items       = items,
      source_node = source_node,
      source_nav  = source_nav,
    },
  }
  R.open("dirs_explore", { nav = new_nav }, { prompt = "" },
    { breadcrumb_chip = label or ("→ Move %d to:"):format(#items) })
end

-- Open a file item; directory items have no .file so are dive-only.
local function open_file(item)
  if item and item.file then vim.cmd.edit(item.file) end
end

local std_actions = {
  { key = "<C-v>", desc = "Open in vsplit",
    run = function(it) if it and it.file then vim.cmd.vsplit(it.file) end end,
    after = "close" },
  { key = "<C-x>", desc = "Open in split",
    run = function(it) if it and it.file then vim.cmd.split(it.file) end end,
    after = "close" },
  { key = "<C-t>", desc = "Open in new tab",
    run = function(it) if it and it.file then vim.cmd.tabedit(it.file) end end,
    after = "close" },
  { key = "<C-y>", desc = "Yank path",
    run = function(it)
      local p = it and (it.file or it.dir)
      if p then vim.fn.setreg("+", p); vim.notify("yanked: " .. p) end
    end, after = "stay" },
  { key = "<M-r>", desc = "Rename",
    run = function(it) actions.rename(it) end, after = "refresh" },
  { key = "<M-m>", desc = "Move (pick dest)",
    run = function(items, ctx) open_move_overlay(items, ctx, ("→ Move %d to:"):format(#items)) end,
    -- after = "stay": open_move_overlay calls R.open(dirs_explore, ...);
    -- with the picker session alive, that update_session swaps content
    -- in place. iter BL — was after="close" which tore down first and
    -- forced build_session via the post-teardown router.open.
    bulk = true, after = "stay" },
  { key = "<M-d>", desc = "Delete",
    run = function(it) actions.delete(it) end, after = "refresh" },
  { key = "<M-n>", desc = "Create",
    run = function(_, ctx) actions.create(ctx) end, after = "refresh" },
  { key = "<M-D>", desc = "Delete marked",
    run = function(items) actions.bulk_delete(items) end,
    bulk = true, after = "refresh" },
  { key = "<M-M>", desc = "Move marked (pick dest)",
    run = function(items, ctx) open_move_overlay(items, ctx, ("→ Move %d to:"):format(#items)) end,
    -- after = "stay": open_move_overlay handles the in-place transition.
    bulk = true, after = "stay" },
  -- Ascend one directory level (pop one breadcrumb frame). after = "back"
  -- routes through router.handle_after → go_back with proper teardown.
  { key = "<C-o>", desc = "Up one level",
    run = function() end, after = "back" },
}

-- Toggle between recursive and flat by re-opening the sibling node with the
-- same scope. Resolves the twin dynamically from MODE_TWIN so dirs_explore
-- and dirs_explore_flat stay within the dirs family.
local function mode_toggle_action()
  return {
    key = require("router.config").get().keys.flat_toggle or "<C-r>",
    desc = "Toggle recursive/flat",
    run = function() end,
    after = function(ctx)
      local R = require("router")
      local cur = R.current_node_id()
      local twin = MODE_TWIN[cur]
      if not twin then return end
      ctx.nav = ctx.nav or {}
      ctx.nav.mode = twin:find("_flat$") and "flat" or "recursive"
      local top = R._internal and R._internal.stack and R._internal.stack.top()
      local chip = top and top.chip or nil
      R.open(twin, { nav = ctx.nav }, { prompt = "" },
        chip and { breadcrumb_chip = chip } or nil)
    end,
  }
end

local function target_toggle_action()
  return {
    key = "<M-t>",
    desc = "Toggle file/dir target",
    run = function() end,
    after = function(ctx)
      local R = require("router")
      local cur = R.current_node_id()
      local twin = TARGET_TWIN[cur]
      if not twin then return end
      local new_target = twin:find("^dirs_") and "dir" or "file"
      local new_nav = vim.tbl_extend("force", ctx.nav or {}, {
        target = new_target,
      })
      new_nav.pending = nil
      R.open(twin, { nav = new_nav }, { prompt = "" })
    end,
  }
end

-- on_confirm dispatch for the dirs nodes:
--   ctx.nav.pending=move + item.dir → execute move (snacks.rename per src)
--                                     then router.abort() + reopen source
--   no pending     + item.dir → open in oil (fallback: dive into the dir)
--   no .dir on item              → no-op
local function on_dir_confirm(item, ctx)
  if not (item and item.dir) then return nil end
  local pending = ctx and ctx.nav and ctx.nav.pending
  if pending and pending.kind == "move" then
    local target = item.dir
    local snacks_rename = require("snacks.rename")
    local items = pending.items or {}
    if #items == 0 then return nil end  -- nothing to do; stay in dest picker
    local moved = 0
    for _, src in ipairs(items) do
      if src.file then
        snacks_rename.rename_file({
          from = src.file,
          to   = vim.fs.joinpath(target, vim.fs.basename(src.file)),
        })
        moved = moved + 1
      end
    end
    vim.notify(("[explore] moved %d item(s) → %s"):format(moved, target))
    vim.schedule(function()
      local R = require("router")
      R.abort()
      R.open(pending.source_node or "files_explore_flat",
        { nav = pending.source_nav or { scope = { target }, target = "file", mode = "flat" } },
        { prompt = "" })
    end)
    return nil
  end
  -- No pending: open in oil; fall back to dive if oil isn't installed.
  if not require("router.oil").open(item.dir) then
    require("router.renderer")._dive({ dir = item.dir }, require("router"))
  end
  return nil
end

local function recursive_actions()
  local a = {}
  for _, x in ipairs(std_actions) do a[#a + 1] = x end
  a[#a + 1] = mode_toggle_action()
  a[#a + 1] = target_toggle_action()
  return a
end

local function flat_actions()
  local a = {}
  for _, x in ipairs(std_actions) do a[#a + 1] = x end
  a[#a + 1] = mode_toggle_action()
  a[#a + 1] = target_toggle_action()
  return a
end

local function dirs_title(base)
  return function(ctx)
    local pending = ctx and ctx.nav and ctx.nav.pending
    if pending and pending.kind == "move" then
      return ("%s → Move %d to:"):format(base, #(pending.items or {}))
    end
    return base
  end
end

return {
  parent = "root",
  entry  = { id = "files_explore", label = "Explore files" },
  nodes = {
    files_explore = {
      title       = "Explore",
      presentation = { list_density = "compact" },
      source      = "files",
      scopeable   = true,
      diveable    = true,
      picker_opts = function(ctx) return { dirs = scope_dirs(ctx) } end,
      actions     = recursive_actions(),
      footer = function() return { require("router.footer").cwd() } end,
    },
    files_explore_flat = {
      title     = "Explore (flat)",
      presentation = { list_density = "compact" },
      scopeable = true,
      diveable  = true,
      cache     = false,
      items     = function(ctx) return explore.flat_items(scope_dirs(ctx)) end,
      actions   = flat_actions(),
      on_confirm = function(item)
        if item and item.file then open_file(item); return nil end
        return nil
      end,
      footer = function() return { require("router.footer").cwd() } end,
    },
    dirs_explore = {
      title       = dirs_title("Explore [dirs]"),
      presentation = { list_density = "compact" },
      scopeable   = true,
      diveable    = true,
      cache       = false,
      items       = function(ctx) return explore.dirs_recursive(scope_dirs(ctx)) end,
      actions     = recursive_actions(),
      on_confirm  = on_dir_confirm,
      footer = function() return { require("router.footer").cwd() } end,
    },
    dirs_explore_flat = {
      title     = dirs_title("Explore (flat) [dirs]"),
      presentation = { list_density = "compact" },
      scopeable = true,
      diveable  = true,
      cache     = false,
      items     = function(ctx) return explore.flat_items(scope_dirs(ctx), "dir") end,
      actions   = flat_actions(),
      on_confirm = on_dir_confirm,
      footer = function() return { require("router.footer").cwd() } end,
    },
  },
}
