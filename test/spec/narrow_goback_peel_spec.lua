-- Regression: <C-o> must peel narrow layers ONE AT A TIME.
--
-- Repro (user-reported): live grep → type "a" → narrow → type "b" → narrow.
-- <C-o> should restore the "a"-results layer (not jump straight to the blank
-- live-grep top); a second <C-o> reaches the source node's own frame (live
-- grep top). Before the fix, narrow frames stored no subset, so go_back
-- re-opened the source node and collapsed every intermediate narrow layer.
--
-- _apply_narrow now records { subset, from_id, query } on the pushed frame;
-- go_back restores a narrow frame's subset IN PLACE (keeping it on the stack)
-- and only re-opens the node when it lands on a frame with no .narrow.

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
  return r, tree
end

describe("router go_back peels narrow layers one at a time", function()
  local router, stack, applied

  before_each(function()
    router, _ = fresh()
    stack = require("router.stack")
    stack.reset()
    router.ctx = require("router.ctx").new()
    router._nav_txn = nil
    applied = {}
    package.loaded["volt-picker"] = {
      is_alive       = function() return true end,
      active_view_id = function() return 1 end,
      apply = function(_, _, opts) applied[#applied + 1] = opts and opts.subset end,
    }
  end)

  local subA = { { file = "/a1", text = "a1" }, { file = "/a2", text = "a2" } }
  local subB = { { file = "/a1", text = "a1" } }

  local function two_narrows()
    stack.push("alpha", router.ctx, nil)             -- live-grep base frame
    router.navigate({ kind = "narrow", subset = subA, from_id = "alpha", query = "a" })
    router.navigate({ kind = "narrow", subset = subB, from_id = "alpha", query = "b" })
  end

  it("records the subset on each narrow frame", function()
    two_narrows()
    assert.equals(3, stack.depth())                  -- base + a + b
    assert.same(subA, stack.frames[2].narrow.subset)
    assert.same(subB, stack.frames[3].narrow.subset)
    assert.is_nil(stack.frames[1].narrow)            -- base frame is not a narrow
  end)

  it("<C-o> from b restores the a-results layer in place", function()
    two_narrows()
    applied = {}                                     -- only watch go_back
    router.go_back()
    assert.equals(2, stack.depth())                  -- b peeled, a kept
    assert.same(subA, stack.frames[2].narrow.subset) -- now sitting on the a layer
    assert.equals(1, #applied, "expected exactly one in-place restore")
    assert.same(subA, applied[1], "restored the a-results subset")
  end)

  it("second <C-o> falls through to re-open the live-grep top", function()
    two_narrows()
    router.go_back()                                 -- b → a (restore)
    local opened = {}
    router.open = function(id) opened[#opened + 1] = id end
    applied = {}
    router.go_back()                                 -- a → base (re-open node)
    assert.same({ "alpha" }, opened, "landed on the source node frame → re-open")
    assert.equals(0, #applied, "no narrow restore when leaving the last narrow layer")
  end)
end)
