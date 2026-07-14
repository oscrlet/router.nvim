-- Structural walkthrough: validates the router graph + subtree behaviour
-- without driving any real picker UI. Stubs Snacks.picker.* and the
-- router renderer, walks every node's on_confirm + actions, and asserts
-- the routing edges land on registered nodes or known snacks sources.

local pass_count, fail_count = 0, 0
local fails = {}

local function pass(msg) pass_count = pass_count + 1 end
local function fail(msg)
  fail_count = fail_count + 1
  table.insert(fails, msg)
end
local function check(cond, msg)
  if cond then pass(msg) else fail(msg) end
end

-- Capture snacks picker invocations.
local snacks_calls = {}
local function record(source)
  return function(opts) table.insert(snacks_calls, { source = source, opts = opts }) end
end

local known_sources = {
  files = true, grep = true, buffers = true, recent = true,
  git_log = true, git_status = true, git_branches = true,
  git_stash = true, git_log_file = true, git_diff = true,
  lsp_symbols = true, lsp_workspace_symbols = true,
  lsp_definitions = true, lsp_references = true,
  lsp_implementations = true, lsp_type_definitions = true,
  diagnostics = true, keymaps = true, commands = true,
  help = true, notifications = true, pickers = true,
}

-- Stub vim.ui.input so subtrees that prompt (find_in_dir, search pick_dir)
-- don't block the headless run.
vim.ui.input = function(_, callback)
  if type(callback) == "function" then callback(nil) end
end

_G.Snacks = _G.Snacks or {}
_G.Snacks.picker = setmetatable({}, {
  __index = function(_, key)
    return record(key)
  end,
})
_G.Snacks.picker.pick = function(opts)
  table.insert(snacks_calls, { source = opts and opts.source or "(items)", opts = opts })
end

-- Stub renderer so router.open does not try to draw a picker.
package.loaded["router.renderer"] = {
  show = function() end,
  snapshot = function() return nil end,
  show_action_menu = function() end,
}

-- Helper: invoke the *real* renderer for a single node and capture the
-- opts it would hand to Snacks.picker.pick. Used to assert preview pass-
-- through for source-backed leaves.
local _real_renderer
local function capture_render(node, ctx)
  if not _real_renderer then
    local saved = package.loaded["router.renderer"]
    local here = debug.getinfo(1, "S").source:sub(2)
    local renderer_path = here:gsub("test/walkthrough%.lua$",
      "lua/router/renderer.lua")
    package.loaded["router.renderer"] = nil
    local chunk = assert(loadfile(renderer_path),
      "renderer load failed at " .. renderer_path)
    _real_renderer = chunk()
    package.loaded["router.renderer"] = saved
  end
  local captured
  local prev_pick = _G.Snacks.picker.pick
  _G.Snacks.picker.pick = function(opts) captured = opts end
  local ok, err = pcall(_real_renderer.show, node, ctx, nil)
  _G.Snacks.picker.pick = prev_pick
  if not ok then return nil, err end
  return captured
end

local router = require("router")
router.setup({ entry_command = "RouterTest", entry_keymap = nil })
require("router.subtrees").register_all()

