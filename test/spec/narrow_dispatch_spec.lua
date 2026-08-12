-- 阶段2 Commit 6: narrow dispatch (裁决1 + frozen contract §4).
--
-- router.navigate{kind="narrow", subset, from_id, query} pushes a narrowed
-- breadcrumb frame (label = query) and applies via
--   picker.apply(view_id, source=nil, opts={subset, from_id}, snap, frame_ctx)
-- Router carries ONLY {subset, from_id} — the source-backed vs custom-item
-- two-state decision lives entirely in the picker (it treats subset as static
-- items, no finder rerun). Router no longer touches source / vim.NIL / finder
-- overrides for narrowing.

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
  tree.register_node("alpha", { title = "Alpha", source = "grep" })
  tree.register_node("menu",  { title = "Menu", items = { { id = "x" } } })
  return r, tree
end

describe("router.navigate narrow dispatch (Commit 6, §4)", function()
  local router, stack

  before_each(function()
    router, _ = fresh()
    stack = require("router.stack")
    stack.reset()
    router.ctx = require("router.ctx").new()
    router._nav_txn = nil
    router._last_close_reason = nil
  end)

  it("calls picker.apply with opts carrying ONLY subset + from_id", function()
    stack.push("alpha", router.ctx, nil)
    local captured = {}
    package.loaded["volt-picker"] = {
      is_alive = function() return true end,
      active_view_id = function() return 7 end,
      apply = function(view_id, source, opts, snap, frame_ctx)
        captured.view_id = view_id
        captured.source = source
        captured.opts = opts
        captured.frame_ctx = frame_ctx
      end,
    }
    local subset = { { file = "/a", text = "A" }, { file = "/b", text = "B" } }
    router.navigate({ kind = "narrow", subset = subset, from_id = "alpha", query = "foo" })
    assert.equals(7, captured.view_id)
    assert.same(subset, captured.opts.subset)
    assert.equals("alpha", captured.opts.from_id)
    -- router carries no source/items two-state: source is nil, no finder/items
    assert.is_nil(captured.source)
    assert.is_nil(captured.opts.items)
    assert.is_nil(captured.opts.finder)
    assert.is_nil(captured.opts.source)
  end)

  it("pushes a narrowed breadcrumb frame labelled with the query", function()
    stack.push("alpha", router.ctx, nil)
    package.loaded["volt-picker"] = {
      is_alive = function() return true end,
      active_view_id = function() return 1 end,
      apply = function() end,
    }
    router.navigate({
      kind = "narrow",
      subset = { { id = "a" } },
      from_id = "alpha",
      query = "foo",
    })
    assert.equals(2, stack.depth())  -- parent + narrowed layer
    local frames = stack.breadcrumb_frames()
    assert.equals("foo", frames[#frames].label)
  end)

  it("narrow runs inside the transaction (frame_ctx container = reuse)", function()
    stack.push("menu", router.ctx, nil)
    local seen_container
    package.loaded["volt-picker"] = {
      is_alive = function() return true end,
      active_view_id = function() return 1 end,
      apply = function(_, _, _, _, frame_ctx)
        seen_container = frame_ctx and frame_ctx.container
      end,
    }
    router.navigate({ kind = "narrow", subset = { { id = "a" } }, from_id = "menu", query = "q" })
    assert.equals("reuse", seen_container)
  end)
end)
