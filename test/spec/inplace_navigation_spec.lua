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
  require("router.config").setup({ backend = "volt" })
  r.setup({ backend = "volt", entry_command = "RouterInplaceSpec", entry_keymap = nil, explore_command = "" })
  require("router.subtrees").register_all()
  return r
end

describe("complete Session close key", function()
  it("defaults abort to <C-c>", function()
    fresh()
    assert.equals("<C-c>", require("router.config").get().keys.abort)
  end)
end)

describe("renderer nav paths skip picker:close()", function()
  local function make_picker_stub()
    local closes = 0
    return {
      close   = function() closes = closes + 1 end,
      current = function() return nil end,
      items   = function() return {} end,
      _closes = function() return closes end,
    }
  end

  it("router_dive action does NOT call picker:close()", function()
    local r = fresh()
    r.ctx.nav = { scope = { "/scope" }, mode = "recursive", target = "file" }
    r._internal.stack.push("files_explore", r.ctx, nil, nil)
    r.open = function() end
    local node = r._internal.tree.get("files_explore")
    local actions = select(1, require("router.renderer")._build_actions(node, "files_explore", r))
    local p = make_picker_stub()
    actions.router_dive(p)
    assert.equals(0, p._closes())
  end)

  it("router_go_back action does NOT call picker:close()", function()
    local r = fresh()
    r._internal.stack.push("files_explore", r.ctx, nil, nil)
    r._internal.stack.push("files_explore_flat", r.ctx, nil, nil)
    r.open = function() end
    local node = r._internal.tree.get("files_explore_flat")
    local actions = select(1, require("router.renderer")._build_actions(node, "files_explore_flat", r))
    local p = make_picker_stub()
    actions.router_go_back(p)
    assert.equals(0, p._closes())
  end)

  it("router_change_scope action does NOT call picker:close()", function()
    local r = fresh()
    r._internal.stack.push("files_explore", r.ctx, nil, nil)
    r.open = function() end
    local renderer = require("router.renderer")
    renderer.show_scope_menu = function() end
    local node = r._internal.tree.get("files_explore")
    local actions = select(1, renderer._build_actions(node, "files_explore", r))
    local p = make_picker_stub()
    actions.router_change_scope(p)
    assert.equals(0, p._closes())
  end)

  it("router_action_menu action does NOT call picker:close()", function()
    local r = fresh()
    r._internal.stack.push("files_explore", r.ctx, nil, nil)
    local renderer = require("router.renderer")
    renderer.show_action_menu = function() end
    local node = r._internal.tree.get("files_explore")
    local actions = select(1, renderer._build_actions(node, "files_explore", r))
    local p = make_picker_stub()
    actions.router_action_menu(p)
    assert.equals(0, p._closes())
  end)

  it("router_abort action STILL calls picker:close()", function()
    local r = fresh()
    -- Configure router with an abort keybind so router_abort is defined.
    r.setup({ entry_command = "RouterInplaceSpec", entry_keymap = nil,
              explore_command = "", keys = { abort = "<C-x>" } })
    require("router.subtrees").register_all()
    r._internal.stack.push("files_explore", r.ctx, nil, nil)
    local node = r._internal.tree.get("files_explore")
    local actions = select(1, require("router.renderer")._build_actions(node, "files_explore", r))
    local p = make_picker_stub()
    if actions.router_abort then
      actions.router_abort(p)
      assert.equals(1, p._closes())
    end
  end)
end)

-- 阶段2 C5: the action/scope menus are now overlays (picker.new_subpicker),
-- which inherently keep the parent View intact and off the router stack. The
-- retired _internal_nested flag was the old way to express "don't clobber the
-- parent"; the overlay lifecycle replaces it. Migrated to assert the overlay
-- is opened against the parent.
describe("show_action_menu overlay behavior", function()
  it("opens as an overlay (new_subpicker) against the parent", function()
    local r = fresh()
    local captured = {}
    package.loaded["volt-picker"] = {
      is_alive = function() return true end,
      new_subpicker = function(parent_id, spec)
        captured.parent_id, captured.spec = parent_id, spec
        return 1
      end,
    }
    require("router.renderer").show_action_menu({
      { key = "<M-z>", desc = "do thing", run = function() end, after = "stay" },
    }, nil, "files_explore", r, nil, "")
    assert.equals("files_explore", captured.parent_id)
    assert.is_table(captured.spec)
  end)
end)

