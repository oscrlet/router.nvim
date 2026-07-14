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

describe("volt backend threads node action `after`", function()
  it("preserves after=refresh and after=stay on mapped volt actions", function()
    reload()
    local backend = require("router.backend")
    local opts = {
      title = "X",
      source = "files",
      actions = {
        del = function() end,
        yank = function() end,
      },
      win = { input = { keys = {
        ["<M-d>"] = { "del",  desc = "Delete" },
        ["<C-y>"] = { "yank", desc = "Yank" },
      } } },
      -- after lives on the sibling metadata map (NOT in keys[k]) so snacks
      -- doesn't choke on unknown vim.keymap.set opts.
      _router_key_meta = {
        ["<M-d>"] = { after = "refresh" },
        ["<C-y>"] = { after = "stay" },
      },
    }
    local out = backend._translate(opts)
    assert.is_table(out.actions)
    local by_key = {}
    for _, a in ipairs(out.actions) do by_key[a.key] = a end
    assert.equals("refresh", by_key["<M-d>"].after)
    assert.equals("stay",    by_key["<C-y>"].after)
  end)
end)

describe("renderer puts action.after on the sibling metadata map", function()
  it("a node action's after is carried via opts._router_key_meta", function()
    reload()
    local r = require("router")
    r.setup({ entry_command = "RouterAfterSpec", entry_keymap = nil })
    r._internal.tree.register_node("aftery", {
      title = "Aftery",
      actions = {
        { key = "<M-d>", desc = "Delete", run = function() end, after = "refresh" },
      },
    })
    local captured
    require("router.backend").pick = function(o) captured = o end
    r.open("aftery")
    -- after must NOT be in keys[k] (snacks would reject it via vim.keymap.set)
    local keys = captured.win and captured.win.input and captured.win.input.keys
    assert.is_table(keys)
    assert.is_nil(keys["<M-d>"].after)
    -- after IS in the sibling metadata map
    assert.is_table(captured._router_key_meta)
    assert.equals("refresh", captured._router_key_meta["<M-d>"].after)
  end)
end)
