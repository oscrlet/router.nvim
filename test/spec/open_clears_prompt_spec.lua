-- Crossing a layer boundary clears the search box. Moving forward into a new
-- node (or refreshing the current one) means the query typed for the previous
-- list no longer applies. router.open normalizes a nil snapshot to
-- { prompt = "" } so EVERY forward/fresh open starts cleared; callers that
-- explicitly restore input (go_back, dive, narrow) pass their own snapshot and
-- are left untouched.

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
  tree.register_node("alpha", { title = "Alpha", items = { { id = "x" } } })
  return r, tree
end

describe("router.open clears the search box across layers", function()
  local router, stack, captured

  before_each(function()
    router, _ = fresh()
    stack = require("router.stack")
    stack.reset()
    router.ctx = require("router.ctx").new()
    captured = nil
    router._picker_applier = function(_node, _ctx, snapshot) captured = snapshot end
  end)

  it("a forward/fresh open (nil snapshot) renders with an empty prompt", function()
    router.open("alpha")
    assert.is_table(captured)
    assert.equals("", captured.prompt)
  end)

  it("stores the cleared snapshot on the pushed frame", function()
    router.open("alpha")
    assert.equals("", stack.top().picker_snapshot.prompt)
  end)

  it("preserves an explicitly supplied snapshot (restore paths untouched)", function()
    router.open("alpha", nil, { prompt = "keep", cursor = 3 })
    assert.equals("keep", captured.prompt)
    assert.equals(3, captured.cursor)
  end)

  it("an explicit empty snapshot still clears", function()
    router.open("alpha", nil, { prompt = "" })
    assert.equals("", captured.prompt)
  end)
end)
