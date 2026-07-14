-- Asserts that every source-backed leaf in the registered router tree
-- forwards opts.source to snacks and does NOT carry router-injected
-- format/items/preview overrides — snacks owns the per-source preview
-- pipeline (see lua/snacks/picker/config/sources.lua) and the renderer
-- must let those defaults through.

-- Known snacks sources we wrap. New entries should be added when a new
-- subtree starts wrapping a new source.
local KNOWN_SOURCES = {
  files = true, grep = true, buffers = true, recent = true,
  git_log = true, git_status = true, git_branches = true,
  git_stash = true, git_log_file = true, git_diff = true,
  lsp_symbols = true, lsp_workspace_symbols = true,
  lsp_definitions = true, lsp_references = true,
  lsp_implementations = true, lsp_type_definitions = true,
  diagnostics = true, keymaps = true, commands = true,
  help = true, notifications = true, pickers = true,
  lines = true, marks = true, highlights = true, grep_word = true,
  zoxide = true,
}

-- Stub vim.ui.input so prompting subtrees never block headless run.
vim.ui.input = function(_, callback)
  if type(callback) == "function" then callback(nil) end
end

_G.Snacks = _G.Snacks or {}
_G.Snacks.picker = _G.Snacks.picker or setmetatable({}, {
  __index = function(_, _) return function(_) end end,
})
_G.Snacks.picker.pick = _G.Snacks.picker.pick or function(_) end

-- Force a fresh router tree so this spec stands alone regardless of
-- ordering with other spec files in the directory.
for k, _ in pairs(package.loaded) do
  if k == "router" or k:sub(1, 7) == "router." then
    package.loaded[k] = nil
  end
end

local router = require("router")
router.setup({ entry_command = "RouterPreviewAudit", entry_keymap = nil })
require("router.subtrees").register_all()
local renderer = require("router.renderer")

local function get_node(id)
  local raw = router._internal.tree.get(id)
  if not raw then return nil end
  return vim.tbl_extend("force", { _id = id }, raw)
end

local function source_leaves()
  local out = {}
  for _, id in ipairs(router._internal.tree.list_ids()) do
    local n = router._internal.tree.get(id)
    if n and n.source then
      table.insert(out, { id = id, node = get_node(id) })
    end
  end
  table.sort(out, function(a, b) return a.id < b.id end)
  return out
end

local function capture(node)
  local captured
  local prev = _G.Snacks.picker.pick
  _G.Snacks.picker.pick = function(opts) captured = opts end
  local ok, err = pcall(renderer.show, node, router.ctx, nil)
  _G.Snacks.picker.pick = prev
  if not ok then return nil, err end
  return captured
end

describe("router preview audit", function()
  it("registers at least one source-backed leaf per known category",
    function()
      local leaves = source_leaves()
      assert.is_true(#leaves > 0, "no source-backed leaves registered")
    end)

  it("every source-backed leaf forwards opts.source and respects "
     .. "snacks per-source preview default", function()
    for _, leaf in ipairs(source_leaves()) do
      local opts, err = capture(leaf.node)
      assert.is_nil(err, "renderer raised on " .. leaf.id .. ": "
        .. tostring(err))
      assert.is_table(opts, "no opts captured for " .. leaf.id)
      assert.equals(leaf.node.source, opts.source,
        "opts.source mismatch on " .. leaf.id)
      -- The router never owns items/format for source-backed nodes;
      -- snacks resolves them via the source pipeline.
      assert.is_nil(opts.items, "router injected items on " .. leaf.id)
      assert.is_nil(opts.finder, "router injected finder on " .. leaf.id)
      assert.is_nil(opts.format, "router injected format on " .. leaf.id)
      -- preview must not be forced off; snacks default (or picker_opts
      -- explicit value) wins.
      assert.is_true(opts.preview ~= false,
        "preview disabled on source leaf " .. leaf.id)
      -- And the source name is one snacks knows about.
      assert.is_true(KNOWN_SOURCES[leaf.node.source] == true,
        "unknown source name " .. tostring(leaf.node.source)
        .. " on " .. leaf.id)
    end
  end)

  it("custom-item nodes get router-owned format; preview pane follows "
     .. "router.preview.auto on the items", function()
    -- "files" subtree menu has child_prefix='files_', so its items get
    -- target_node auto-filled by the renderer. router.preview.auto
    -- recognises that and turns the preview pane ON with node_peek.
    local node = get_node("files")
    assert.is_table(node, "files menu node missing — subtree not loaded")
    assert.is_nil(node.source)
    local opts = capture(node)
    assert.is_table(opts)
    assert.is_nil(opts.source)
    assert.is_function(opts.format, "format missing on custom-item node")
    -- Router wires custom-item nodes via opts.finder (a function) rather
    -- than opts.items (a static table) so `picker:find({ refresh = true })`
    -- — driven by `after = "refresh"` actions — can re-resolve mutated
    -- state in place.
    assert.is_function(opts.finder)
    assert.is_nil(opts.items)
    local items = opts.finder()
    assert.is_table(items)
    -- preview pane on, fed by router.preview.node_peek.
    assert.is_function(opts.preview,
      "files menu items carry target_node hints; preview should be a "
      .. "ctx-function rather than off")
    assert.is_true(opts.layout.preview)
  end)

  it("clipboard custom-item node opts back into preview via picker_opts",
    function()
      local node = get_node("clipboard")
      assert.is_table(node)
      assert.is_nil(node.source)
      local opts = capture(node)
      assert.is_table(opts)
      -- picker_opts overrides router's default-off; "preview" preset wins.
      assert.equals("preview", opts.preview)
      assert.is_table(opts.layout)
      assert.is_true(opts.layout.preview == true)
    end)
end)
