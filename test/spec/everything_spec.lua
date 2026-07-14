_G.Snacks = _G.Snacks or {}
_G.Snacks.picker = _G.Snacks.picker or setmetatable({}, {
  __index = function(_, _) return function(_) end end,
})
_G.Snacks.picker.pick = _G.Snacks.picker.pick or function(_) end

local function fresh()
  for k, _ in pairs(package.loaded) do
    if k == "router" or k:sub(1, 7) == "router." then package.loaded[k] = nil end
  end
  local r = require("router")
  r.setup({ entry_command = "RouterEverythingSpec", entry_keymap = nil })
  require("router.subtrees").register_all()
  return r, require("router.tree")
end

local function root_ids(tree)
  local ids = {}
  for _, it in ipairs(tree.get("root").items) do ids[#ids + 1] = it.id end
  return ids
end

describe("everything palette", function()
  it("registers an 'everything' node with a callable items()", function()
    local _, tree = fresh()
    local node = tree.get("everything")
    assert.is_table(node)
    assert.equals("function", type(node.items))
  end)

  it("on_confirm routes a target_node item to that node", function()
    local _, tree = fresh()
    local node = tree.get("everything")
    assert.equals("clipboard",
      node.on_confirm({ id = "clipboard", target_node = "clipboard" }))
  end)

  it("on_confirm returns nil for a source_name item (volt dispatch)", function()
    local _, tree = fresh()
    local node = tree.get("everything")
    local sched = vim.schedule
    vim.schedule = function(_) end
    local ret = node.on_confirm({ id = "marks", source_name = "marks" })
    vim.schedule = sched
    assert.is_nil(ret)
  end)

  it("adds an 'everything' entry to the root menu", function()
    local _, tree = fresh()
    assert.is_true(vim.tbl_contains(root_ids(tree), "everything"))
  end)
end)

describe("folded grab-bag root entries", function()
  it("drops Utility / Help / Clipboard from the root menu", function()
    local _, tree = fresh()
    local ids = root_ids(tree)
    assert.is_false(vim.tbl_contains(ids, "utility"))
    assert.is_false(vim.tbl_contains(ids, "help"))
    assert.is_false(vim.tbl_contains(ids, "clipboard"))
  end)

  it("keeps the folded leaf nodes reachable by id", function()
    local _, tree = fresh()
    for _, id in ipairs({
      "utility_marks", "utility_highlights", "utility_notifications",
      "utility_pickers", "utility_lines", "utility_zoxide",
      "help_keymaps", "help_commands", "help_help_tags", "clipboard",
    }) do
      assert.is_table(tree.get(id))
    end
  end)

  it("root reads type-first and ends at 6 router entries (pre-Workspace)", function()
    local _, tree = fresh()
    -- Workspace is appended by workspace.nvim (not loaded here); assert the
    -- router-owned set + order.
    assert.same({ "files", "files_explore", "grep", "lsp", "git", "everything" }, root_ids(tree))
  end)
end)
