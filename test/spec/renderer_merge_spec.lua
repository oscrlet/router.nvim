-- Asserts the layered merge order documented on router.config:
--   1. snacks defaults / per-source / Snacks.config.picker
--   2. cfg.default_layout / cfg.default_preview
--   3. node.layout / node.preview
--   4. node.picker_opts
-- The renderer must respect that order; in particular, cfg.default_*
-- must NEVER overwrite what the node already pins, and the renderer
-- must NOT reintroduce the legacy open-ended cfg.snacks fill-in path
-- that previously stomped on the user's snacks.setup.

-- Stub snacks: capture the opts handed to Snacks.picker.pick.
_G.Snacks = _G.Snacks or {}
_G.Snacks.picker = _G.Snacks.picker or setmetatable({}, {
  __index = function(_, _) return function(_) end end,
})

local function fresh()
  for k in pairs(package.loaded) do
    if k == "router" or k:sub(1, 7) == "router." then
      package.loaded[k] = nil
    end
  end
  local r = require("router")
  r.setup({ entry_command = "RouterMergeSpec", entry_keymap = nil })
  return r, require("router.renderer"), require("router.config")
end

local function capture(renderer, node, ctx)
  local got
  local prev = _G.Snacks.picker.pick
  _G.Snacks.picker.pick = function(opts) got = opts end
  local ok, err = pcall(renderer.show, node, ctx, nil)
  _G.Snacks.picker.pick = prev
  assert.is_true(ok, "renderer raised: " .. tostring(err))
  return got
end

describe("router.renderer merge order", function()
  it("with no overrides at all, source nodes pass through cleanly",
    function()
      local r, renderer, cfg = fresh()
      cfg.values.default_layout = nil
      cfg.values.default_preview = nil
      local node = vim.tbl_extend("force", { _id = "x" },
        { source = "files", title = "Files" })
      local opts = capture(renderer, node, r.ctx)
      assert.equals("files", opts.source)
      assert.is_nil(opts.layout,
        "renderer must not inject layout on source nodes when nothing "
        .. "is configured (regression guard for cfg.snacks leak)")
      assert.is_nil(opts.preview)
    end)

  it("cfg.default_layout fills in only when node has none", function()
    local r, renderer, cfg = fresh()
    cfg.values.default_layout = { preset = "vertical" }
    local node = vim.tbl_extend("force", { _id = "x" },
      { source = "files", title = "Files" })
    local opts = capture(renderer, node, r.ctx)
    assert.same({ preset = "vertical" }, opts.layout)
  end)

  it("node.layout wins over cfg.default_layout", function()
    local r, renderer, cfg = fresh()
    cfg.values.default_layout = { preset = "vertical" }
    local node = vim.tbl_extend("force", { _id = "x" }, {
      source = "files", title = "Files",
      layout = { preset = "ivy" },
    })
    local opts = capture(renderer, node, r.ctx)
    assert.same({ preset = "ivy" }, opts.layout)
  end)

  it("picker_opts wins over node.layout", function()
    local r, renderer, cfg = fresh()
    cfg.values.default_layout = { preset = "vertical" }
    local node = vim.tbl_extend("force", { _id = "x" }, {
      source = "files", title = "Files",
      layout = { preset = "ivy" },
      picker_opts = { layout = { preset = "telescope" } },
    })
    local opts = capture(renderer, node, r.ctx)
    assert.same({ preset = "telescope" }, opts.layout)
  end)

  it("custom-item node: preview defaults off, layout wraps preset string",
    function()
      local r, renderer, cfg = fresh()
      cfg.values.default_layout = "router_block"
      local node = vim.tbl_extend("force", { _id = "x" }, {
        title = "Menu",
        items = { { id = "a", label = "A" } },
      })
      local opts = capture(renderer, node, r.ctx)
      -- preview off because preview hint is unset and node has no source
      assert.is_false(opts.preview)
      -- string preset got promoted into a table with preview=false too
      assert.is_table(opts.layout)
      assert.equals("router_block", opts.layout.preset)
      assert.is_false(opts.layout.preview)
    end)

  it("source node + cfg.default_preview = false forces preview off",
    function()
      local r, renderer, cfg = fresh()
      cfg.values.default_preview = false
      local node = vim.tbl_extend("force", { _id = "x" },
        { source = "files", title = "Files" })
      local opts = capture(renderer, node, r.ctx)
      assert.is_false(opts.preview)
    end)

  it("source node + node.preview = 'preview' overrides cfg.default_preview",
    function()
      local r, renderer, cfg = fresh()
      cfg.values.default_preview = false
      local node = vim.tbl_extend("force", { _id = "x" }, {
        source = "files", title = "Files", preview = "preview",
      })
      local opts = capture(renderer, node, r.ctx)
      assert.equals("preview", opts.preview)
    end)

  it("config no longer exposes a cfg.snacks leak", function()
    local _, _, cfg = fresh()
    assert.is_nil(cfg.values.snacks,
      "cfg.snacks was removed; use cfg.default_layout / "
      .. "cfg.default_preview / node.layout / node.preview / "
      .. "node.picker_opts instead")
  end)

  it("custom-item node with snacks_format routes via snacks_format (no format_item)",
    function()
      local r, renderer = fresh()
      local node = vim.tbl_extend("force", { _id = "x" }, {
        title = "T",
        items = { { file = "a.lua" } },
        snacks_format = "files",
      })
      local opts = capture(renderer, node, r.ctx)
      assert.equals("files", opts.snacks_format)
      assert.is_nil(opts.format,
        "format_item must NOT be set when snacks_format drives rendering")
    end)

  it("custom-item node without snacks_format keeps format_item", function()
    local r, renderer = fresh()
    local node = vim.tbl_extend("force", { _id = "x" }, {
      title = "T",
      items = { { id = "a", label = "A" } },
    })
    local opts = capture(renderer, node, r.ctx)
    assert.is_function(opts.format)
    assert.is_nil(opts.snacks_format)
  end)
end)
