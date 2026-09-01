_G.Snacks = _G.Snacks or {}
_G.Snacks.picker = _G.Snacks.picker or setmetatable({}, {
  __index = function(_, _) return function(_) end end,
})
_G.Snacks.picker.pick = _G.Snacks.picker.pick or function(_) end

local function reload()
  for k, _ in pairs(package.loaded) do
    if k == "router" or k:sub(1, 7) == "router." then package.loaded[k] = nil end
  end
end

describe("volt backend threads node action `bulk`", function()
  it("preserves bulk=true on the mapped volt action", function()
    reload()
    local backend = require("router.backend")
    local opts = {
      title = "X",
      source = "files",
      actions = { delmarked = function() end },
      win = { input = { keys = {
        ["<M-D>"] = { "delmarked", desc = "Delete marked" },
      } } },
      -- bulk/after live on the sibling metadata map (NOT in keys[k]).
      _router_key_meta = { ["<M-D>"] = { bulk = true, after = "refresh" } },
    }
    local out = backend._translate(opts)
    assert.is_table(out.actions)
    local by_key = {}
    for _, a in ipairs(out.actions) do by_key[a.key] = a end
    assert.is_true(by_key["<M-D>"].bulk == true)
    assert.equals("refresh", by_key["<M-D>"].after)
  end)
end)

describe("renderer puts action.bulk on the sibling metadata map", function()
  it("a node action's bulk flag is carried via opts._router_key_meta", function()
    reload()
    local r = require("router")
    r.setup({ entry_command = "RouterBulkSpec", entry_keymap = nil })
    local received
    r._internal.tree.register_node("bulky", {
      title = "Bulky",
      actions = {
        { key = "<M-D>", desc = "Delete marked",
          run = function(items) received = items end,
          bulk = true, after = "refresh" },
      },
    })
    local captured
    require("router.backend").pick = function(o) captured = o end
    r.open("bulky")
    -- bulk must NOT be on keys[k] (snacks rejects unknown vim.keymap.set opts)
    local keys = captured.win and captured.win.input and captured.win.input.keys
    assert.is_table(keys)
    assert.is_nil(keys["<M-D>"].bulk)
    -- bulk IS on the sibling metadata map
    assert.is_table(captured._router_key_meta)
    assert.is_true(captured._router_key_meta["<M-D>"].bulk == true)

    local action_name = keys["<M-D>"][1]
    captured.actions[action_name]({
      selected = function()
        return { { file = "/a.lua" }, { file = "/b.lua" } }
      end,
      current = function() return { file = "/ignored.lua" } end,
    })
    assert.same({ { file = "/a.lua" }, { file = "/b.lua" } }, received)
  end)
end)
