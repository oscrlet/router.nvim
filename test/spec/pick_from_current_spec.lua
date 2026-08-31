-- Asserts the action-menu "Pick from current" built-in:
--   * router_action_menu captures picker:items() before closing
--   * show_action_menu prepends a synthetic Pick-from-current entry
--   * confirming it calls router.open(node_id, nil, {prompt=''},
--       { items = filtered, source = vim.NIL, title = 'Narrowed (N)' })
--   * router.open with overrides applies them to the node spec for the
--     pick (vim.NIL removes inherited keys like node.source).

_G.Snacks = _G.Snacks or {}
_G.Snacks.picker = _G.Snacks.picker or setmetatable({}, {
  __index = function(_, _) return function(_) end end,
})

local function fresh()
  for k in pairs(package.loaded) do
    if (k == "router" or k:sub(1, 7) == "router.")
      and k ~= "router.preview" then
      package.loaded[k] = nil
    end
  end
  local r = require("router")
  require("router.config").setup({ backend = "volt" })
  r.setup({ entry_command = "RouterPickFromCurrent", entry_keymap = nil })
  return r, require("router.renderer")
end

local function capture(renderer, node, ctx)
  local got
  local prev = _G.Snacks.picker.pick
  _G.Snacks.picker.pick = function(opts) got = opts end
  pcall(renderer.show, node, ctx, nil)
  _G.Snacks.picker.pick = prev
  return got
end

-- 阶段2 C5: the action menu is an overlay (picker.new_subpicker). Capture the
-- overlay_spec instead of the old backend.pick opts; spec.items carries the
-- synthetic pick-from-current / change_scope built-ins exactly as before.
local function capture_menu(renderer, ...)
  local cap = {}
  require("router.config").get().backend = "volt"
  package.loaded["volt-picker"] = package.loaded["volt-picker"] or {}
  package.loaded["volt-picker"].is_alive = function() return true end
  package.loaded["volt-picker"].new_subpicker = function(parent_id, spec)
    cap.parent_id, cap.spec = parent_id, spec
    return 1
  end
  renderer.show_action_menu(...)
  require("router.config").get().backend = "snacks"
  return cap.spec
end

