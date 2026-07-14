-- 阶段2 Commit 2: backend on_close routes through router._dispatch_close
-- and the _nav_seq / defer_fn / _skip_next_abort side channels retire.
--
-- Frozen contract §5/§7:
--   * main view close → picker reports a reason (or, until R1 upgrades the
--     picker, nil). When a navigation transaction is in flight (a reopen
--     follows), router suppresses the abort via _nav_txn.expected_close_reason.
--   * a genuine close with no transaction → abort.
--   * rebuild never dispatches a reason (picker-internal) — out of scope here.
--
-- This commit removes _nav_seq, defer_fn, and ALL _skip_next_abort writes in
-- lua/router/ (the navigation handoffs now flag the transaction guard instead;
-- their flows migrate to navigate() proper in C5/C6/C7).

local function fresh()
  for k, _ in pairs(package.loaded) do
    if k == "router" or k:sub(1, 7) == "router." or k == "picker" then
      package.loaded[k] = nil
    end
  end
  _G.Snacks = _G.Snacks or {}
  _G.Snacks.picker = _G.Snacks.picker or setmetatable({}, {
    __index = function(_, _) return function(_) end end,
  })
  _G.Snacks.picker.pick = _G.Snacks.picker.pick or function(_) end
  return require("router")
end

describe("backend on_close → _dispatch_close (Commit 2)", function()
  local router, stack, translate

  before_each(function()
    router = fresh()
    stack = require("router.stack")
    translate = require("router.backend")._translate
    stack.reset()
    router.ctx = require("router.ctx").new()
    router._last_close_reason = nil
    router._nav_txn = nil
  end)

  local function on_close_of()
    -- translate builds out.on_close from a minimal opts table
    local out = translate({ items = {} })
    return out.on_close
  end

  it("a genuine close (no transaction) dispatches abort", function()
    stack.push("alpha", router.ctx, nil)
    local oc = on_close_of()
    oc()  -- picker calls with no reason
    assert.equals("abort", router._last_close_reason)
    assert.equals(0, stack.depth())
  end)

  it("a close while a transaction expects 'replaced' does NOT abort", function()
    stack.push("alpha", router.ctx, nil)
    router._begin_nav("replaced")
    local oc = on_close_of()
    oc()
    assert.equals(1, stack.depth())
    assert.equals("replaced", router._last_close_reason)
  end)

  it("chained closes each consume one pending transaction reason", function()
    stack.push("alpha", router.ctx, nil)
    router._begin_nav("replaced")
    router._begin_nav("replaced")
    local oc = on_close_of()
    oc()  -- consumes first
    assert.equals(1, stack.depth())
    oc()  -- consumes second
    assert.equals(1, stack.depth())
    oc()  -- nothing pending → genuine abort
    assert.equals(0, stack.depth())
  end)

  it("an explicit reason arg from the picker is honored over the guard", function()
    stack.push("alpha", router.ctx, nil)
    local oc = on_close_of()
    oc("dismissed_overlay")
    assert.equals("dismissed_overlay", router._last_close_reason)
    assert.equals(1, stack.depth())
  end)
end)

describe("PC-2: side-channel symbols retired from lua/router/ (Commit 2)", function()
  local function grep_count(symbol)
    local root = vim.fn.fnamemodify(
      vim.fn.resolve(debug.getinfo(1, "S").source:sub(2)), ":p:h:h:h")
    local cmd = string.format(
      "grep -rn %q %s/lua/router/ | wc -l",
      symbol, root)
    local out = vim.fn.system(cmd)
    return tonumber((out:gsub("%s+", ""))) or -1
  end

  it("_nav_seq has zero occurrences in lua/router/", function()
    assert.equals(0, grep_count("_nav_seq"))
  end)

  it("_skip_next_abort has zero occurrences in lua/router/", function()
    assert.equals(0, grep_count("_skip_next_abort"))
  end)

  it("vim.defer_fn no longer appears in backend on_close", function()
    -- backend should have no defer-based abort anymore
    local root = vim.fn.fnamemodify(
      vim.fn.resolve(debug.getinfo(1, "S").source:sub(2)), ":p:h:h:h")
    local out = vim.fn.system(
      string.format("grep -n 'defer_fn' %s/lua/router/backend.lua | wc -l", root))
    assert.equals(0, tonumber((out:gsub("%s+", ""))) or -1)
  end)
end)
