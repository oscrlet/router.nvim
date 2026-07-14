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
  r.setup({ entry_command = "RouterPendSpec", entry_keymap = nil })
  require("router.subtrees").register_all()
  return r, require("router.tree")
end

local function stub_rename()
  local calls = {}
  package.loaded["snacks.rename"] = {
    rename_file = function(opts) calls[#calls + 1] = opts end,
  }
  return calls
end

describe("dirs nodes have on_confirm", function()
  it("both dirs_explore and dirs_explore_flat set on_confirm", function()
    local _, tree = fresh()
    assert.equals("function", type(tree.get("dirs_explore").on_confirm))
    assert.equals("function", type(tree.get("dirs_explore_flat").on_confirm))
  end)
end)

describe("dirs on_confirm — pending=move", function()
  it("executes snacks.rename per source item + reopens source via pending.source_node", function()
    local r, tree = fresh()
    local calls = stub_rename()
    r.ctx.nav = {
      scope = { "/x" }, target = "dir",
      pending = {
        kind = "move",
        items = { { file = "/src/a.lua" }, { file = "/src/b.lua" } },
        source_node = "files_explore_flat",
        source_nav  = { scope = { "/x" }, target = "file", mode = "flat" },
      },
    }
    local opened, aborted = nil, false
    local real_open, real_abort = r.open, r.abort
    r.open  = function(id, c) opened = { id = id, c = c } end
    r.abort = function() aborted = true end
    -- Replace vim.schedule with direct call so the test is synchronous.
    local real_sched = vim.schedule
    vim.schedule = function(fn) fn() end
    tree.get("dirs_explore").on_confirm({ dir = "/dest" }, r.ctx)
    vim.schedule = real_sched
    r.open, r.abort = real_open, real_abort

    assert.equals(2, #calls)
    assert.equals("/src/a.lua", calls[1].from)
    assert.equals("/dest/a.lua", calls[1].to)
    assert.equals("/src/b.lua", calls[2].from)
    assert.equals("/dest/b.lua", calls[2].to)
    assert.is_true(aborted)
    assert.equals("files_explore_flat", opened.id)
    assert.equals("file", opened.c.nav.target)
    assert.equals("flat", opened.c.nav.mode)
  end)

  it("no-op when item has no .dir (defensive)", function()
    local r, tree = fresh()
    local calls = stub_rename()
    r.ctx.nav = { pending = { kind = "move", items = { { file = "/a" } } } }
    tree.get("dirs_explore").on_confirm({ text = "stray" }, r.ctx)
    assert.equals(0, #calls)
  end)
end)

describe("dirs on_confirm — no pending", function()
  it("opens dir in oil when oil is installed", function()
    local r, tree = fresh()
    package.loaded["oil"] = {}  -- pretend installed
    local captured
    local real_cmd = vim.cmd
    vim.cmd = function(c) captured = c end
    r.ctx.nav = { scope = { "/x" }, target = "dir" }
    tree.get("dirs_explore").on_confirm({ dir = "/some/path" }, r.ctx)
    vim.cmd = real_cmd
    package.loaded["oil"] = nil
    assert.is_truthy(captured and captured:match("^Oil "))
    assert.is_truthy(captured:find("/some/path", 1, true))
  end)

  it("falls back to renderer._dive when oil is not installed", function()
    local r, tree = fresh()
    package.loaded["oil"] = nil
    local real_require = require
    _G.require = function(m)
      if m == "oil" then error("not installed") end
      return real_require(m)
    end
    -- Stub renderer._dive to capture the call
    local renderer = require("router.renderer")
    local real_dive = renderer._dive
    local dived
    renderer._dive = function(item) dived = item end
    r.ctx.nav = { scope = { "/x" }, target = "dir" }
    tree.get("dirs_explore").on_confirm({ dir = "/some/path" }, r.ctx)
    renderer._dive = real_dive
    _G.require = real_require
    assert.is_table(dived)
    assert.equals("/some/path", dived.dir)
  end)

  it("dirs_explore_flat uses the same dispatch (both nodes share on_confirm)", function()
    local _, tree = fresh()
    -- They should reference the same function (by identity OR by equivalent behavior).
    -- We assert behavior: invoking flat's on_confirm with pending=move also triggers a rename call.
    local calls = stub_rename()
    local r = require("router")
    r.ctx.nav = {
      pending = {
        kind = "move",
        items = { { file = "/a.lua" } },
        source_node = "files_explore",
        source_nav = { scope = { "/" }, target = "file" },
      },
    }
    local real_open, real_abort = r.open, r.abort
    r.open  = function() end
    r.abort = function() end
    local real_sched = vim.schedule
    vim.schedule = function(fn) fn() end
    tree.get("dirs_explore_flat").on_confirm({ dir = "/dest" }, r.ctx)
    vim.schedule = real_sched
    r.open, r.abort = real_open, real_abort
    assert.equals(1, #calls)
    assert.equals("/dest/a.lua", calls[1].to)
  end)
end)

describe("dirs node titles reflect pending state", function()
  local function fresh()
    for k, _ in pairs(package.loaded) do
      if k == "router" or k:sub(1, 7) == "router." then package.loaded[k] = nil end
    end
    local r = require("router")
    r.setup({ entry_command = "RouterDirsTitleSpec", entry_keymap = nil })
    require("router.subtrees").register_all()
    return r, require("router.tree")
  end

  it("dirs_explore title with no pending = base 'Explore [dirs]'", function()
    local _, tree = fresh()
    local node = tree.get("dirs_explore")
    local title = node.title
    if type(title) == "function" then
      local ctx = { nav = { scope = { "/x" }, target = "dir" } }
      title = title(ctx)
    end
    assert.is_string(title)
    assert.is_truthy(title:lower():match("dirs"))
    assert.is_nil(title:lower():match("move"))
  end)

  it("dirs_explore title with pending=move shows the count", function()
    local _, tree = fresh()
    local node = tree.get("dirs_explore")
    local title = node.title
    assert.equals("function", type(title))
    local ctx = {
      nav = {
        scope = { "/x" }, target = "dir",
        pending = { kind = "move", items = { { file = "/a" }, { file = "/b" }, { file = "/c" } } },
      },
    }
    local rendered = title(ctx)
    assert.is_string(rendered)
    assert.is_truthy(rendered:lower():match("move"))
    assert.is_truthy(rendered:find("3", 1, true))
  end)

  it("dirs_explore_flat title also reflects pending=move", function()
    local _, tree = fresh()
    local node = tree.get("dirs_explore_flat")
    assert.equals("function", type(node.title))
    local ctx = {
      nav = {
        scope = { "/x" }, target = "dir",
        pending = { kind = "move", items = { { file = "/a" } } },
      },
    }
    local rendered = node.title(ctx)
    assert.is_truthy(rendered:lower():match("move"))
    assert.is_truthy(rendered:find("1", 1, true))
  end)
end)

describe("open_move_overlay never propagates stale pending", function()
  it("nested <M-m>: source_nav.pending must be nil so restored frame is clean", function()
    local r, tree = fresh()
    -- Simulate being on dirs_explore with pending already set (overlay open)
    r.ctx.nav = {
      scope = { "/x" }, target = "dir",
      pending = { kind = "move", items = { { file = "/a" } },
                  source_node = "files_explore", source_nav = { scope = { "/x" }, target = "file" } },
    }
    r._internal.stack.push("dirs_explore", r.ctx, nil, nil)
    -- Trigger <M-m> again from the dirs_explore overlay (find it on dirs_explore actions)
    local function find_key(actions, key)
      for _, a in ipairs(actions) do if a.key == key then return a end end
    end
    local act = find_key(tree.get("dirs_explore").actions, "<M-m>")
    assert.is_table(act)
    local opened
    local real_open = r.open
    r.open = function(id, c) opened = { id = id, c = c } end
    act.run({ { file = "/x/b.lua" } }, r.ctx)
    r.open = real_open
    -- The new overlay's pending.source_nav must NOT contain a stale pending
    assert.is_nil(opened.c.nav.pending.source_nav.pending)
  end)
end)

describe("on_dir_confirm pending=move uses actual moved count in notify", function()
  it("dir items (no .file) are skipped and not counted", function()
    local r, tree = fresh()
    local rename_calls = stub_rename()
    local notify_calls = {}
    local real_notify = vim.notify
    vim.notify = function(msg) notify_calls[#notify_calls + 1] = msg end
    r.ctx.nav = {
      scope = { "/x" }, target = "dir",
      pending = {
        kind = "move",
        items = { { file = "/a.lua" }, { dir = "/some-dir" }, { file = "/b.lua" } },
        source_node = "files_explore",
        source_nav = { scope = { "/x" }, target = "file" },
      },
    }
    local real_open, real_abort = r.open, r.abort
    r.open = function() end; r.abort = function() end
    local real_sched = vim.schedule
    vim.schedule = function(fn) fn() end
    tree.get("dirs_explore").on_confirm({ dir = "/dest" }, r.ctx)
    vim.schedule = real_sched
    r.open, r.abort = real_open, real_abort
    vim.notify = real_notify
    assert.equals(2, #rename_calls)  -- 2 file items renamed; the dir skipped
    local found = false
    for _, m in ipairs(notify_calls) do
      if m:find("moved 2 item", 1, true) then found = true end
    end
    assert.is_true(found, "notify should say 'moved 2 item(s)' (actual moved, not #items)")
  end)
end)

describe("on_dir_confirm pending=move with empty items", function()
  it("returns nil early; does not abort/reopen", function()
    local r, tree = fresh()
    r.ctx.nav = {
      scope = { "/x" }, target = "dir",
      pending = { kind = "move", items = {}, source_node = "files_explore", source_nav = {} },
    }
    local opened, aborted = false, false
    local real_open, real_abort = r.open, r.abort
    r.open = function() opened = true end
    r.abort = function() aborted = true end
    local real_sched = vim.schedule
    vim.schedule = function(fn) fn() end
    tree.get("dirs_explore").on_confirm({ dir = "/dest" }, r.ctx)
    vim.schedule = real_sched
    r.open, r.abort = real_open, real_abort
    assert.is_false(opened)
    assert.is_false(aborted)
  end)
end)
