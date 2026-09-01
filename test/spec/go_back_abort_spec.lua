-- 阶段1 RB-04: stack-bottom back/ctrl-o → abort.
--
-- When go_back is invoked with at most one frame on the stack (the
-- directly-invoked picker case, e.g. <leader>fs grep_word), there is no
-- previous frame to re-open. The router must treat this as an abort:
--   1. tear down the active picker View (via picker.destroy, NOT the 30ms
--      on_close defer — the floats must close immediately so no window
--      lingers),
--   2. reset the stack + ctx,
--   3. return focus to the origin window (M._origin_win),
--   4. clear M._origin_win.
-- Order is load-bearing: teardown → reset/ctx → refocus → clear origin.
--
-- depth>1 go_back keeps its existing pop+open path (covered elsewhere).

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

describe("router.go_back stack-bottom abort (RB-04)", function()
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
  end)

  it("resets the stack when go_back is called at depth 1", function()
    stack.push("alpha", router.ctx, nil)
    router.go_back()
    assert.equals(0, stack.depth())
  end)

  it("resets the stack when go_back is called at depth 0", function()
    -- defensive: empty stack must not error and must end empty
    assert.has_no.errors(function() router.go_back() end)
    assert.equals(0, stack.depth())
  end)

  it("returns focus to M._origin_win on stack-bottom abort", function()
    stack.push("alpha", router.ctx, nil)
    -- two real windows so we can observe focus moving back
    vim.cmd("new")          -- creates + focuses a fresh split (the "picker" win)
    local origin = vim.api.nvim_get_current_win()
    vim.cmd("new")          -- another split, now focused (simulates picker stole focus)
    router._origin_win = origin
    router.go_back()
    assert.equals(origin, vim.api.nvim_get_current_win())
  end)

  it("clears M._origin_win after stack-bottom abort", function()
    stack.push("alpha", router.ctx, nil)
    router._origin_win = vim.api.nvim_get_current_win()
    router.go_back()
    assert.is_nil(router._origin_win)
  end)

  it("explicit abort uses the same complete teardown at any depth", function()
    stack.push("alpha", router.ctx, nil)
    stack.push("beta", router.ctx, nil)
    local destroyed = { reason = nil }
    package.loaded["volt-picker"] = {
      active_view = function() return { id = 11 } end,
      destroy = function(_, reason) destroyed.reason = reason end,
    }
    router._origin_win = vim.api.nvim_get_current_win()

    router.abort()

    assert.equals("abort", destroyed.reason)
    assert.equals(0, stack.depth())
    assert.is_nil(router._origin_win)
  end)

  it("calls picker.destroy with reason 'abort' when a view is active", function()
    stack.push("alpha", router.ctx, nil)
    local destroyed = { view = nil, reason = nil }
    local fake_view = { id = 7 }
    package.loaded["volt-picker"] = {
      active_view = function() return fake_view end,
      destroy = function(view, reason)
        destroyed.view = view
        destroyed.reason = reason
      end,
    }
    router.go_back()
    assert.equals(fake_view, destroyed.view)
    assert.equals("abort", destroyed.reason)
  end)

  it("tears down the view BEFORE resetting the stack", function()
    stack.push("alpha", router.ctx, nil)
    local depth_at_destroy
    package.loaded["volt-picker"] = {
      active_view = function() return { id = 1 } end,
      destroy = function(_, _) depth_at_destroy = stack.depth() end,
    }
    router.go_back()
    -- teardown must run while the frame is still on the stack
    assert.equals(1, depth_at_destroy)
  end)

  it("RC-2.1: depth>1 back rolls the stack back if the re-apply raises (PC-1)", function()
    local tree = require("router.tree")
    tree.register_node("alpha", { title = "Alpha", items = {} })
    tree.register_node("beta",  { title = "Beta",  items = {} })
    stack.push("alpha", router.ctx, nil)
    stack.push("beta", router.ctx, nil)
    -- make the re-apply (applier) raise mid go_back's depth>1 reopen
    router._picker_applier = function() error("reapply boom") end
    router.go_back()
    router._picker_applier = router._default_picker_applier
    -- rollback: the pre-back stack [alpha, beta] is restored intact
    assert.equals(2, stack.depth())
    assert.equals("beta", router.current())
    assert.is_nil(router._nav_txn)
  end)

  it("does not error when picker module is unavailable (graceful degrade)", function()
    stack.push("alpha", router.ctx, nil)
    package.loaded["volt-picker"] = nil
    -- force require('picker') to fail
    package.preload["picker"] = function() error("no picker here") end
    local origin
    vim.cmd("new")
    origin = vim.api.nvim_get_current_win()
    vim.cmd("new")
    router._origin_win = origin
    assert.has_no.errors(function() router.go_back() end)
    assert.equals(0, stack.depth())
    assert.equals(origin, vim.api.nvim_get_current_win())
    package.preload["picker"] = nil
  end)
end)

describe("router.open samples M._origin_win on first open (RB-04 origin, method A)", function()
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
    router._origin_win = nil
    -- stub renderer so open does not draw a real picker
    package.loaded["router.renderer"] = {
      show = function() end,
      snapshot = function() return nil end,
      show_action_menu = function() end,
    }
    local tree = require("router.tree")
    tree.register_node("alpha", { title = "Alpha", items = {} })
    tree.register_node("beta",  { title = "Beta",  items = {} })
  end)

  it("captures the current window as origin on the first open (depth 0)", function()
    local win = vim.api.nvim_get_current_win()
    router.open("alpha")
    assert.equals(win, router._origin_win)
  end)

  it("does NOT overwrite origin on a subsequent (deeper) open", function()
    router.open("alpha")          -- depth 0 -> samples origin
    local first_origin = router._origin_win
    router._origin_win = 9999     -- sentinel to detect overwrite
    router.open("beta")           -- depth 1 -> must not resample
    assert.equals(9999, router._origin_win)
    assert.is_not_nil(first_origin)
  end)
end)
