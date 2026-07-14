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

describe("router.explore.flat_items", function()
  local tmp
  before_each(function()
    tmp = vim.fn.tempname()
    vim.fn.mkdir(tmp, "p")
    vim.fn.mkdir(tmp .. "/sub", "p")
    vim.fn.writefile({ "x" }, tmp .. "/a.txt")
    vim.fn.writefile({ "y" }, tmp .. "/b.lua")
  end)
  after_each(function() vim.fn.delete(tmp, "rf") end)

  it("lists one directory level: dirs first, then files, sorted", function()
    local E = reload()
    local items = E.flat_items({ tmp })
    assert.equals(3, #items)
    assert.equals("sub", items[1].label)
    assert.equals(tmp .. "/sub", items[1].dir)
    assert.is_nil(items[1].file)
    assert.equals("a.txt", items[2].label)
    assert.equals(tmp .. "/a.txt", items[2].file)
    assert.equals("b.lua", items[3].label)
  end)

  it("every item has a non-nil text field for the matcher", function()
    local E = reload()
    for _, it in ipairs(E.flat_items({ tmp })) do
      assert.is_string(it.text)
      assert.is_true(#it.text > 0)
    end
  end)

  it("merges multiple roots", function()
    local E = reload()
    local other = vim.fn.tempname(); vim.fn.mkdir(other, "p")
    vim.fn.writefile({ "z" }, other .. "/c.md")
    local items = E.flat_items({ tmp, other })
    local names = {}
    for _, it in ipairs(items) do names[it.label] = true end
    assert.is_true(names["c.md"])
    assert.is_true(names["a.txt"])
    vim.fn.delete(other, "rf")
  end)
end)

describe("router.explore.dive_target", function()
  it("returns the directory of a file item + its basename as chip", function()
    local E = reload()
    local t = E.dive_target({ file = "/home/me/proj/src/main.lua" })
    assert.equals("/home/me/proj/src", t.dir)
    assert.equals("src", t.chip)
  end)

  it("returns a directory item's own path + basename as chip", function()
    local E = reload()
    local t = E.dive_target({ dir = "/home/me/proj/src" })
    assert.equals("/home/me/proj/src", t.dir)
    assert.equals("src", t.chip)
  end)

  it("returns nil for an item with no file or dir", function()
    local E = reload()
    assert.is_nil(E.dive_target({ label = "x" }))
  end)
end)
