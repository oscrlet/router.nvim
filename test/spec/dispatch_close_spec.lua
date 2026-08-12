-- 阶段2 Commit 1: reason dispatch skeleton (pure addition, §8.9 first commit).
--
-- router._dispatch_close(reason) is the single entry the backend's on_close
-- will route through (Commit 2). reason ∈ {abort, replaced, dismissed_overlay}
-- (frozen contract §5):
--   * abort             → genuine exit: tear down View, reset stack + ctx,
--                         refocus origin (reuse the 阶段1 stack-bottom chain).
--   * replaced          → stack top was swapped in place; keep the stack.
--   * dismissed_overlay → an overlay (menu) closed; parent frame stays.
-- Every dispatch records router._last_close_reason (the persistent,
-- transaction-OUTSIDE symbol R5 asserts on — §8.5/§8.8).
--
-- This commit is pure addition: it does NOT touch backend on_close yet, and
-- does NOT remove _nav_seq / _skip_next_abort. Those land in Commit 2.

local function fresh()
  for k, _ in pairs(package.loaded) do
    if k == "router" or k:sub(1, 7) == "router." or k == "picker" then
      package.loaded[k] = nil
    end
  end
  local router = require("router")
  require("router.config").setup({ backend = "volt" })
  return router
end

describe("router._dispatch_close (Commit 1, reason skeleton)", function()
  local router, stack

  before_each(function()
    _G.Snacks = _G.Snacks or {}
    _G.Snacks.picker = _G.Snacks.picker or setmetatable({}, {
      __index = function(_, _) return function(_) end end,
    })
    _G.Snacks.picker.pick = _G.Snacks.picker.pick or function(_) end
    router = fresh()
    stack = require("router.stack")
    stack.reset()
    router.ctx = require("router.ctx").new()
    router._last_close_reason = nil
  end)

  it("abort reason resets the stack", function()
    stack.push("alpha", router.ctx, nil)
    stack.push("beta", router.ctx, nil)
    router._dispatch_close("abort")
    assert.equals(0, stack.depth())
  end)

  it("abort reason refocuses M._origin_win then clears it", function()
    stack.push("alpha", router.ctx, nil)
    vim.cmd("new")
    local origin = vim.api.nvim_get_current_win()
    vim.cmd("new")
    router._origin_win = origin
    router._dispatch_close("abort")
    assert.equals(origin, vim.api.nvim_get_current_win())
    assert.is_nil(router._origin_win)
  end)

  it("abort reason tears down the active picker View with reason 'abort'", function()
    stack.push("alpha", router.ctx, nil)
    local got = {}
    package.loaded["volt-picker"] = {
      active_view = function() return { id = 3 } end,
      destroy = function(v, r) got.view, got.reason = v, r end,
    }
    router._dispatch_close("abort")
    assert.equals(3, got.view.id)
    assert.equals("abort", got.reason)
  end)

  it("replaced reason keeps the stack intact", function()
    stack.push("alpha", router.ctx, nil)
    stack.push("beta", router.ctx, nil)
    router._dispatch_close("replaced")
    assert.equals(2, stack.depth())
  end)

  it("dismissed_overlay reason keeps the (parent) stack intact", function()
    stack.push("alpha", router.ctx, nil)
    router._dispatch_close("dismissed_overlay")
    assert.equals(1, stack.depth())
  end)

  it("records the reason into _last_close_reason for every reason", function()
    stack.push("alpha", router.ctx, nil)
    router._dispatch_close("replaced")
    assert.equals("replaced", router._last_close_reason)
    router._dispatch_close("dismissed_overlay")
    assert.equals("dismissed_overlay", router._last_close_reason)
    router._dispatch_close("abort")
    assert.equals("abort", router._last_close_reason)
  end)

  it("does not error on an unknown reason (records it, no stack change)", function()
    stack.push("alpha", router.ctx, nil)
    assert.has_no.errors(function() router._dispatch_close("weird") end)
    assert.equals(1, stack.depth())
    assert.equals("weird", router._last_close_reason)
  end)
end)
