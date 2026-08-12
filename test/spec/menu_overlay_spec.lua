-- 阶段2 Commit 5: menu overlay lifecycle.
--
-- navigate{kind="menu"} → M._open_menu builds an overlay_spec
-- {items, format(item->str), keys(map), on_choice(fn), on_dismiss(fn)}
-- (frozen contract §3) and calls picker.new_subpicker(parent_id, overlay_spec)
-- → view_id. The overlay does NOT enter the router stack. When it dismisses
-- (Esc), on_dismiss routes router._dispatch_close("dismissed_overlay") so the
-- parent frame stays (RB-06/07/10). Tested against the frozen new_subpicker
-- signature with a stub (Q3 — real integration is the joint gate).
--
-- This commit also retires the router-side _internal_nested side channel
-- (PC-2 grep==0 for _internal_nested, now that new_subpicker owns
-- non-clobbering overlays).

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

describe("router menu via new_menu (preferred) / new_subpicker (fallback) (Commit 5 + 2026-06-01)", function()
  local router, stack

  before_each(function()
    router, _ = fresh()
    stack = require("router.stack")
    stack.reset()
    router.ctx = require("router.ctx").new()
    router._nav_txn = nil
    router._last_close_reason = nil
  end)

  it("navigate{menu} calls picker.new_subpicker with the parent id and a spec", function()
    stack.push("alpha", router.ctx, nil)
    local captured = {}
    package.loaded["volt-picker"] = {
      is_alive = function() return true end,
      new_subpicker = function(parent_id, spec)
        captured.parent_id = parent_id
        captured.spec = spec
        return 42
      end,
    }
    router.navigate({
      kind = "menu",
      to_id = "alpha",
      items = { { text = "Do thing", _builtin = nil } },
    })
    assert.equals("alpha", captured.parent_id)
    assert.is_table(captured.spec)
    assert.is_function(captured.spec.format)
    assert.is_function(captured.spec.on_choice)
    assert.is_function(captured.spec.on_dismiss)
    assert.is_table(captured.spec.items)
  end)

  it("prefers picker.new_menu over new_subpicker when both exist (styled menu, 2026-06-01)", function()
    stack.push("alpha", router.ctx, nil)
    local called = {}
    package.loaded["volt-picker"] = {
      is_alive = function() return true end,
      new_menu = function(parent_id, spec)
        called.menu = { parent_id = parent_id, spec = spec }; return 7
      end,
      new_subpicker = function() called.subpicker = true; return 1 end,
    }
    router.navigate({ kind = "menu", to_id = "alpha", items = { { text = "x" } } })
    assert.is_table(called.menu)                 -- new_menu used
    assert.equals("alpha", called.menu.parent_id)
    assert.is_function(called.menu.spec.on_choice)
    assert.is_function(called.menu.spec.on_dismiss)
    assert.is_nil(called.subpicker)              -- new_subpicker NOT used when new_menu present
    assert.equals(7, router._menu_view_id)
  end)

  it("falls back to picker.new_subpicker when new_menu is absent", function()
    stack.push("alpha", router.ctx, nil)
    local used
    package.loaded["volt-picker"] = {
      is_alive = function() return true end,
      new_subpicker = function() used = "subpicker"; return 1 end,
    }
    router.navigate({ kind = "menu", to_id = "alpha", items = {} })
    assert.equals("subpicker", used)
    assert.equals(1, router._menu_view_id)
  end)

  it("the overlay does NOT push a router frame (stays off the stack)", function()
    stack.push("alpha", router.ctx, nil)
    package.loaded["volt-picker"] = {
      is_alive = function() return true end,
      new_subpicker = function() return 1 end,
    }
    router.navigate({ kind = "menu", to_id = "alpha", items = {} })
    assert.equals(1, stack.depth())          -- only the parent
    assert.equals("alpha", router.current())
  end)

  it("on_dismiss dispatches dismissed_overlay (parent frame stays)", function()
    stack.push("alpha", router.ctx, nil)
    local spec
    package.loaded["volt-picker"] = {
      is_alive = function() return true end,
      new_subpicker = function(_, s) spec = s; return 1 end,
    }
    router.navigate({ kind = "menu", to_id = "alpha", items = {} })
    spec.on_dismiss()
    assert.equals("dismissed_overlay", router._last_close_reason)
    assert.equals(1, stack.depth())          -- parent survived
  end)

  it("records the menu view id for lifecycle ownership", function()
    stack.push("alpha", router.ctx, nil)
    package.loaded["volt-picker"] = {
      is_alive = function() return true end,
      new_subpicker = function() return 99 end,
    }
    router.navigate({ kind = "menu", to_id = "alpha", items = {} })
    assert.equals(99, router._menu_view_id)
  end)
end)

describe("RC-2.3: volt backend does not block menus on missing Snacks", function()
  it("show_action_menu opens the overlay under volt even with Snacks absent", function()
    local r, _ = fresh()
    require("router.config").setup({ backend = "volt" })
    local saved_snacks = _G.Snacks
    _G.Snacks = nil  -- simulate snacks never loaded
    local opened = false
    package.loaded["volt-picker"] = {
      is_alive = function() return true end,
      new_subpicker = function() opened = true; return 1 end,
    }
    r._internal.stack.push("alpha", r.ctx, nil)
    require("router.renderer").show_action_menu(
      { { key = "<C-x>", desc = "x", run = function() end } },
      nil, "alpha", r, nil, "")
    _G.Snacks = saved_snacks
    require("router.config").setup({ backend = "snacks" })
    assert.is_true(opened, "menu overlay must open under volt without Snacks")
  end)

  it("show_scope_menu opens the overlay under volt even with Snacks absent", function()
    local r, _ = fresh()
    require("router.config").setup({ backend = "volt" })
    local saved_snacks = _G.Snacks
    _G.Snacks = nil
    local opened = false
    package.loaded["volt-picker"] = {
      is_alive = function() return true end,
      new_subpicker = function() opened = true; return 1 end,
    }
    r._internal.stack.push("alpha", r.ctx, nil)
    require("router.renderer").show_scope_menu("alpha", r)
    _G.Snacks = saved_snacks
    require("router.config").setup({ backend = "snacks" })
    assert.is_true(opened, "scope overlay must open under volt without Snacks")
  end)
end)

describe("PC-2: _internal_nested retired from lua/router/ (Commit 5)", function()
  it("_internal_nested has zero occurrences in lua/router/", function()
    local root = vim.fn.fnamemodify(
      vim.fn.resolve(debug.getinfo(1, "S").source:sub(2)), ":p:h:h:h")
    local out = vim.fn.system(
      string.format("grep -rn '_internal_nested' %s/lua/router/ | wc -l", root))
    assert.equals(0, tonumber((out:gsub("%s+", ""))) or -1)
  end)
end)
