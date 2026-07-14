-- 阶段2 RC-2.5 / RC-2.4 / 加固: the transaction guard must not leak a pending
-- expected-close reason. Scope/action menus are overlays now (dismiss → on_dismiss
-- → dismissed_overlay), so the change_scope key and the on_action_menu bridge.close
-- must NOT arm _begin_nav — a leaked pending=1 would be wrongly consumed by the
-- next genuine close, turning an abort into "replaced". Also: _run_txn must not
-- clobber a pre-existing _begin_nav pending (merge, not overwrite).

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
  r.setup({ entry_command = "RouterNavTxnPol", entry_keymap = nil })
  require("router.subtrees").register_all()
  return r
end

describe("RC-2.5: change_scope key does NOT leak a pending close reason", function()
  it("opening the scope overlay leaves no pending in _nav_txn", function()
    local r = fresh()
    r._nav_txn = nil
    r.current_node_id = function() return "files_find_files" end
    require("router.renderer").show_scope_menu = function() end
    package.loaded["volt-picker"] = {
      is_alive = function() return true end,
      new_subpicker = function() return 1 end,
    }
    local out = require("router.backend")._translate({
      win = { input = { keys = { ["<M-s>"] = { "router_change_scope", mode = { "i", "n" } } } } },
      _router_key_meta = { ["<M-s>"] = { after = "stay" } },
      actions = { router_change_scope = function() end },
    })
    pcall(out.keys["<M-s>"])
    -- no pending should have been armed by the change_scope key
    assert.is_nil(r._consume_expected_close(),
      "change_scope key must not arm a pending close reason")
  end)
end)

describe("RC-2.4: on_action_menu bridge.close does not arm a pending", function()
  it("invoking bridge.close leaves no pending close reason", function()
    local r = fresh()
    r._nav_txn = nil
    require("router.renderer").show_action_menu = function() end
    local out = require("router.backend")._translate({
      win = { input = { keys = { ["<M-a>"] = { "router_action_menu", mode = { "i", "n" } } } } },
      _router_key_meta = {},
      actions = { router_action_menu = function() end },
    })
    -- on_action_menu wraps bridge.close; invoking it must not arm a pending.
    local closed = false
    local bridge = { close = function() closed = true end }
    if out.on_action_menu then
      out.on_action_menu(bridge)
      bridge.close()
    end
    assert.is_true(closed, "orig bridge.close must still run")
    assert.is_nil(r._consume_expected_close(),
      "bridge.close must not arm a pending close reason")
  end)
end)

describe("加固: _run_txn merges (does not clobber) a pre-existing pending", function()
  it("a pending armed before a transaction survives the transaction", function()
    local r = fresh()
    r._nav_txn = nil
    -- arm a pending (e.g. a real navigation handoff still in flight)
    r._begin_nav("replaced")
    assert.equals("replaced", r._nav_txn.expected_close_reason)
    -- run a transaction (open) — it must not drop the pending
    package.loaded["router.renderer"] = {
      show = function() end, snapshot = function() return nil end,
    }
    package.loaded["volt-picker"] = { is_alive = function() return false end }
    require("router.tree").register_node("zz", { title = "ZZ", items = {} })
    r.navigate({ kind = "open", to_id = "zz" })
    -- the pending armed before the txn must still be consumable
    assert.equals("replaced", r._consume_expected_close(),
      "pre-existing pending must survive the transaction (merge not clobber)")
  end)
end)
