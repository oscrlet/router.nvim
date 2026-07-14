_G.Snacks = _G.Snacks or {}
_G.Snacks.picker = _G.Snacks.picker or setmetatable({}, {
  __index = function(_, _) return function(_) end end,
})
_G.Snacks.picker.pick = _G.Snacks.picker.pick or function(_) end

local function reload()
  for k, _ in pairs(package.loaded) do
    if k == "router" or k:sub(1, 7) == "router." then package.loaded[k] = nil end
  end
  return require("router.explore")
end

describe("router.explore.dirs_recursive", function()
  it("returns directory rows from a real tempdir, depth > 1", function()
    local E = reload()
    local tmp = vim.fn.tempname(); vim.fn.mkdir(tmp .. "/a/b", "p"); vim.fn.mkdir(tmp .. "/c", "p")
    local rows = E.dirs_recursive({ tmp })
    local set = {}
    for _, r in ipairs(rows) do set[r.dir] = true; assert.is_string(r.text); assert.is_nil(r.file) end
    assert.is_true(set[tmp .. "/a"] ~= nil)
    assert.is_true(set[tmp .. "/a/b"] ~= nil)
    assert.is_true(set[tmp .. "/c"] ~= nil)
    vim.fn.delete(tmp, "rf")
  end)

  it("skips .git and dotdirs", function()
    local E = reload()
    local tmp = vim.fn.tempname(); vim.fn.mkdir(tmp .. "/.git/hooks", "p"); vim.fn.mkdir(tmp .. "/.cache", "p"); vim.fn.mkdir(tmp .. "/src", "p")
    local rows = E.dirs_recursive({ tmp })
    for _, r in ipairs(rows) do
      assert.is_nil(r.dir:match("/%.git"))
      assert.is_nil(r.dir:match("/%.cache"))
    end
    vim.fn.delete(tmp, "rf")
  end)
end)

describe("router.explore.flat_items target filter", function()
  it("target='dir' returns only directories", function()
    local E = reload()
    local tmp = vim.fn.tempname(); vim.fn.mkdir(tmp .. "/sub", "p")
    vim.fn.writefile({ "x" }, tmp .. "/a.txt")
    local rows = E.flat_items({ tmp }, "dir")
    assert.equals(1, #rows)
    assert.equals("sub", rows[1].label)
    assert.equals(tmp .. "/sub", rows[1].dir)
    vim.fn.delete(tmp, "rf")
  end)

  it("target='file' returns only files", function()
    local E = reload()
    local tmp = vim.fn.tempname(); vim.fn.mkdir(tmp .. "/sub", "p")
    vim.fn.writefile({ "x" }, tmp .. "/a.txt")
    local rows = E.flat_items({ tmp }, "file")
    assert.equals(1, #rows)
    assert.equals("a.txt", rows[1].label)
    assert.equals(tmp .. "/a.txt", rows[1].file)
    vim.fn.delete(tmp, "rf")
  end)

  it("no target arg = both (back-compat with P1 callers)", function()
    local E = reload()
    local tmp = vim.fn.tempname(); vim.fn.mkdir(tmp .. "/sub", "p")
    vim.fn.writefile({ "x" }, tmp .. "/a.txt")
    local rows = E.flat_items({ tmp })  -- no target
    assert.equals(2, #rows)
    vim.fn.delete(tmp, "rf")
  end)
end)

local function fresh()
  for k, _ in pairs(package.loaded) do
    if k == "router" or k:sub(1, 7) == "router." then package.loaded[k] = nil end
  end
  local r = require("router")
  r.setup({ entry_command = "RouterDirsSpec", entry_keymap = nil })
  require("router.subtrees").register_all()
  return r, require("router.tree")
end

describe("dirs_explore twin nodes", function()
  it("dirs_explore is registered (items-mode, scopeable + diveable, NO entry)", function()
    local _, tree = fresh()
    local n = tree.get("dirs_explore")
    assert.is_table(n)
    assert.is_nil(n.source)
    assert.equals("function", type(n.items))
    assert.is_true(n.scopeable == true)
    assert.is_true(n.diveable == true)
    -- not on root menu
    local root = tree.get("root")
    for _, it in ipairs(root.items) do
      assert.not_equals("dirs_explore", it.id)
    end
  end)

  it("dirs_explore items() reads ctx.nav.scope via dirs_recursive", function()
    local r, tree = fresh()
    local n = tree.get("dirs_explore")
    local tmp = vim.fn.tempname(); vim.fn.mkdir(tmp .. "/sub", "p")
    r.ctx.nav = { scope = { tmp }, target = "dir" }
    local items = n.items(r.ctx)
    local found = false
    for _, it in ipairs(items) do if it.dir == tmp .. "/sub" then found = true end end
    assert.is_true(found)
    vim.fn.delete(tmp, "rf")
  end)

  it("dirs_explore_flat is items-mode, scopeable + diveable", function()
    local _, tree = fresh()
    local n = tree.get("dirs_explore_flat")
    assert.is_table(n)
    assert.is_nil(n.source)
    assert.equals("function", type(n.items))
    assert.is_true(n.scopeable == true)
    assert.is_true(n.diveable == true)
  end)

  it("dirs_explore_flat lists ONLY dirs (uses flat_items with target='dir')", function()
    local r, tree = fresh()
    local n = tree.get("dirs_explore_flat")
    local tmp = vim.fn.tempname(); vim.fn.mkdir(tmp .. "/sub", "p")
    vim.fn.writefile({ "x" }, tmp .. "/a.txt")
    r.ctx.nav = { scope = { tmp }, mode = "flat", target = "dir" }
    local items = n.items(r.ctx)
    assert.equals(1, #items)
    assert.equals("sub", items[1].label)
    assert.is_string(items[1].dir)
    assert.is_nil(items[1].file)
    vim.fn.delete(tmp, "rf")
  end)

  it("files_explore_flat behavior unchanged: still lists both files and dirs", function()
    local r, tree = fresh()
    local n = tree.get("files_explore_flat")
    local tmp = vim.fn.tempname(); vim.fn.mkdir(tmp .. "/sub", "p")
    vim.fn.writefile({ "x" }, tmp .. "/a.txt")
    r.ctx.nav = { scope = { tmp }, mode = "flat", target = "file" }
    local items = n.items(r.ctx)
    assert.equals(2, #items)  -- both sub/ and a.txt
    vim.fn.delete(tmp, "rf")
  end)
end)
