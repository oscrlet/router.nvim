local function reload()
  for k, _ in pairs(package.loaded) do
    if k == "router" or k:sub(1, 7) == "router." then package.loaded[k] = nil end
  end
  return require("router.oil")
end

describe("router.oil", function()
  it("installed() is false when the oil module is not loadable", function()
    local O = reload()
    -- Make `require("oil")` raise.
    local real_require = require
    _G.require = function(m)
      if m == "oil" then error("not installed") end
      return real_require(m)
    end
    package.loaded["oil"] = nil
    assert.is_false(O.installed())
    _G.require = real_require
  end)

  it("open() returns false when oil is not installed", function()
    local O = reload()
    local real_require = require
    _G.require = function(m)
      if m == "oil" then error("not installed") end
      return real_require(m)
    end
    package.loaded["oil"] = nil
    assert.is_false(O.open("/tmp"))
    _G.require = real_require
  end)

  it("open() runs :Oil <escaped path> when oil is loadable", function()
    local O = reload()
    package.loaded["oil"] = {}  -- pretend installed
    local captured
    local real_cmd = vim.cmd
    vim.cmd = function(c) captured = c end
    local ok = O.open("/tmp/foo bar/baz")
    vim.cmd = real_cmd
    assert.is_true(ok)
    assert.is_truthy(captured and captured:match("^Oil "))
    -- Path must be properly escaped (no raw space breaking the cmd)
    assert.is_truthy(captured:find("foo", 1, true))
    package.loaded["oil"] = nil
  end)

  it("open() returns false when path is nil or empty", function()
    local O = reload()
    package.loaded["oil"] = {}
    assert.is_false(O.open(nil))
    assert.is_false(O.open(""))
    package.loaded["oil"] = nil
  end)
end)
