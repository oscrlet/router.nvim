local router = require("router")
local stack = require("router.stack")
local tree = require("router.tree")

describe("router.handle_after", function()
  before_each(function()
    stack.reset()
    -- register two nodes for routing
    tree.register_node("alpha", { title = "Alpha", items = {} })
    tree.register_node("beta",  { title = "Beta",  items = {} })
    stack.push("alpha", router.ctx, nil)
  end)

  it("nil keeps the picker open and stack untouched", function()
    local closed = false
    local picker = { close = function() closed = true end }
    router.handle_after(nil, "alpha", picker)
    assert.is_false(closed)
    assert.equals(1, stack.depth())
  end)

  it("'stay' is the same as nil", function()
    local closed = false
    local picker = { close = function() closed = true end }
    router.handle_after("stay", "alpha", picker)
    assert.is_false(closed)
    assert.equals(1, stack.depth())
  end)

  it("'refresh' calls picker:find({ refresh = true }) and keeps stack", function()
    local closed = false
    local find_args
    local picker = {
      close = function() closed = true end,
      find  = function(_, opts) find_args = opts end,
    }
    router.handle_after("refresh", "alpha", picker)
    assert.is_false(closed)
    assert.equals(1, stack.depth())
    assert.same({ refresh = true }, find_args)
  end)

  it("'refresh' is a no-op when picker has no find()", function()
    local picker = { close = function() end }  -- no `find`
    -- must not raise
    assert.has_no.errors(function()
      router.handle_after("refresh", "alpha", picker)
    end)
    assert.equals(1, stack.depth())
  end)

  it("'close' closes picker and resets stack", function()
    local closed = false
    local picker = { close = function() closed = true end }
    router.handle_after("close", "alpha", picker)
    assert.is_true(closed)
    assert.equals(0, stack.depth())
  end)

  it("'back' closes picker and pops back", function()
    -- second frame on top so go_back has somewhere to land
    stack.push("beta", router.ctx, nil)
    local closed = false
    local picker = { close = function() closed = true end }
    -- stub renderer.show so go_back's reopen does not draw
    package.loaded["router.renderer"] = {
      show = function() end,
      snapshot = function() return nil end,
      show_action_menu = function() end,
    }
    router.handle_after("back", "beta", picker)
    assert.is_true(closed)
    assert.equals("alpha", router.current())
  end)

  it("string id routes to that node", function()
    local opened
    package.loaded["router.renderer"] = {
      show = function(node) opened = node._id end,
      snapshot = function() return nil end,
      show_action_menu = function() end,
    }
    local closed = false
    local picker = { close = function() closed = true end }
    router.handle_after("beta", "alpha", picker)
    assert.is_true(closed)
    assert.equals("beta", opened)
  end)

  it("function is called with ctx, picker, current_node_id", function()
    local seen
    local fn = function(ctx, picker, current)
      seen = { ctx = ctx, picker = picker, current = current }
    end
    local picker = { close = function() end }
    router.handle_after(fn, "alpha", picker)
    assert.equals(router.ctx, seen.ctx)
    assert.equals(picker, seen.picker)
    assert.equals("alpha", seen.current)
  end)

  it("function errors are swallowed with notify (no throw)", function()
    local picker = { close = function() end }
    local notified = false
    local prev = vim.notify
    vim.notify = function(_, _) notified = true end
    local ok = pcall(router.handle_after, function() error("boom") end,
      "alpha", picker)
    vim.notify = prev
    assert.is_true(ok)
    assert.is_true(notified)
  end)
end)