describe("show_scope_menu overlay behavior", function()
  it("opens as an overlay (new_subpicker) against the parent", function()
    local r = fresh()
    local captured = {}
    package.loaded["volt-picker"] = {
      is_alive = function() return true end,
      new_subpicker = function(parent_id, spec)
        captured.parent_id, captured.spec = parent_id, spec
        return 1
      end,
    }
    require("router.renderer").show_scope_menu("files_explore", r)
    assert.equals("files_explore", captured.parent_id)
    assert.is_table(captured.spec)
  end)
end)

-- ───────────────────────────────────────────────────────────────────────
-- Volt-backend nav keys must NOT call handle.teardown.
--
-- backend.lua builds opts.keys[<nav_key>] = function(handle) … end via
-- the nav_names interception (router_dive / router_go_back /
-- router_change_scope use volt-native handle teardown, NOT the
-- snacks-style picker:close in renderer's action handlers). If any of
-- these handlers calls handle.teardown(), the volt singleton dies, all
-- 5 windows close, and the next router.open rebuilds the picker from
-- scratch — the visible flicker users see between frames. Only the
-- genuine-exit key (router_abort) is allowed to tear down.
-- ───────────────────────────────────────────────────────────────────────
describe("volt backend nav keys preserve session (no teardown)", function()
  local function make_opts(key, action_name)
    return {
      win = { input = { keys = { [key] = { action_name, mode = { "i", "n" } } } } },
      _router_key_meta = { [key] = { after = "stay" } },
      actions = { [action_name] = function() end },
    }
  end

  local function make_handle()
    local state = { td_called = false }
    local handle = {
      current   = function() return { file = "/scope/a/b.lua" } end,
      teardown  = function() state.td_called = true end,
      snapshot  = function() return { pattern = "" } end,
    }
    return handle, state
  end

  it("dive key does NOT call handle.teardown", function()
    fresh()
    local out = require("router.backend")._translate(make_opts("<C-l>", "router_dive"))
    assert.is_truthy(out.keys and out.keys["<C-l>"])
    local handle, state = make_handle()
    -- Stub renderer._dive so the handler completes without side effects.
    require("router.renderer")._dive = function() end
    pcall(out.keys["<C-l>"], handle)
    assert.is_false(state.td_called, "dive must NOT call handle.teardown")
  end)

  it("go_back key does NOT call handle.teardown", function()
    local r = fresh()
    local out = require("router.backend")._translate(make_opts("<C-o>", "router_go_back"))
    assert.is_truthy(out.keys and out.keys["<C-o>"])
    local handle, state = make_handle()
    r.go_back = function() end
    pcall(out.keys["<C-o>"], handle)
    assert.is_false(state.td_called, "go_back must NOT call handle.teardown")
  end)

  it("change_scope key does NOT call handle.teardown", function()
    local r = fresh()
    local out = require("router.backend")._translate(make_opts("<M-s>", "router_change_scope"))
    assert.is_truthy(out.keys and out.keys["<M-s>"])
    local handle, state = make_handle()
    r.current_node_id = function() return "files_explore" end
    require("router.renderer").show_scope_menu = function() end
    pcall(out.keys["<M-s>"], handle)
    assert.is_false(state.td_called, "change_scope must NOT call handle.teardown")
  end)

  it("abort key delegates the complete close transaction to Router", function()
    local r = fresh()
    local out = require("router.backend")._translate(make_opts("<C-c>", "router_abort"))
    assert.is_truthy(out.keys and out.keys["<C-c>"])
    local handle, state = make_handle()
    local aborted = false
    r.abort = function() aborted = true end
    pcall(out.keys["<C-c>"], handle)
    assert.is_true(aborted, "abort MUST delegate to router.abort")
    assert.is_false(state.td_called,
      "backend key must not tear down before Router records the abort")
  end)
end)
