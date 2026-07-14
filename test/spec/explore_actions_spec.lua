_G.Snacks = _G.Snacks or {}
_G.Snacks.picker = _G.Snacks.picker or setmetatable({}, {
  __index = function(_, _) return function(_) end end,
})
_G.Snacks.picker.pick = _G.Snacks.picker.pick or function(_) end

local function reload()
  for k, _ in pairs(package.loaded) do
    if k == "router" or k:sub(1, 7) == "router." then package.loaded[k] = nil end
  end
  return require("router.explore_actions")
end

local function stub_rename()
  local calls = {}
  package.loaded["snacks.rename"] = {
    rename_file = function(opts) calls[#calls + 1] = opts end,
  }
  return calls
end

describe("explore_actions.rename", function()
  it("prompts with basename default, computes `to`, delegates to snacks.rename", function()
    local A = reload()
    local calls = stub_rename()
    local captured_opts
    local real_input = vim.ui.input
    vim.ui.input = function(opts, cb)
      captured_opts = opts
      cb("new.lua")
    end
    A.rename({ file = "/proj/src/main.lua" })
    vim.ui.input = real_input
    assert.equals("main.lua", captured_opts.default)
    assert.equals(1, #calls)
    assert.equals("/proj/src/main.lua", calls[1].from)
    assert.equals("/proj/src/new.lua", calls[1].to)
    assert.equals("function", type(calls[1].on_rename))
  end)

  it("no-op when typed name is unchanged (== default)", function()
    local A = reload()
    local calls = stub_rename()
    local real_input = vim.ui.input
    vim.ui.input = function(_, cb) cb("main.lua") end
    A.rename({ file = "/proj/src/main.lua" })
    vim.ui.input = real_input
    assert.equals(0, #calls)
  end)

  it("no-op on empty input or nil cancel", function()
    local A = reload()
    local calls = stub_rename()
    local real_input = vim.ui.input
    vim.ui.input = function(_, cb) cb("") end
    A.rename({ file = "/proj/src/main.lua" })
    vim.ui.input = function(_, cb) cb(nil) end
    A.rename({ file = "/proj/src/main.lua" })
    vim.ui.input = real_input
    assert.equals(0, #calls)
  end)

  it("is a no-op for an item without a file (e.g. a directory row)", function()
    local A = reload()
    local calls = stub_rename()
    A.rename({ dir = "/proj/src" })
    assert.equals(0, #calls)
  end)
end)

describe("explore_actions.move", function()
  it("prompts for a destination dir then renames the file into it (LSP-aware)", function()
    local A = reload()
    local calls = stub_rename()
    local real_input = vim.ui.input
    vim.ui.input = function(_, cb) cb("/proj/dest") end
    A.move({ file = "/proj/src/main.lua" })
    vim.ui.input = real_input
    assert.equals(1, #calls)
    assert.equals("/proj/src/main.lua", calls[1].from)
    assert.equals("/proj/dest/main.lua", calls[1].to)
  end)

  it("cancels (no rename) when the prompt is empty", function()
    local A = reload()
    local calls = stub_rename()
    local real_input = vim.ui.input
    vim.ui.input = function(_, cb) cb("") end
    A.move({ file = "/proj/src/main.lua" })
    vim.ui.input = real_input
    assert.equals(0, #calls)
  end)
end)

describe("explore_actions.delete", function()
  it("deletes a file after a Yes confirm and wipes its buffer", function()
    local A = reload()
    local tmp = vim.fn.tempname(); vim.fn.mkdir(tmp, "p")
    local f = tmp .. "/gone.txt"; vim.fn.writefile({ "x" }, f)
    A._confirm = function() return true end
    A.delete({ file = f })
    A._confirm = nil
    assert.equals(0, vim.fn.filereadable(f))
    vim.fn.delete(tmp, "rf")
  end)

  it("does NOT delete when the confirm returns No", function()
    local A = reload()
    local tmp = vim.fn.tempname(); vim.fn.mkdir(tmp, "p")
    local f = tmp .. "/keep.txt"; vim.fn.writefile({ "x" }, f)
    A._confirm = function() return false end
    A.delete({ file = f })
    A._confirm = nil
    assert.equals(1, vim.fn.filereadable(f))
    vim.fn.delete(tmp, "rf")
  end)

  it("recursively deletes a directory item after confirm", function()
    local A = reload()
    local tmp = vim.fn.tempname(); vim.fn.mkdir(tmp .. "/d/e", "p")
    A._confirm = function() return true end
    A.delete({ dir = tmp .. "/d" })
    A._confirm = nil
    assert.equals(0, vim.fn.isdirectory(tmp .. "/d"))
    vim.fn.delete(tmp, "rf")
  end)
end)

describe("explore_actions.create", function()
  it("creates a file in ctx.nav.scope[1]", function()
    local A = reload()
    local tmp = vim.fn.tempname(); vim.fn.mkdir(tmp, "p")
    local real_input = vim.ui.input
    vim.ui.input = function(_, cb) cb("new.lua") end
    A.create({ nav = { scope = { tmp } } })
    vim.ui.input = real_input
    assert.equals(1, vim.fn.filereadable(tmp .. "/new.lua"))
    vim.fn.delete(tmp, "rf")
  end)

  it("creates a directory when the name ends with /", function()
    local A = reload()
    local tmp = vim.fn.tempname(); vim.fn.mkdir(tmp, "p")
    local real_input = vim.ui.input
    vim.ui.input = function(_, cb) cb("subdir/") end
    A.create({ nav = { scope = { tmp } } })
    vim.ui.input = real_input
    assert.equals(1, vim.fn.isdirectory(tmp .. "/subdir"))
    vim.fn.delete(tmp, "rf")
  end)

  it("falls back to cwd when ctx has no nav.scope", function()
    local A = reload()
    local called = false
    local real_input = vim.ui.input
    vim.ui.input = function(_, cb) called = true; cb("") end
    A.create({})
    vim.ui.input = real_input
    assert.is_true(called)
  end)
end)
