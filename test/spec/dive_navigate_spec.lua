-- 阶段2 Commit 7: dive as a first-class navigate kind (Q5 — the navigation
-- action moves into navigate{kind="dive"}; the target resolution
-- item→dir+chip STAYS in explore.dive_segments, router does not move that
-- domain knowledge). replace is already a navigate kind (C3/C4); this commit
-- confirms it is transactional.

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
  local tree = require("router.tree")
  tree.register_node("alpha", { title = "Alpha", items = {} })
  tree.register_node("beta",  { title = "Beta",  items = {} })
  return r, tree
end

describe("router.navigate dive (Commit 7, Q5)", function()
  local router, stack

  before_each(function()
    router, _ = fresh()
    stack = require("router.stack")
    stack.reset()
    router.ctx = require("router.ctx").new()
    router._nav_txn = nil
    package.loaded["volt-picker"] = { is_alive = function() return true end }
  end)

  it("navigate{dive} routes the item through the renderer's _dive", function()
    stack.push("alpha", router.ctx, nil)
    local seen
    package.loaded["router.renderer"] = {
      show = function() end,
      snapshot = function() return nil end,
      _dive = function(item, _r) seen = item end,
    }
    local item = { dir = "/tmp/x" }
    router.navigate({ kind = "dive", item = item })
    assert.same(item, seen)
  end)

  it("navigate{dive} sets frame_ctx container=reuse + expects replaced", function()
    stack.push("alpha", router.ctx, nil)
    package.loaded["router.renderer"] = {
      show = function() end, snapshot = function() return nil end,
      _dive = function() end,
    }
    router.navigate({ kind = "dive", item = { dir = "/tmp" } })
    assert.equals("reuse", router._last_frame_ctx.container)
    assert.equals("replaced", router._last_frame_ctx.expected_close_reason)
  end)

  it("dive rolls back the stack if _dive raises (transactional, PC-1)", function()
    stack.push("alpha", router.ctx, nil)
    package.loaded["router.renderer"] = {
      show = function() end, snapshot = function() return nil end,
      _dive = function() error("dive boom") end,
    }
    router.navigate({ kind = "dive", item = { dir = "/tmp" } })
    -- _dive raised mid-flight; the pre-transaction frame list is restored
    assert.equals(1, stack.depth())
    assert.equals("alpha", router.current())
    assert.is_nil(router._nav_txn)
  end)
end)

describe("router.navigate replace is transactional (Commit 7)", function()
  local router, stack

  before_each(function()
    router, _ = fresh()
    stack = require("router.stack")
    stack.reset()
    router.ctx = require("router.ctx").new()
    router._nav_txn = nil
    package.loaded["router.renderer"] = {
      show = function() end, snapshot = function() return nil end,
      _dive = function() end,
    }
    package.loaded["volt-picker"] = { is_alive = function() return true end }
    router._picker_applier = router._default_picker_applier
  end)

  it("replace swaps the top frame in place", function()
    stack.push("alpha", router.ctx, nil)
    router.navigate({ kind = "replace", to_id = "beta" })
    assert.equals(1, stack.depth())
    assert.equals("beta", router.current())
  end)

  it("replace rolls back if the applier raises", function()
    stack.push("alpha", router.ctx, nil)
    router._picker_applier = function() error("apply boom") end
    router.navigate({ kind = "replace", to_id = "beta" })
    -- replace_top already swapped, but rollback restores the pre-snapshot
    assert.equals(1, stack.depth())
    assert.equals("alpha", router.current())
  end)
end)
