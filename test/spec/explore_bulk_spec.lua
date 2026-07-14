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

describe("explore_actions.bulk_delete", function()
  it("deletes every file/dir in the list after a Yes confirm", function()
    local A = reload()
    local tmp = vim.fn.tempname(); vim.fn.mkdir(tmp .. "/d", "p")
    local f1 = tmp .. "/a.txt"; vim.fn.writefile({ "x" }, f1)
    local f2 = tmp .. "/b.txt"; vim.fn.writefile({ "x" }, f2)
    A._confirm = function() return true end
    A.bulk_delete({ { file = f1 }, { file = f2 }, { dir = tmp .. "/d" } })
    A._confirm = nil
    assert.equals(0, vim.fn.filereadable(f1))
    assert.equals(0, vim.fn.filereadable(f2))
    assert.equals(0, vim.fn.isdirectory(tmp .. "/d"))
    vim.fn.delete(tmp, "rf")
  end)

  it("deletes nothing on a No confirm", function()
    local A = reload()
    local tmp = vim.fn.tempname(); vim.fn.mkdir(tmp, "p")
    local f1 = tmp .. "/a.txt"; vim.fn.writefile({ "x" }, f1)
    A._confirm = function() return false end
    A.bulk_delete({ { file = f1 } })
    A._confirm = nil
    assert.equals(1, vim.fn.filereadable(f1))
    vim.fn.delete(tmp, "rf")
  end)

  it("no-ops on an empty list (confirm never called)", function()
    local A = reload()
    local called = false
    A._confirm = function() called = true; return true end
    A.bulk_delete({})
    A._confirm = nil
    assert.is_false(called)
  end)

  it("filters stale paths: only existing item is deleted; prompt count reflects live items only", function()
    local A = reload()
    local tmp = vim.fn.tempname(); vim.fn.mkdir(tmp, "p")
    local f_live = tmp .. "/live.txt"; vim.fn.writefile({ "x" }, f_live)
    local f_stale = tmp .. "/gone.txt"   -- never created
    local captured_msg
    A._confirm = function(msg) captured_msg = msg; return true end
    A.bulk_delete({ { file = f_live }, { file = f_stale } })
    A._confirm = nil
    assert.is_truthy(captured_msg and captured_msg:find("1 item"))
    assert.equals(0, vim.fn.filereadable(f_live))
    vim.fn.delete(tmp, "rf")
  end)
end)

describe("explore_actions.bulk_move", function()
  it("prompts once and renames each file into the destination dir", function()
    local A = reload()
    local calls = stub_rename()
    local real_input = vim.ui.input
    vim.ui.input = function(_, cb) cb("/dest") end
    A.bulk_move({ { file = "/src/a.lua" }, { file = "/src/b.lua" } })
    vim.ui.input = real_input
    assert.equals(2, #calls)
    assert.equals("/src/a.lua", calls[1].from)
    assert.equals("/dest/a.lua", calls[1].to)
    assert.equals("/dest/b.lua", calls[2].to)
  end)

  it("cancels on empty destination", function()
    local A = reload()
    local calls = stub_rename()
    local real_input = vim.ui.input
    vim.ui.input = function(_, cb) cb("") end
    A.bulk_move({ { file = "/src/a.lua" } })
    vim.ui.input = real_input
    assert.equals(0, #calls)
  end)

  it("no-ops on an empty list", function()
    local A = reload()
    local calls = stub_rename()
    local called = false
    local real_input = vim.ui.input
    vim.ui.input = function(_, cb) called = true; cb("/dest") end
    A.bulk_move({})
    vim.ui.input = real_input
    assert.is_false(called)
  end)

  it("skips directory items: only file items get rename_file calls", function()
    local A = reload()
    local calls = stub_rename()
    local notified = {}
    local real_notify = vim.notify
    vim.notify = function(msg, _) notified[#notified + 1] = msg end
    local real_input = vim.ui.input
    -- List contains one file and one dir; prompt should reference 1 file.
    local prompt_seen
    vim.ui.input = function(opts, cb)
      prompt_seen = opts.prompt
      cb("/dest")
    end
    A.bulk_move({ { file = "/src/a.lua" }, { dir = "/src/mydir" } })
    vim.ui.input = real_input
    vim.notify  = real_notify
    -- Only the file item produced a rename call.
    assert.equals(1, #calls)
    assert.equals("/src/a.lua", calls[1].from)
    assert.equals("/dest/a.lua", calls[1].to)
    -- The prompt counted 1 file.
    assert.is_truthy(prompt_seen and prompt_seen:find("1 file"))
    -- A skip notify was emitted for the 1 directory item.
    assert.equals(1, #notified)
    assert.is_truthy(notified[1]:find("skipped 1"))
  end)
end)
