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
  r.setup({ entry_command = "RouterTypeFirstSpec", entry_keymap = nil })
  require("router.subtrees").register_all()
  return r, require("router.tree")
end

-- Root menu item ids, in registration order.
local function root_ids(tree)
  local ids = {}
  for _, it in ipairs(tree.get("root").items) do ids[#ids + 1] = it.id end
  return ids
end

describe("type-first root", function()
  it("does not list a standalone Diagnostics entry", function()
    local _, tree = fresh()
    assert.is_false(vim.tbl_contains(root_ids(tree), "diagnostics"))
  end)

  it("keeps the diagnostics node reachable by id", function()
    local _, tree = fresh()
    assert.is_table(tree.get("diagnostics"))
    assert.is_table(tree.get("lsp_diagnostics"))
  end)

  it("does not list a standalone Buffers entry", function()
    local _, tree = fresh()
    assert.is_false(vim.tbl_contains(root_ids(tree), "buffers"))
  end)

  it("keeps the buffers + files_buffers nodes reachable", function()
    local _, tree = fresh()
    assert.is_table(tree.get("buffers"))
    assert.is_table(tree.get("files_buffers"))
  end)

  it("root lists a 'Grep' entry that targets the grep menu", function()
    local _, tree = fresh()
    local items = tree.get("root").items
    local found
    for _, it in ipairs(items) do
      if it.id == "grep" then found = it end
    end
    assert.is_table(found)
    assert.equals("Grep", found.label)
    -- root.on_confirm returns the item id; that id must resolve to a node.
    assert.equals("grep", tree.get("root").on_confirm(found))
    assert.is_table(tree.get("grep"))
    -- "Live grep" is no longer a direct root entry — it moved under grep.
    for _, it in ipairs(items) do
      assert.not_equals("search_grep", it.id)
    end
    -- The grep menu routes to the reused leaves.
    assert.equals("search_grep", tree.get("grep").on_confirm({ id = "live" }))
    assert.equals("utility_grep_word", tree.get("grep").on_confirm({ id = "word" }))
  end)

  it("does not list the old scope-first 'search' entry", function()
    local _, tree = fresh()
    assert.is_false(vim.tbl_contains(root_ids(tree), "search"))
  end)

  it("keeps search_find / search_symbol reachable (workspace keymaps)", function()
    local _, tree = fresh()
    assert.is_table(tree.get("search_find"))
    assert.is_table(tree.get("search_symbol"))
  end)

  it("orders root entries type-first", function()
    local _, tree = fresh()
    -- Workspace is appended by workspace.nvim, which is not loaded in this
    -- harness, so assert only the router-owned prefix.
    local ids = root_ids(tree)
    local prefix = { ids[1], ids[2], ids[3], ids[4] }
    assert.same({ "files", "files_explore", "grep", "lsp" }, prefix)
  end)
end)