describe("show_action_menu pick from current", function()
  it("prepends a synthetic entry when filtered_items is non-empty",
    function()
      local _, renderer = fresh()
      local spec = capture_menu(renderer,
        { { key = "<C-x>", desc = "do x", run = function() end } },
        { id = "parent_item" },
        "parent_node",
        require("router"),
        { { id = "a" }, { id = "b" }, { id = "c" } },
        "foo")
      assert.is_table(spec)
      assert.is_table(spec.items)
      assert.equals(2, #spec.items, "expected synthetic + 1 user action")
      assert.equals("pick_from_current", spec.items[1]._builtin)
      assert.matches("Pick from current %(3 items%)", spec.items[1].desc)
    end)

  it("omits the synthetic entry when the query is empty (nothing narrowed)",
    function()
      local _, renderer = fresh()
      local spec = capture_menu(renderer,
        { { key = "<C-x>", desc = "do x", run = function() end } },
        { id = "parent_item" }, "parent_node", require("router"),
        { { id = "a" }, { id = "b" } }, "")
      assert.equals(1, #spec.items, "no synthetic entry without an active query")
      assert.is_nil(spec.items[1]._builtin)
    end)

  it("omits the synthetic entry when filtered_items is empty/nil",
    function()
      local _, renderer = fresh()
      local spec = capture_menu(renderer,
        { { key = "<C-x>", desc = "do x", run = function() end } },
        nil, "parent_node", require("router"), nil)
      assert.equals(1, #spec.items)
      assert.is_nil(spec.items[1]._builtin)
    end)

  it("nothing actionable + no filtered items: re-open parent, no menu",
    function()
      local r, renderer = fresh()
      r._internal.tree.register_node("parent_node",
        { title = "Parent", items = { { id = "x", label = "X" } } })
      local opened = false
      local prev = _G.Snacks.picker.pick
      _G.Snacks.picker.pick = function(_) opened = true end
      renderer.show_action_menu(nil, nil, "parent_node",
        require("router"), nil)
      _G.Snacks.picker.pick = prev
      -- The menu picker was not opened; instead router.open re-opened
      -- the parent (which goes through Snacks.picker.pick once for the
      -- parent, so opened=true). The synthetic-only path matters: it
      -- did not open an empty action picker first.
      assert.is_true(opened, "router.open(parent) should have fired")
    end)

  it("offers the primary confirm action for navigation-only nodes", function()
    local r, renderer = fresh()
    r._internal.tree.register_node("target", { title = "Target", items = {} })
    r._internal.tree.register_node("parent_node", {
      title = "Parent",
      items = { { id = "target", label = "Target" } },
      on_confirm = function(item) return item and item.id end,
    })
    local spec = capture_menu(renderer, nil, { id = "target" },
      "parent_node", r, nil, "")
    assert.is_table(spec)
    assert.equals(1, #spec.items)
    assert.equals("confirm", spec.items[1]._builtin)
    assert.equals("Open selected", spec.items[1].desc)

    local opened
    local prev = _G.Snacks.picker.pick
    _G.Snacks.picker.pick = function(opts) opened = opts end
    spec.on_choice(spec.items[1])
    _G.Snacks.picker.pick = prev
    assert.is_table(opened, "primary action must open the selected target")
    assert.equals("target", r.current_node_id())
  end)
end)

describe("router.open overrides", function()
  it("merges overrides onto the node spec for the pick", function()
    local r, renderer = fresh()
    r._internal.tree.register_node("nx",
      { title = "Original", source = "files", items = nil })
    local got = capture(renderer, vim.tbl_extend("force", { _id = "nx" },
      { title = "Override", source = "files", items = { { id = "a" } } }),
      r.ctx)
    -- (round-trip via tree+open is tested separately; this just shows
    -- the renderer accepts an items+source-bearing node.)
    assert.is_truthy(got)
  end)

  it("picker_opts in overrides deep-merges with the node's defaults",
    function()
      local r = fresh()
      r._internal.tree.register_node("nz", {
        title  = "Z",
        source = "grep_word",
        picker_opts = { live = true, args = { "--fixed-strings" } },
      })
      local got
      local prev = _G.Snacks.picker.pick
      _G.Snacks.picker.pick = function(opts) got = opts end
      -- Caller patches one key (cwd); node defaults must survive.
      r.open("nz", nil, nil, { picker_opts = { cwd = "/tmp" } })
      _G.Snacks.picker.pick = prev
      assert.is_table(got)
      assert.equals("/tmp", got.cwd, "override key applied")
      assert.is_true(got.live, "node-default live = true survived")
      assert.same({ "--fixed-strings" }, got.args,
        "node-default args survived")
    end)

  it("picker_opts deep-merge supports function form on either side",
    function()
      local r = fresh()
      r._internal.tree.register_node("nz2", {
        title  = "Z2",
        source = "grep_word",
        -- Lazy form on the node side.
        picker_opts = function() return { live = true, pattern = "X" } end,
      })
      local got
      local prev = _G.Snacks.picker.pick
      _G.Snacks.picker.pick = function(opts) got = opts end
      -- Lazy form on the override side too.
      r.open("nz2", nil, nil, {
        picker_opts = function() return { cwd = "/tmp", pattern = "Y" } end,
      })
      _G.Snacks.picker.pick = prev
      assert.is_table(got)
      assert.is_true(got.live, "node default survived")
      assert.equals("/tmp", got.cwd, "override applied")
      assert.equals("Y", got.pattern, "override wins on conflict")
    end)

  it("picker_opts = vim.NIL replaces the node default wholesale",
    function()
      local r = fresh()
      r._internal.tree.register_node("nz3", {
        title  = "Z3",
        source = "grep_word",
        picker_opts = { live = true },
      })
      local got
      local prev = _G.Snacks.picker.pick
      _G.Snacks.picker.pick = function(opts) got = opts end
      r.open("nz3", nil, nil, { picker_opts = vim.NIL })
      _G.Snacks.picker.pick = prev
      assert.is_table(got)
      assert.is_nil(got.live,
        "node-default live should be wiped by vim.NIL override")
    end)

  it("vim.NIL in overrides removes the inherited key", function()
    local r = fresh()
    r._internal.tree.register_node("ny",
      { title = "Y", source = "files" })
    local got
    local prev = _G.Snacks.picker.pick
    _G.Snacks.picker.pick = function(opts) got = opts end
    r.open("ny", nil, nil,
      { items = { { id = "a", label = "A" } }, source = vim.NIL })
    _G.Snacks.picker.pick = prev
    assert.is_table(got)
    assert.is_nil(got.source, "source should be removed by vim.NIL")
    -- Custom-item nodes are wired via opts.finder so refresh-driven
    -- re-runs see fresh data; the override's items are exposed by
    -- calling the finder.
    assert.is_function(got.finder)
    local items = got.finder()
    assert.is_table(items)
    assert.equals("a", items[1].id)
  end)
end)

-- 阶段2 C6 (裁决1 + 契约4): the menu is an overlay; on_choice of the synthetic
-- pick-from-current entry routes navigate{kind="narrow"} → picker.apply with
-- opts {subset, from_id}. Router carries ONLY the materialized subset + parent
-- id; the source-backed vs custom-item two-state is the picker's job now, so
-- these tests assert what ROUTER hands over (not the old source/finder/title
-- overrides which moved to the picker).
local function drive_narrow(renderer, r, parent_node_id, filtered)
  local cap = {}
  require("router.config").get().backend = "volt"
  package.loaded["volt-picker"] = package.loaded["volt-picker"] or {}
  package.loaded["volt-picker"].is_alive = function() return true end
  package.loaded["volt-picker"].active_view_id = function() return 1 end
  package.loaded["volt-picker"].new_subpicker = function(parent_id, spec)
    cap.parent_id, cap.spec = parent_id, spec
    return 1
  end
  package.loaded["volt-picker"].apply = function(view_id, source, opts, snap, fc)
    cap.apply = { view_id = view_id, source = source, opts = opts, snap = snap, fc = fc }
  end
  -- A non-empty query is required for the synthetic pick-from-current entry.
  renderer.show_action_menu({}, nil, parent_node_id, r, filtered, "foo")
  cap.spec.on_choice(cap.spec.items[1])
  return cap.apply
end

describe("pick_from_current confirm flow (narrow dispatch)", function()
  it("source-backed parent: router hands the subset + from_id to picker.apply, "
     .. "carrying no source/finder two-state",
    function()
      local r, renderer = fresh()
      r._internal.tree.register_node("livegrep", {
        title  = "Live Grep",
        source = "grep",
      })
      r._internal.stack.push("livegrep", r.ctx, { prompt = "" })
      assert.equals("/tmp/project", r.update_source_root("/tmp/project"))
      local filtered = {
        { file = "/tmp/a.lua", text = "A line", pos = { 1, 0 } },
        { file = "/tmp/b.lua", text = "B line", pos = { 2, 0 } },
      }
      local apply = drive_narrow(renderer, r, "livegrep", filtered)
      assert.is_table(apply, "picker.apply should have been called")
      assert.same(filtered, apply.opts.subset, "router passes the materialized subset")
      assert.equals("livegrep", apply.opts.from_id)
      assert.is_nil(apply.source, "router carries no source — picker owns it")
      assert.is_nil(apply.opts.finder, "router carries no finder override")
      local segs = r.breadcrumb_segments()
      assert.equals("foo", segs[#segs],
        "narrowed layer's breadcrumb chip is the query")
      -- narrow is in-place (no re-open through adapter), so the router must hand
      -- the recomposed breadcrumb status to the picker or the chip pill freezes
      -- on the parent layer. left == { icon, label } chips (one per breadcrumb
      -- segment, incl. the query) — mirrors the adapter shape so chips keep
      -- their identity glyphs while narrowing.
      assert.is_table(apply.opts.status, "router passes the breadcrumb status pill")
      assert.equals(#segs, #apply.opts.status.left,
        "status.left has one chip per breadcrumb segment")
      for i, seg in ipairs(segs) do
        assert.equals(seg, apply.opts.status.left[i].label,
          "chip label == breadcrumb segment")
        assert.is_true(apply.opts.status.left[i].icon ~= nil
          and apply.opts.status.left[i].icon ~= "",
          "chip carries a non-empty identity glyph")
      end
      assert.is_table(apply.opts.status.right, "status.right == cwd chip")
      assert.is_string(apply.opts.status.right.label, "cwd chip has a label")
      assert.equals("/tmp/project", apply.opts.status.right.label,
        "narrow keeps the active search source root")
      assert.equals("/tmp/project", apply.opts.source_root,
        "narrow threads source root through the backend seam")
      assert.equals("/tmp/project", r.current_source_root(),
        "narrowed frame inherits source root")
      assert.equals("/tmp/project",
        r.stack_snapshot()[#r.stack_snapshot()].source_root,
        "source root is frame-owned and visible in immutable snapshots")
    end)

  it("custom-item parent: same {subset, from_id} hand-off (no two-state in router)",
    function()
      local r, renderer = fresh()
      r._internal.tree.register_node("menu", {
        title = "Menu",
        items = { { id = "ignored", label = "ignored" } },
      })
      local filtered = {
        { id = "alpha", label = "A", target_node = "alpha" },
        { id = "beta",  label = "B", target_node = "beta" },
      }
      local apply = drive_narrow(renderer, r, "menu", filtered)
      assert.is_table(apply)
      assert.same(filtered, apply.opts.subset)
      assert.equals("menu", apply.opts.from_id)
      assert.is_nil(apply.source)
      assert.is_nil(apply.opts.items, "router does not pre-feed items; picker decides")
    end)
end)
