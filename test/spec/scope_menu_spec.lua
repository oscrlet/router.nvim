-- 阶段2 C5: scope/action menus are overlays via picker.new_subpicker.
-- These regression-net tests migrate from capturing the old
-- backend.pick / Snacks.picker.pick opts (title/actions.confirm) to the
-- new overlay_spec {items, format, on_choice} (frozen §3). The captured
-- semantics — item list contents + confirm behavior — are unchanged.
_G.Snacks = _G.Snacks or {}
_G.Snacks.picker = _G.Snacks.picker or setmetatable({}, {
  __index = function(_, _) return function(_) end end,
})
_G.Snacks.picker.pick = _G.Snacks.picker.pick or function(_) end

-- Install a new_subpicker stub on the live picker module and return a table
-- whose `.spec` is filled when the overlay is opened.
local function capture_overlay()
  local cap = {}
  package.loaded["volt-picker"] = package.loaded["volt-picker"] or {}
  package.loaded["volt-picker"].is_alive = function() return true end
  package.loaded["volt-picker"].new_subpicker = function(parent_id, spec)
    cap.parent_id = parent_id
    cap.spec = spec
    return 1
  end
  return cap
end

local function fresh()
  for k, _ in pairs(package.loaded) do
    if k == "router" or k:sub(1, 7) == "router." then package.loaded[k] = nil end
  end
  local r = require("router")
  require("router.config").setup({ backend = "volt" })
  r.setup({ backend = "volt", entry_command = "RouterScopeSpec", entry_keymap = nil })
  require("router.subtrees").register_all()
  return r
end

describe("renderer.show_scope_menu (overlay)", function()
  it("builds a transient chooser listing all scope options", function()
    local r = fresh()
    local cap = capture_overlay()
    require("router.renderer").show_scope_menu("files_find_files", r)
    assert.is_table(cap.spec)
    assert.equals("files_find_files", cap.parent_id)
    assert.equals(5, #cap.spec.items)
    assert.equals("cwd", cap.spec.items[1].id)
  end)

  it("choosing a non-interactive scope re-opens the parent scoped + chipped", function()
    local r = fresh()
    local cap = capture_overlay()
    require("router.renderer").show_scope_menu("search_grep", r)

    local opened
    local real_open = r.open
    r.open = function(id, c, s, o) opened = { id = id, o = o } end
    -- item 1 == cwd
    cap.spec.on_choice(cap.spec.items[1])
    r.open = real_open

    assert.equals("search_grep", opened.id)
    assert.same({ vim.uv.cwd() }, opened.o.picker_opts.dirs)
    assert.equals("cwd", opened.o.breadcrumb_chip)
  end)
end)

describe("show_action_menu Change scope entry (overlay)", function()
  it("includes a 'Change scope…' built-in when the parent node is scopeable", function()
    local r = fresh()
    r._internal.tree.register_node("scopey", { title = "Scopey", scopeable = true })
    local cap = capture_overlay()
    -- query "" + no filtered items so the only built-in is change_scope
    require("router.renderer").show_action_menu({}, nil, "scopey", r, nil, "")
    local found = false
    for _, it in ipairs(cap.spec.items) do
      if it._builtin == "change_scope" then found = true end
    end
    assert.is_true(found)
  end)

  it("omits 'Change scope…' for a non-scopeable parent", function()
    local r = fresh()
    r._internal.tree.register_node("plainy", { title = "Plainy" })
    local cap = capture_overlay()
    -- Provide one node action so the menu isn't empty (empty re-opens parent).
    require("router.renderer").show_action_menu(
      { { key = "<C-x>", desc = "x", run = function() end } }, nil, "plainy", r, nil, "")
    for _, it in ipairs(cap.spec.items) do
      assert.not_equals("change_scope", it._builtin)
    end
  end)
end)

describe("scopeable node markers", function()
  it("marks the directory-scoped leaf nodes scopeable", function()
    local r = fresh()
    local t = r._internal.tree
    assert.is_true(t.get("search_grep").scopeable == true)
    assert.is_true(t.get("search_find").scopeable == true)
    assert.is_true(t.get("files_find_files").scopeable == true)
  end)

  it("leaves content-defined nodes non-scopeable", function()
    local r = fresh()
    local t = r._internal.tree
    assert.is_nil(t.get("clipboard").scopeable)
    assert.is_nil(t.get("files_buffers").scopeable)
  end)
end)

describe("show_scope_menu includes registered scopes (overlay)", function()
  it("lists builtins + a registered scope", function()
    local r = fresh()
    require("router.scope").register({
      id = "ws_tab", label = "Tab projects",
      get = function(cb) cb({ "/p" }, "tab") end,
    })
    local cap = capture_overlay()
    require("router.renderer").show_scope_menu("files_find_files", r)
    assert.equals(6, #cap.spec.items)
    assert.equals("ws_tab", cap.spec.items[6].id)
  end)
end)
