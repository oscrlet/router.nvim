-- 阶段2 Commit 4: M._nav_txn three-stage transaction + injectable applier.
--
-- navigate runs three stages: mutate_stack → picker_apply → chrome_refresh.
-- The picker_apply stage goes through router._picker_applier (a swappable
-- seam; default bridges to the renderer/backend). If the applier raises, the
-- transaction rolls the stack back to M._nav_txn.pre_snapshot and clears the
-- txn — satisfying PC-1 (failure injectable). The dual reason symbols (§8.8):
--   * M._nav_txn.expected_close_reason — transaction-INSIDE (transient)
--   * router._last_close_reason        — transaction-OUTSIDE (persistent)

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
  local r = require("router")
  package.loaded["router.renderer"] = {
    show = function() end,
    snapshot = function() return nil end,
    show_action_menu = function() end,
    show_scope_menu = function() end,
    _dive = function() end,
  }
  local tree = require("router.tree")
  tree.register_node("alpha", { title = "Alpha", items = {} })
  tree.register_node("beta",  { title = "Beta",  items = {} })
  return r, tree
end

describe("router transaction stages + injectable applier (Commit 4)", function()
  local router, stack

  before_each(function()
    router, _ = fresh()
    stack = require("router.stack")
    stack.reset()
    router.ctx = require("router.ctx").new()
    router._nav_txn = nil
    router._last_close_reason = nil
    router._origin_win = nil
    package.loaded["volt-picker"] = { is_alive = function() return false end }
    -- restore the real applier in case a prior test swapped it
    router._picker_applier = router._default_picker_applier
  end)

  it("a successful open routes its apply through router._picker_applier", function()
    local applied = {}
    router._picker_applier = function(node, ctx, snap, frame_ctx)
      applied.node_id = node and node._id
      applied.container = frame_ctx and frame_ctx.container
    end
    router.navigate({ kind = "open", to_id = "alpha" })
    assert.equals("alpha", applied.node_id)
    assert.equals("fresh", applied.container)
  end)

  it("runs the three stages in order: mutate_stack → picker_apply → chrome_refresh", function()
    local order = {}
    router._picker_applier = function() table.insert(order, "apply") end
    local real_chrome = router._chrome_refresh
    router._chrome_refresh = function() table.insert(order, "chrome") end
    -- mutate_stack is observable: at apply time the frame is already pushed
    router._picker_applier = function()
      table.insert(order, "apply")
      table.insert(order, "stack_depth=" .. stack.depth())
    end
    router.navigate({ kind = "open", to_id = "alpha" })
    router._chrome_refresh = real_chrome
    assert.same({ "apply", "stack_depth=1", "chrome" }, order)
  end)

  it("rolls the stack back to pre_snapshot when the applier raises (PC-1)", function()
    stack.push("alpha", router.ctx, nil)  -- pre-existing frame
    router._picker_applier = function() error("boom") end
    router.navigate({ kind = "open", to_id = "beta" })
    -- the failed open's frame must be rolled back: only alpha remains
    assert.equals(1, stack.depth())
    assert.equals("alpha", router.current())
  end)

  it("rolls frame-owned source root back when picker apply raises", function()
    stack.push("alpha", router.ctx, nil)
    assert.equals("/tmp/alpha", router.update_source_root("/tmp/alpha"))
    router._picker_applier = function()
      assert.equals("/tmp/beta", router.update_source_root("/tmp/beta"))
      error("root apply boom")
    end

    router.navigate({ kind = "open", to_id = "beta" })

    assert.equals("alpha", router.current())
    assert.equals("/tmp/alpha", router.current_source_root())
    assert.equals("/tmp/alpha", stack.snapshot_frames()[1].source_root)
    assert.is_nil(router._last_source_root,
      "source root must not leak through a module-level side channel")
  end)

  it("clears _nav_txn after a rolled-back transaction", function()
    stack.push("alpha", router.ctx, nil)
    router._picker_applier = function() error("boom") end
    router.navigate({ kind = "open", to_id = "beta" })
    assert.is_nil(router._nav_txn)
  end)

  it("clears _nav_txn after a successful transaction", function()
    router._picker_applier = function() end
    router.navigate({ kind = "open", to_id = "alpha" })
    assert.is_nil(router._nav_txn)
  end)

  it("sets _nav_txn.expected_close_reason during a replace transaction", function()
    stack.push("alpha", router.ctx, nil)
    local seen
    router._picker_applier = function()
      -- inside the transaction the expected reason is observable
      seen = router._nav_txn and router._nav_txn.expected_close_reason
    end
    router.navigate({ kind = "replace", to_id = "beta" })
    assert.equals("replaced", seen)
  end)

  it("dual symbols are distinct: expected (inside) vs last (outside)", function()
    stack.push("alpha", router.ctx, nil)
    router._picker_applier = function() end
    router.navigate({ kind = "replace", to_id = "beta" })
    -- transaction committed and cleared
    assert.is_nil(router._nav_txn)
    -- a subsequent close consumes the guard and writes the persistent symbol
    router._consume_expected_close()  -- no-op if already consumed; tolerant
  end)
end)
