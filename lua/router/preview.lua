-- Built-in preview helpers for router-owned (custom-item) nodes.
--
-- The renderer calls these automatically when an item carries a
-- recognisable hint:
--   * item.target_node      → render a peek of the destination node
--                             (used for menu items that navigate)
--   * item.dir / item.path  → render a directory listing
--                             (used for zoxide / project pickers)
--
-- Subtree authors can also use them directly:
--   node.preview = require("router.preview").node_peek
--
-- Each helper returns a snacks preview ctx-function. The ctx-function
-- does its work via item.preview = { text, ft } (the "preview" preset
-- in snacks).

local M = {}

local function preview_text(text, ft)
  return { text = text or "", ft = ft or "text" }
end

-- ---------------------------------------------------------------------------
-- node_peek: peek into a target router node (its title, items, source, …)
-- ---------------------------------------------------------------------------

local function node_summary(node, target_id)
  if not node then
    return ("Node `%s` is not registered."):format(target_id)
  end
  local lines = {}
  local title = node.title
  if type(title) == "function" then
    local ok, t = pcall(title, require("router").ctx)
    title = ok and t or target_id
  end
  table.insert(lines, "# " .. tostring(title or target_id))
  table.insert(lines, "")

  if node.source then
    table.insert(lines, "Source: `" .. node.source .. "`")
    table.insert(lines, "")
    table.insert(lines, "Backed by snacks.picker — opens with the per-source")
    table.insert(lines, "default layout, format, and preview.")
    return table.concat(lines, "\n")
  end

  -- Custom-item node: list children.
  local items = node.items
  if type(items) == "function" then
    local ok, out = pcall(items, require("router").ctx)
    items = ok and out or {}
  end
  if type(items) == "table" and #items > 0 then
    table.insert(lines, ("Children (%d):"):format(#items))
    for i, it in ipairs(items) do
      if i > 16 then
        table.insert(lines, ("  … %d more"):format(#items - 16))
        break
      end
      local label = it.label or it.text or it.id or tostring(i)
      table.insert(lines, "  - " .. label)
    end
  else
    table.insert(lines, "_(no items)_")
  end

  if node.actions and #node.actions > 0 then
    table.insert(lines, "")
    table.insert(lines, ("Actions (%d):"):format(#node.actions))
    for _, a in ipairs(node.actions) do
      table.insert(lines, ("  %-12s %s"):format(a.key or "", a.desc or ""))
    end
  end

  return table.concat(lines, "\n")
end

-- Snacks preview ctx-function for nodes referenced by item.target_node.
function M.node_peek(ctx)
  local item = ctx.item
  local target = item.target_node
  if not target then
    ctx.preview:reset()
    ctx.preview:set_lines({ "" })
    return
  end
  local ok, router = pcall(require, "router")
  local tree = ok and router._internal and router._internal.tree or nil
  local node = tree and tree.get(target) or nil
  ctx.preview:reset()
  local text = node_summary(node, target)
  ctx.preview:set_lines(vim.split(text, "\n"))
  ctx.preview:highlight({ ft = "markdown" })
end

-- ---------------------------------------------------------------------------
-- dir_peek: list the directory pointed to by item.dir / item.path
-- ---------------------------------------------------------------------------

--- Builtin readdir tree fallback when no external tool is available.
---@param path string
---@param max integer
---@return string[]
local function builtin_tree(path, max)
  local entries = {}
  local handle = vim.uv.fs_scandir(path)
  if not handle then
    return { "Cannot open: " .. path }
  end
  while #entries < max do
    local name, t = vim.uv.fs_scandir_next(handle)
    if not name then break end
    table.insert(entries, { name = name, type = t or "?" })
  end
  table.sort(entries, function(a, b)
    if a.type ~= b.type then return a.type == "directory" end
    return a.name < b.name
  end)
  local lines = { path, ("%d entries"):format(#entries), "" }
  for _, e in ipairs(entries) do
    local marker = e.type == "directory" and "/" or
                   (e.type == "link" and "@" or " ")
    table.insert(lines, ("  %s%s"):format(e.name, marker))
  end
  if #entries == max then
    table.insert(lines, "")
    table.insert(lines, ("  … truncated at %d"):format(max))
  end
  return lines
end

--- Build the argv for a given preview command and path.
---@param cmd string  "eza" | "tree" | "fd"
---@param path string
---@param depth integer
---@return string[]
local function tree_argv(cmd, path, depth)
  if cmd == "eza" then
    return { "eza", "--tree", "--level=" .. depth, "--color=never", path }
  elseif cmd == "tree" then
    return { "tree", "-L", tostring(depth), "--noreport", path }
  elseif cmd == "fd" then
    return { "fd", ".", path, "--max-depth", tostring(depth) }
  end
end

--- Pick the first executable preview command honoring user preference.
---@param pref string
---@return string|nil
local function pick_cmd(pref)
  local order
  if pref == "tree" then
    order = { "tree", "eza", "fd" }
  elseif pref == "fd" then
    order = { "fd", "eza", "tree" }
  elseif pref == "builtin" then
    return nil
  else
    order = { "eza", "tree", "fd" }
  end
  for _, c in ipairs(order) do
    if vim.fn.executable(c) == 1 then return c end
  end
  return nil
end

-- Result cache: key = path|depth|cmd → { lines, expires_at }.
-- Hits return synchronously; misses kick off vim.system and fill the
-- cache asynchronously so holding j/k never blocks the UI thread (and,
-- by extension, never delays <Esc>).
local _cache = {}
local _last_token = 0

local function cache_get(key)
  local hit = _cache[key]
  if hit and hit.expires_at > os.time() then return hit.lines end
  return nil
end

local function cache_put(key, lines, ttl)
  _cache[key] = { lines = lines, expires_at = os.time() + (ttl or 60) }
end

function M._reset_cache() _cache = {} end

-- Snacks-style directory listing: devicons + per-entry highlight via
-- virt_text extmarks (mirrors snacks.picker.preview.directory), using only
-- the public Snacks.util.icon. Needs the preview buffer (ctx.buf). Returns
-- true if it rendered; false → caller falls back to the plain text tree.
local dir_ns = vim.api.nvim_create_namespace("router_dir_peek")

local function scandir_sorted(path, max)
  local entries, h = {}, vim.uv.fs_scandir(path)
  if not h then return entries end
  while #entries < max do
    local name, t = vim.uv.fs_scandir_next(h)
    if not name then break end
    entries[#entries + 1] = { name = name, type = t or "?" }
  end
  table.sort(entries, function(a, b)
    if a.type ~= b.type then return a.type == "directory" end
    return a.name < b.name
  end)
  return entries
end

local function has_icons()
  local S = _G.Snacks
  return S and S.util and type(S.util.icon) == "function"
end

-- Paint one directory's entries as devicon virt_text extmarks starting at
-- `offset` (0-based row). Caller must have pre-allocated blank lines.
local function paint_entries(buf, offset, entries)
  local S = _G.Snacks
  for i, e in ipairs(entries) do
    local is_dir = e.type == "directory"
    local icon, ihl = S.util.icon(e.name, is_dir and "directory" or "file")
    pcall(vim.api.nvim_buf_set_extmark, buf, dir_ns, offset + i - 1, 0, {
      virt_text = { { (icon or "") .. " ", ihl }, { e.name, is_dir and "Directory" or nil } },
    })
  end
end

local function render_dir_icons(ctx, path)
  local buf = ctx.buf
  if not buf or not vim.api.nvim_buf_is_valid(buf) or not has_icons() then return false end

  local entries = scandir_sorted(path, 500)
  local blank = {}
  for _ = 1, math.max(#entries, 1) do blank[#blank + 1] = "" end
  ctx.preview:set_lines(blank)

  pcall(vim.api.nvim_buf_clear_namespace, buf, dir_ns, 0, -1)
  paint_entries(buf, 0, entries)
  return true
end

function M.dir_peek(ctx)
  local item = ctx.item
  local path = item.dir or item.path
  ctx.preview:reset()
  if not path or vim.fn.isdirectory(path) == 0 then
    ctx.preview:set_lines({ "Not a directory: " .. tostring(path) })
    return
  end

  local cfg_ok, router_cfg = pcall(function() return require("router.config").get() end)
  local cmd_pref = "eza"
  local ttl = 60
  if cfg_ok and router_cfg then
    if router_cfg.preview and router_cfg.preview.command then
      cmd_pref = router_cfg.preview.command
    end
    if router_cfg.preview_cache_ttl then ttl = router_cfg.preview_cache_ttl end
  end

  local depth = 2
  local cmd = pick_cmd(cmd_pref)
  local key = path .. "|" .. depth .. "|" .. (cmd or "builtin")

  local hit = cache_get(key)
  if hit then
    ctx.preview:set_lines(hit)
    return
  end

  -- No external tool (command="builtin", or none installed) → render the
  -- readdir listing ourselves. Prefer the icon+color rendering (extmarks);
  -- fall back to plain text when the preview buffer / Snacks.util.icon
  -- aren't available. Not line-cached: extmarks aren't lines, and a sync
  -- readdir is cheap.
  if not cmd then
    if render_dir_icons(ctx, path) then return end
    ctx.preview:set_lines(builtin_tree(path, 200))
    return
  end

  -- Show a placeholder while the async shell runs. Only the freshest
  -- request is allowed to write its lines back to the preview pane —
  -- stale completions still fill the cache (cheap freebie) but won't
  -- stomp on whatever item the user is now focused on.
  ctx.preview:set_lines({ "Loading " .. path .. " …" })
  _last_token = _last_token + 1
  local my_token = _last_token

  vim.system(tree_argv(cmd, path, depth), { text = true }, vim.schedule_wrap(function(out)
    local lines
    if out and out.code == 0 and out.stdout and out.stdout ~= "" then
      lines = vim.split(out.stdout, "\n", { trimempty = true })
    else
      lines = builtin_tree(path, 200)
    end
    cache_put(key, lines, ttl)
    if my_token == _last_token then
      pcall(function() ctx.preview:set_lines(lines) end)
    end
  end))
end

-- dirs_peek: expand MULTIPLE directories as sections — a header per section
-- + that directory's entries (devicon virt_text when ctx.buf + Snacks.util
-- are available, else plain indented text). Used to expand every project
-- root in a session / tab preview with the same look as dir_peek.
--   sections = { { label = string, path = string }, ... }
--   opts.header = { markdown lines } prepended above the sections
--   opts.ft     = filetype for the whole buffer (e.g. "markdown") so the
--                 header + `## label` section titles render styled
-- Section titles are emitted as markdown `## label`; directory entries are
-- devicon virt_text on empty lines (so markdown styling + icons coexist).
function M.dirs_peek(ctx, sections, opts)
  opts = opts or {}
  ctx.preview:reset()
  sections = sections or {}
  local header = opts.header or {}
  if #sections == 0 and #header == 0 then
    ctx.preview:set_lines({ "(no projects)" })
    return
  end

  local buf = ctx.buf
  local icons = buf and vim.api.nvim_buf_is_valid(buf) and has_icons()

  local lines, plan = {}, {}
  for _, h in ipairs(header) do lines[#lines + 1] = h end
  if #header > 0 and #sections > 0 then lines[#lines + 1] = "" end

  for si, sec in ipairs(sections) do
    if si > 1 then lines[#lines + 1] = "" end
    lines[#lines + 1] = "## " .. (sec.label or sec.path or "?")
    local entries = (sec.path and vim.fn.isdirectory(sec.path) == 1)
      and scandir_sorted(sec.path, 200) or {}
    local offset = #lines
    if icons then
      for _ = 1, #entries do lines[#lines + 1] = "" end
      plan[#plan + 1] = { offset = offset, entries = entries }
    else
      for _, e in ipairs(entries) do
        lines[#lines + 1] = "    " .. e.name .. (e.type == "directory" and "/" or "")
      end
    end
  end

  ctx.preview:set_lines(lines)
  if opts.ft then pcall(function() ctx.preview:highlight({ ft = opts.ft }) end) end
  if icons then
    pcall(vim.api.nvim_buf_clear_namespace, buf, dir_ns, 0, -1)
    for _, p in ipairs(plan) do paint_entries(buf, p.offset, p.entries) end
  end
end

-- ---------------------------------------------------------------------------
-- Auto-attach decision used by the renderer.
-- ---------------------------------------------------------------------------

-- Pick a preview function based on the items' shape. Returns nil when
-- none of the items carries a recognised hint, so the renderer can keep
-- preview off (no point lighting up an empty pane).
function M.auto(items)
  if type(items) ~= "table" then return nil end
  local has_target, has_dir = false, false
  for _, it in ipairs(items) do
    if not has_target and it.target_node then has_target = true end
    if not has_dir and (it.dir or it.path) then has_dir = true end
    if has_target and has_dir then break end
  end
  -- node_peek wins when both are present (router-layer menus where each
  -- entry is also a directory should show the destination, not the cwd).
  if has_target then return M.node_peek end
  if has_dir then return M.dir_peek end
  return nil
end

return M
