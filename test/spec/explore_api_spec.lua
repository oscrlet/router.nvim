_G.Snacks = _G.Snacks or {}
_G.Snacks.picker = _G.Snacks.picker or setmetatable({}, {
  __index = function(_, _) return function(_) end end,
})
_G.Snacks.picker.pick = _G.Snacks.picker.pick or function(_) end

local function fresh(cfg_overrides)
  -- Clear any leftover user_commands from a prior fresh() call; reloading the
  -- lua module drops the `_registered_*` bookkeeping but the actual nvim
  -- command persists in the global command table.
  pcall(vim.api.nvim_del_user_command, "RouterExpApiSpec")
  pcall(vim.api.nvim_del_user_command, "NavApiSpec")
  for k, _ in pairs(package.loaded) do
    if k == "router" or k:sub(1, 7) == "router." then package.loaded[k] = nil end
  end
  local r = require("router")
  r.setup(vim.tbl_extend("force",
    { entry_command = "RouterExpApiSpec", entry_keymap = nil, explore_command = "NavApiSpec" },
    cfg_overrides or {}))
  require("router.subtrees").register_all()
  return r
end

describe("router.explore (public API)", function()
  it("defaults: target=file, mode=recursive -> files_explore with cwd scope", function()
    local r = fresh()
    local opened
    local real_open = r.open
    r.open = function(id, c, _, _) opened = { id = id, c = c }; return end
    r.explore()
    r.open = real_open
    assert.equals("files_explore", opened.id)
    assert.equals("file", opened.c.nav.target)
    assert.equals("recursive", opened.c.nav.mode)
    assert.is_truthy(opened.c.nav.scope[1])
  end)

  it("target=dir, mode=flat -> dirs_explore_flat", function()
    local r = fresh()
    local opened
    r.open = function(id, c, _, _) opened = { id = id, c = c } end
    r.explore({ target = "dir", mode = "flat" })
    assert.equals("dirs_explore_flat", opened.id)
    assert.equals("dir", opened.c.nav.target)
    assert.equals("flat", opened.c.nav.mode)
  end)

  it("scope override is honored", function()
    local r = fresh()
    local opened
    r.open = function(id, c, _, _) opened = { id = id, c = c } end
    r.explore({ scope = { "/tmp/x" } })
    assert.same({ "/tmp/x" }, opened.c.nav.scope)
  end)

  it("node escape hatch wins over target/mode", function()
    local r = fresh()
    local opened
    r.open = function(id, c, _, _) opened = { id = id, c = c } end
    r.explore({ node = "dirs_explore", target = "file", mode = "flat" })
    assert.equals("dirs_explore", opened.id)
  end)

  it("unknown node id logs error, no open", function()
    local r = fresh()
    local opened
    r.open = function(id) opened = id end
    r.explore({ node = "definitely_not_a_node" })
    assert.is_nil(opened)
  end)

  it("calls abort before open (reset stack first)", function()
    local r = fresh()
    -- prime stack
    r._internal.stack.push("files_explore", r.ctx, nil, nil)
    r._internal.stack.push("files_explore_flat", r.ctx, nil, nil)
    assert.equals(2, r._internal.stack.depth())
    local opened
    r.open = function(id) opened = id end
    r.explore()
    -- abort() resets stack; M.open is mocked so it won't re-push.
    assert.equals(0, r._internal.stack.depth())
    assert.equals("files_explore", opened)
  end)
end)

describe(":Nav user command (default name)", function()
  it("no arg defaults to file mode -> files_explore", function()
    fresh()
    -- replace router.explore inline to capture the call
    local captured
    local R = require("router")
    R.explore = function(o) captured = o end
    vim.cmd("NavApiSpec")
    assert.equals("file", captured.target)
    assert.equals("recursive", captured.mode)
  end)

  it("'flat' arg sets mode=flat", function()
    fresh()
    local captured
    require("router").explore = function(o) captured = o end
    vim.cmd("NavApiSpec flat")
    assert.equals("file", captured.target)
    assert.equals("flat", captured.mode)
  end)

  it("'dir' arg sets target=dir", function()
    fresh()
    local captured
    require("router").explore = function(o) captured = o end
    vim.cmd("NavApiSpec dir")
    assert.equals("dir", captured.target)
    assert.equals("recursive", captured.mode)
  end)

  it("'dir_flat' arg sets both", function()
    fresh()
    local captured
    require("router").explore = function(o) captured = o end
    vim.cmd("NavApiSpec dir_flat")
    assert.equals("dir", captured.target)
    assert.equals("flat", captured.mode)
  end)

  it("unknown mode arg does NOT call explore", function()
    fresh()
    local called = false
    require("router").explore = function(_) called = true end
    pcall(vim.cmd, "NavApiSpec garbage_mode")
    assert.is_false(called)
  end)

  it("disabled when explore_command is empty", function()
    fresh({ explore_command = "" })
    -- the previous spec's "NavApiSpec" should be unregistered now
    local ok = pcall(vim.cmd, "NavApiSpec")
    assert.is_false(ok)
  end)
end)
