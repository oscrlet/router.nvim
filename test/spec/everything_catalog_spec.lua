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
  r.setup({ entry_command = "RouterCatalogSpec", entry_keymap = nil })
  require("router.subtrees").register_all()
  return r, require("router.tree")
end

describe("everything volt catalog", function()
  local function with_sources(tbl, fn)
    package.loaded["snacks.picker.config.sources"] = tbl
    local ok, err = pcall(fn)
    package.loaded["snacks.picker.config.sources"] = nil
    if not ok then error(err) end
  end

  it("prepends Clipboard then lists snacks sources, excluding meta sources", function()
    local _, tree = fresh()
    with_sources({ marks = {}, grep = {}, pickers = {}, picker_actions = {},
                   picker_format = {}, picker_layouts = {}, picker_preview = {} }, function()
      local items = tree.get("everything").items()
      assert.equals("clipboard", items[1].id)
      assert.equals("clipboard", items[1].target_node)
      local names = {}
      for i = 2, #items do names[items[i].id] = true end
      assert.is_true(names["marks"])
      assert.is_true(names["grep"])
      assert.is_nil(names["pickers"])         -- recursive meta excluded
      assert.is_nil(names["picker_actions"])  -- meta-meta excluded
    end)
  end)

  it("on_confirm routes a target_node item to that node", function()
    local _, tree = fresh()
    local node = tree.get("everything")
    assert.equals("clipboard",
      node.on_confirm({ id = "clipboard", target_node = "clipboard" }))
  end)

  it("on_confirm opens a source item via router.backend.pick (volt), returns nil", function()
    local r, tree = fresh()
    local node = tree.get("everything")
    -- run scheduled fns immediately + capture backend.pick
    local sched = vim.schedule
    vim.schedule = function(fn) fn() end
    local captured
    package.loaded["router.backend"] = package.loaded["router.backend"] or require("router.backend")
    local real_pick = require("router.backend").pick
    local prior = { id = "prior" }
    local opened = { id = "opened" }
    r._adopt_session(prior)
    local seen_active
    require("router.backend").pick = function(o, active)
      captured, seen_active = o, active
      return opened
    end

    local ret = node.on_confirm({ id = "marks", source_name = "marks" })

    require("router.backend").pick = real_pick
    vim.schedule = sched

    assert.is_nil(ret)
    assert.is_table(captured)
    assert.equals("marks", captured.source)
    assert.equals(prior, seen_active)
    assert.equals(opened, r.active_session())
    -- 阶段2 C2: the retired _skip_next_abort counter is replaced by the
    -- navigation-transaction guard. The source hand-off arms one expected
    -- close (reason "replaced") so the stack survives the menu teardown.
    assert.is_table(r._nav_txn)
    assert.is_truthy(r._nav_txn.expected_close_reason)
  end)
end)
