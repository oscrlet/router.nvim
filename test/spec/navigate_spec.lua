-- 阶段2 Commit 3: M.navigate{kind,...} — the single navigation declaration.
--
-- Per §8.6 picker_apply seam table (8 kind). navigate computes the
-- container hint (frame_ctx.container ∈ {fresh,reuse,subpicker} — frozen
-- contract §1) and the expected close reason, arms the transaction guard for
-- non-abort kinds, and delegates to the existing open/replace/go_back/abort
-- machinery. M.open/go_back/abort/replace become thin wrappers (their public
-- signatures and 阶段1 behavior are unchanged — the RB-04 regression net and
-- handle_after specs must stay green).
--
-- Self-tested with a stub applier per Q1 (router merges independently of the
-- real picker). navigate exposes the last computed frame_ctx for assertions.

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
  require("router.config").setup({ backend = "volt" })
  -- stub renderer so navigate's apply does not draw a real picker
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

describe("router.navigate kind → container + reason (Commit 3, §8.6)", function()
  local router, stack

  before_each(function()
    router, _ = fresh()
    stack = require("router.stack")
    stack.reset()
    router.ctx = require("router.ctx").new()
    router._nav_txn = nil
    router._last_close_reason = nil
    router._origin_win = nil
    -- no live view by default
    package.loaded["volt-picker"] = { is_alive = function() return false end }
  end)

  it("open with no alive view → container 'fresh', no expected close", function()
    router.navigate({ kind = "open", to_id = "alpha" })
    assert.equals("fresh", router._last_frame_ctx.container)
    assert.equals("alpha", router.current())
    assert.is_nil(router._nav_txn)  -- open arms no close-reason guard
  end)

  it("open with an alive view → container 'reuse'", function()
    package.loaded["volt-picker"] = { is_alive = function() return true end }
    router.navigate({ kind = "open", to_id = "alpha" })
    assert.equals("reuse", router._last_frame_ctx.container)
  end)

  it("back at depth>1 → container 'reuse', no on_close (no teardown)", function()
    stack.push("alpha", router.ctx, nil)
    stack.push("beta", router.ctx, nil)
    package.loaded["volt-picker"] = { is_alive = function() return true end }
    router.navigate({ kind = "back" })
    assert.equals("reuse", router._last_frame_ctx.container)
    assert.equals("alpha", router.current())  -- popped back to parent
    assert.equals(1, stack.depth())
  end)

  it("back at depth==1 → abort (teardown, stack reset)", function()
    stack.push("alpha", router.ctx, nil)
    router.navigate({ kind = "back" })
    assert.equals(0, stack.depth())
  end)

  it("narrow → container 'reuse', carries from_id", function()
    stack.push("alpha", router.ctx, nil)
    package.loaded["volt-picker"] = { is_alive = function() return true end }
    router.navigate({ kind = "narrow", subset = { { text = "x" } }, from_id = "alpha" })
    assert.equals("reuse", router._last_frame_ctx.container)
    assert.equals("alpha", router._last_frame_ctx.from_id)
  end)

  it("menu → container 'subpicker', expects dismissed_overlay", function()
    stack.push("alpha", router.ctx, nil)
    router.navigate({ kind = "menu", to_id = "alpha" })
    assert.equals("subpicker", router._last_frame_ctx.container)
    assert.equals("dismissed_overlay", router._last_frame_ctx.expected_close_reason)
  end)

  it("dive → container 'reuse', expects replaced", function()
    stack.push("alpha", router.ctx, nil)
    package.loaded["volt-picker"] = { is_alive = function() return true end }
    router.navigate({ kind = "dive", item = { dir = "/tmp" } })
    assert.equals("reuse", router._last_frame_ctx.container)
    assert.equals("replaced", router._last_frame_ctx.expected_close_reason)
  end)

  it("replace → container 'reuse', expects replaced, swaps top in place", function()
    stack.push("alpha", router.ctx, nil)
    package.loaded["volt-picker"] = { is_alive = function() return true end }
    router.navigate({ kind = "replace", to_id = "beta" })
    assert.equals("reuse", router._last_frame_ctx.container)
    assert.equals("replaced", router._last_frame_ctx.expected_close_reason)
    assert.equals(1, stack.depth())
    assert.equals("beta", router.current())
  end)

  it("abort → teardown, stack reset", function()
    stack.push("alpha", router.ctx, nil)
    stack.push("beta", router.ctx, nil)
    router.navigate({ kind = "abort" })
    assert.equals(0, stack.depth())
  end)

  it("unknown kind logs and is a no-op on the stack", function()
    stack.push("alpha", router.ctx, nil)
    assert.has_no.errors(function() router.navigate({ kind = "bogus" }) end)
    assert.equals(1, stack.depth())
  end)
end)

describe("public wrappers still delegate (Commit 3)", function()
  local router, stack

  before_each(function()
    router, _ = fresh()
    stack = require("router.stack")
    stack.reset()
    router.ctx = require("router.ctx").new()
    router._origin_win = nil
    package.loaded["volt-picker"] = { is_alive = function() return false end }
  end)

  it("M.open pushes a frame (unchanged public behavior)", function()
    router.open("alpha")
    assert.equals("alpha", router.current())
    assert.equals(1, stack.depth())
  end)

  it("M.replace swaps the top frame", function()
    router.open("alpha")
    router.replace("beta")
    assert.equals("beta", router.current())
    assert.equals(1, stack.depth())
  end)
end)
