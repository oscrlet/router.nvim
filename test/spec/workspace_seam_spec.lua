-- 阶段2 Commit 8: workspace-facing router seams (Q6 temporary freeze).
--   router.refresh_active()   — no args; re-apply the active frame in place.
--   router.invalidate_items() — full clear of the renderer's items cache.
-- These replace workspace's old ad-hoc router_refresh. R2 confirms / tweaks
-- signatures when workspace收口; Commit 8 writes against the frozen shape.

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
  local tree = require("router.tree")
  tree.register_node("alpha", { title = "Alpha", items = {} })
  return r, tree
end

describe("router.refresh_active (Commit 8)", function()
  local router, stack

  before_each(function()
    router, _ = fresh()
    stack = require("router.stack")
    stack.reset()
    router.ctx = require("router.ctx").new()
  end)

  it("re-applies the active frame's node in place", function()
    stack.push("alpha", router.ctx, nil)
    local applied
    package.loaded["router.renderer"] = {
      show = function(node) applied = node and node._id end,
      snapshot = function() return nil end,
    }
    package.loaded["volt-picker"] = { is_alive = function() return true end }
    router.refresh_active()
    assert.equals("alpha", applied)
    assert.equals(1, stack.depth())   -- still in place, no extra frame
  end)

  it("is a no-op (no error) when there is no active frame", function()
    assert.has_no.errors(function() router.refresh_active() end)
    assert.equals(0, stack.depth())
  end)

  it("RC-2.2: passes a dedicated refresh frame_ctx, not stale _last_frame_ctx", function()
    stack.push("alpha", router.ctx, nil)
    -- simulate a stale frame_ctx from a prior dive navigation
    router._last_frame_ctx = { kind = "dive", container = "reuse",
                               expected_close_reason = "replaced" }
    local seen_fc
    router._picker_applier = function(_, _, _, frame_ctx) seen_fc = frame_ctx end
    package.loaded["volt-picker"] = { is_alive = function() return true end }
    router.refresh_active()
    router._picker_applier = router._default_picker_applier
    assert.equals("refresh", seen_fc.kind, "refresh must use its own frame_ctx kind")
    assert.equals("reuse", seen_fc.container)
    assert.is_nil(seen_fc.expected_close_reason,
      "refresh carries no close reason (no navigation, no on_close)")
  end)
end)

describe("router.invalidate_items (Commit 8)", function()
  it("clears the renderer items cache (full clear)", function()
    local router = fresh()
    local cleared = false
    package.loaded["router.renderer"] = {
      show = function() end,
      snapshot = function() return nil end,
      invalidate_items_cache = function(node_id)
        -- full clear → node_id is nil
        cleared = (node_id == nil)
      end,
    }
    router.invalidate_items()
    assert.is_true(cleared)
  end)

  it("does not error when the renderer is unavailable", function()
    local router = fresh()
    package.loaded["router.renderer"] = { show = function() end, snapshot = function() return nil end }
    assert.has_no.errors(function() router.invalidate_items() end)
  end)
end)