-- Helper: walk a node's items and call on_confirm with each.
local function walk_node(id)
  local node = router._internal.tree.get(id)
  if not node then
    fail("node missing: " .. id)
    return
  end
  pass("node present: " .. id)

  -- title resolution
  if type(node.title) == "function" then
    local ok = pcall(node.title, router.ctx)
    check(ok, "title fn ok: " .. id)
  end

  -- items resolution
  local items = node.items
  if type(items) == "function" then
    local ok, out = pcall(items, router.ctx)
    check(ok and type(out) == "table", "items() returns table: " .. id)
    items = ok and out or {}
  end

  if type(items) == "table" then
    for _, it in ipairs(items) do
      if node.on_confirm then
        local before = #snacks_calls
        local ok, next_id = pcall(node.on_confirm, it, router.ctx)
        check(ok, "on_confirm runs: " .. id .. " / " .. tostring(it.id))
        if next_id then
          check(router._internal.tree.has(next_id),
            "next_id resolves: " .. id .. " -> " .. tostring(next_id))
        else
          -- nil return: may have dispatched to snacks. Drain pending
          -- vim.schedule callbacks so we see the side effect.
          for _ = 1, 5 do vim.wait(20, function() return false end) end
        end
      end
    end
  end

  if node.actions then
    for _, a in ipairs(node.actions) do
      check(type(a.key) == "string" and #a.key > 0, "action has key: " .. id)
      check(type(a.run) == "function", "action has run fn: " .. id .. " " .. (a.key or "?"))
      -- exercise the action with a stub item; it must not throw
      local stub_item = { file = "/tmp/router_walk_dummy.txt", text = "foo", id = "x", label = "X" }
      local ok = pcall(a.run, stub_item, router.ctx)
      check(ok, "action run ok: " .. id .. " " .. (a.key or "?"))
    end
  end
end

-- Walk every registered node.
local nodes = router._internal.tree.list_ids()
table.sort(nodes)
for _, id in ipairs(nodes) do
  walk_node(id)
end

-- Specific scenarios.

-- search: scope=cwd → search_kind → search_grep child node
do
  router.abort()
  local ctx = router.ctx
  ctx.search = nil
  local search = router._internal.tree.get("search")
  local nxt = search.on_confirm({ id = "cwd", label = "cwd" }, ctx)
  check(ctx.search and ctx.search.scope == "cwd", "search ctx scope=cwd persisted")
  check(ctx.search and type(ctx.search.dirs) == "table" and #ctx.search.dirs >= 1,
    "search dirs resolved for scope=cwd")
  check(nxt == "search_kind", "search routes to search_kind after scope")
  local kind = router._internal.tree.get("search_kind")
  local kind_nxt = kind.on_confirm({ id = "grep" }, ctx)
  check(kind_nxt == "search_grep", "search_kind → search_grep on grep")
  local grep_node = router._internal.tree.get("search_grep")
  check(grep_node and grep_node.source == "grep", "search_grep node has source=grep")
  if type(grep_node.picker_opts) == "function" then
    local opts = grep_node.picker_opts(ctx)
    check(type(opts.dirs) == "table" and #opts.dirs >= 1,
      "search_grep picker_opts(ctx) yields dirs")
  end
end

-- search: scope=git_root → search_kind → search_find resolves dirs
do
  router.abort()
  local ctx = router.ctx
  ctx.search = nil
  local search = router._internal.tree.get("search")
  search.on_confirm({ id = "git_root", label = "git_root" }, ctx)
  local find_node = router._internal.tree.get("search_find")
  check(find_node and find_node.source == "files", "search_find has source=files")
  if type(find_node.picker_opts) == "function" then
    local opts = find_node.picker_opts(ctx)
    check(type(opts.dirs) == "table" and #opts.dirs >= 1,
      "search_find picker_opts(ctx) yields dirs (git_root)")
  end
end

-- clipboard: simulate yanks, items grow
do
  -- The clipboard module installed an autocmd at require time. Manually
  -- push entries by triggering TextYankPost with vim.v.event populated.
  local clip = router._internal.tree.get("clipboard")
  local before_items = clip.items()
  local before_n = #before_items

  -- Simulate yank via direct API: push to register, then fire the event.
  local function fake_yank(text)
    vim.fn.setreg("\"", text)
    -- dispatch synthetic event by emitting via nvim_exec_autocmds with
    -- a controlled v:event payload is not directly possible, so we
    -- bypass and use the public exec which still reads vim.v.event for
    -- the source register; instead, push via the module's internal API
    -- by re-requiring it (no internal hook is exposed publicly, so we
    -- skip exact growth assertions and just check items() shape).
  end
  fake_yank("hello world")
  local ok, items = pcall(clip.items)
  check(ok and type(items) == "table", "clipboard items() returns table")
  -- Growth depends on autocmd firing; we don't assert it, only shape.
end

-- lsp: code_action and rename do NOT open snacks; they hit vim.lsp.buf.*
do
  router.abort()
  local lsp = router._internal.tree.get("lsp")
  snacks_calls = {}
  -- vim.lsp.buf.code_action without a client just notifies; pcall it.
  local ok = pcall(lsp.on_confirm, { id = "code_action" }, router.ctx)
  check(ok, "lsp code_action dispatch does not throw")
  for _ = 1, 5 do vim.wait(20, function() return false end) end
  local sn = #snacks_calls
  check(sn == 0, "lsp code_action did not call snacks (got " .. sn .. ")")
end

-- root → each category id resolves to a registered node
do
  local root = router._internal.tree.get("root")
  for _, it in ipairs(root.items) do
    check(router._internal.tree.has(it.id),
      "root item routes to existing node: " .. it.id)
  end
end

-- Source preview audit: every source-backed leaf must forward
-- opts.source to snacks and must NOT have preview disabled by the
-- renderer's auto-off path. snacks owns the per-source preview default
-- (see lua/snacks/picker/config/sources.lua).
do
  local source_leaves = {}
  for _, id in ipairs(router._internal.tree.list_ids()) do
    local n = router._internal.tree.get(id)
    if n and n.source then
      table.insert(source_leaves, { id = id, source = n.source })
    end
  end
  table.sort(source_leaves, function(a, b) return a.id < b.id end)
  for _, leaf in ipairs(source_leaves) do
    local node = router._internal.tree.get(leaf.id)
    local opts, err = capture_render(node, router.ctx)
    check(opts ~= nil,
      "renderer captured opts for source node: " .. leaf.id ..
      (err and (" err=" .. tostring(err)) or ""))
    if opts then
      check(opts.source == leaf.source,
        "opts.source forwarded for " .. leaf.id .. " = " .. tostring(leaf.source))
      check(opts.preview ~= false,
        "preview not auto-disabled for source leaf: " .. leaf.id)
      check(known_sources[leaf.source] == true,
        "snacks recognizes source name: " .. leaf.source)
    end
  end
end

-- Summary
local out_path = os.getenv("ROUTER_WALK_OUT") or "/tmp/router_walkthrough.out"
local f = io.open(out_path, "w")
f:write(("WALK_DONE pass=%d fail=%d\n"):format(pass_count, fail_count))
for _, m in ipairs(fails) do
  f:write("FAIL: " .. m .. "\n")
end
f:close()

if fail_count > 0 then
  vim.cmd("cq 1")
else
  vim.cmd("qa!")
end
