-- Asserts router.preview.auto + the renderer wire-up:
--   * items with item.target_node → node_peek
--   * items with item.dir / item.path → dir_peek
--   * items with neither → preview off (current behaviour preserved)
-- Also asserts node.child_prefix auto-fills item.target_node so menu
-- subtree authors do not need to annotate each item.

_G.Snacks = _G.Snacks or {}
_G.Snacks.picker = _G.Snacks.picker or setmetatable({}, {
  __index = function(_, _) return function(_) end end,
})

-- Reset everything except router.preview so the function references
-- captured by the renderer remain identical to what the spec compares
-- against (preview helpers are stateless — keeping them across fresh()
-- calls is harmless).
local function fresh()
  for k in pairs(package.loaded) do
    if (k == "router" or k:sub(1, 7) == "router.")
      and k ~= "router.preview" then
      package.loaded[k] = nil
    end
  end
  local r = require("router")
  r.setup({ entry_command = "RouterPreviewAuto", entry_keymap = nil })
  return r, require("router.renderer")
end

local preview = require("router.preview")

local function capture(renderer, node, ctx)
  local got
  local prev = _G.Snacks.picker.pick
  _G.Snacks.picker.pick = function(opts) got = opts end
  pcall(renderer.show, node, ctx, nil)
  _G.Snacks.picker.pick = prev
  return got
end

describe("router.preview.auto", function()
  it("returns node_peek when any item has target_node", function()
    assert.equals(preview.node_peek,
      preview.auto({ { id = "a", target_node = "x" } }))
  end)

  it("returns dir_peek when any item has dir/path", function()
    assert.equals(preview.dir_peek,
      preview.auto({ { id = "a", dir = "/tmp" } }))
    assert.equals(preview.dir_peek,
      preview.auto({ { id = "a", path = "/tmp" } }))
  end)

  it("returns nil when no item carries hints", function()
    assert.is_nil(preview.auto({ { id = "a" }, { id = "b" } }))
    assert.is_nil(preview.auto({}))
    assert.is_nil(preview.auto(nil))
  end)

  it("node_peek wins over dir_peek when both signals present", function()
    -- A menu where each entry is also a directory: navigation target
    -- is more interesting than the cwd it happens to point at.
    assert.equals(preview.node_peek, preview.auto({
      { id = "a", target_node = "x", dir = "/tmp" },
    }))
  end)
end)

describe("renderer auto-preview wiring", function()
  it("custom-item node with target_node items: preview = node_peek, "
     .. "layout.preview = true", function()
    local r, renderer = fresh()
    local node = vim.tbl_extend("force", { _id = "menu" }, {
      title = "Menu",
      items = {
        { id = "alpha", label = "Alpha", target_node = "alpha" },
        { id = "beta",  label = "Beta",  target_node = "beta" },
      },
    })
    local opts = capture(renderer, node, r.ctx)
    assert.equals(preview.node_peek, opts.preview)
    assert.is_table(opts.layout)
    assert.is_true(opts.layout.preview)
  end)

  it("child_prefix fills item.target_node when missing", function()
    local r, renderer = fresh()
    local items = {
      { id = "find", label = "Find" },
      { id = "open", label = "Open" },
    }
    local node = vim.tbl_extend("force", { _id = "menu" }, {
      title = "Menu",
      child_prefix = "menu_",
      items = items,
    })
    local opts = capture(renderer, node, r.ctx)
    assert.equals("menu_find", items[1].target_node)
    assert.equals("menu_open", items[2].target_node)
    assert.equals(preview.node_peek, opts.preview)
  end)

  it("custom-item node with dir items: preview = dir_peek", function()
    local r, renderer = fresh()
    local node = vim.tbl_extend("force", { _id = "zox" }, {
      title = "Zoxide",
      items = function()
        return {
          { idx = 1, dir = "/tmp", text = "/tmp" },
          { idx = 2, dir = "/var", text = "/var" },
        }
      end,
    })
    local opts = capture(renderer, node, r.ctx)
    assert.equals(preview.dir_peek, opts.preview)
    assert.is_true(opts.layout.preview)
  end)

  it("custom-item node with no hints: preview off (legacy behaviour)",
    function()
      local r, renderer = fresh()
      local node = vim.tbl_extend("force", { _id = "plain" }, {
        title = "Plain",
        items = { { id = "a", label = "A" }, { id = "b", label = "B" } },
      })
      local opts = capture(renderer, node, r.ctx)
      assert.is_false(opts.preview)
      assert.is_false(opts.layout.preview)
    end)

  it("explicit node.preview wins over auto-detection", function()
    local r, renderer = fresh()
    local node = vim.tbl_extend("force", { _id = "x" }, {
      title = "X",
      items = { { id = "a", target_node = "alpha" } },
      preview = false,
    })
    local opts = capture(renderer, node, r.ctx)
    assert.is_false(opts.preview)
  end)
end)

describe("tree.register_subtree", function()
  it("auto-tags entry.target_node = entry.id when appended to parent",
    function()
      local r, _ = fresh()
      -- Manually register the root node so we have a parent to append to
      -- without pulling in the whole built-in subtree set.
      r._internal.tree.register_node("root",
        { title = "Root", items = {} })
      r.register_subtree("dummy", {
        parent = "root",
        entry  = { id = "dummy_id", label = "Dummy" },
        nodes  = {
          dummy_id = { title = "Dummy", items = {} },
        },
      })
      local root = r._internal.tree.get("root")
      local entry = nil
      for _, it in ipairs(root.items) do
        if it.id == "dummy_id" then entry = it; break end
      end
      assert.is_table(entry)
      assert.equals("dummy_id", entry.target_node)
    end)
end)
