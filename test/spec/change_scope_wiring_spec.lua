_G.Snacks = _G.Snacks or {}
_G.Snacks.picker = _G.Snacks.picker or setmetatable({}, {
  __index = function(_, _) return function(_) end end,
})
_G.Snacks.picker.pick = _G.Snacks.picker.pick or function(_) end

local function fresh()
  for k, _ in pairs(package.loaded) do
    if k == "router" or k:sub(1, 7) == "router." then package.loaded[k] = nil end
  end
  local r = require("router")
  r.setup({ entry_command = "RouterScopeSpec", entry_keymap = nil })
  require("router.subtrees").register_all()
  return r
end

describe("router.current_node_id", function()
  it("returns the id of the node on top of the stack", function()
    local r = fresh()
    assert.is_nil(r.current_node_id())   -- nothing open yet
    r.open("files_find_files")
    assert.equals("files_find_files", r.current_node_id())
    r.abort()
    assert.is_nil(r.current_node_id())
  end)
end)

describe("change_scope config + backend wiring", function()
  it("defaults keys.change_scope to <M-s>", function()
    local r = fresh()
    assert.equals("<M-s>", require("router.config").get().keys.change_scope)
  end)

  it("translate routes router_change_scope to a handle key, not an item action", function()
    fresh()
    local backend = require("router.backend")
    local out = backend._translate({
      title   = "T",
      actions = {
        router_change_scope = function() end,
        router_node_action_1 = function() end,
      },
      win = { input = { keys = {
        ["<M-s>"] = { "router_change_scope", mode = { "i", "n" } },
        ["<C-x>"] = { "router_node_action_1", mode = { "i", "n" }, desc = "x" },
      } } },
    })
    -- <M-s> becomes a handle-based key callback…
    assert.is_function(out.keys and out.keys["<M-s>"])
    -- …and is NOT among the generic mapped item actions.
    for _, a in ipairs(out.actions or {}) do
      assert.not_equals("<M-s>", a.key)
    end
  end)
end)
