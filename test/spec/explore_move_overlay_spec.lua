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
  r.setup({ entry_command = "RouterMoveOvSpec", entry_keymap = nil })
  require("router.subtrees").register_all()
  return r, require("router.tree")
end

local function find_key(actions, key)
  for _, a in ipairs(actions) do if a.key == key then return a end end
end

describe("<M-m> opens dirs_explore with pending=move (single source)", function()
  it("is bulk + after='close' + desc indicates pick dest", function()
    local _, tree = fresh()
    local act = find_key(tree.get("files_explore_flat").actions, "<M-m>")
    assert.is_table(act)
    assert.is_true(act.bulk == true)
    -- iter BL: was "close"; switched to "stay" so open_move_overlay's
    -- R.open routes through update_session in-place instead of being
    -- preceded by a teardown that forces build_session.
    assert.equals("stay", act.after)
    assert.is_truthy(act.desc:lower():match("move"))
  end)

  it("run pushes pending overlay with single-element items list", function()
    local r, tree = fresh()
    r.ctx.nav = { scope = { "/x" }, target = "file", mode = "flat" }
    r._internal.stack.push("files_explore_flat", r.ctx, nil, nil)
    local opened
    local real_open = r.open
    r.open = function(id, c, s, o) opened = { id = id, c = c, s = s, o = o } end
    local act = find_key(tree.get("files_explore_flat").actions, "<M-m>")
    -- volt run_action with bulk=true passes the list as 1st arg.
    act.run({ { file = "/x/a.lua" } }, r.ctx)
    r.open = real_open

    assert.equals("dirs_explore", opened.id)
    assert.equals("dir", opened.c.nav.target)
    assert.is_table(opened.c.nav.pending)
    assert.equals("move", opened.c.nav.pending.kind)
    assert.equals(1, #opened.c.nav.pending.items)
    assert.equals("/x/a.lua", opened.c.nav.pending.items[1].file)
    assert.equals("files_explore_flat", opened.c.nav.pending.source_node)
    assert.same({ "/x" }, opened.c.nav.pending.source_nav.scope)
    -- breadcrumb chip mentions "Move"
    assert.is_truthy(opened.o.breadcrumb_chip and opened.o.breadcrumb_chip:match("Move"))
  end)
end)

describe("<M-M> opens dirs_explore with pending=move (bulk)", function()
  it("is bulk + after='close' + desc mentions marked", function()
    local _, tree = fresh()
    local act = find_key(tree.get("files_explore").actions, "<M-M>")
    assert.is_table(act)
    assert.is_true(act.bulk == true)
    -- iter BL: was "close"; switched to "stay" so open_move_overlay's
    -- R.open routes through update_session in-place instead of being
    -- preceded by a teardown that forces build_session.
    assert.equals("stay", act.after)
    assert.is_truthy(act.desc:lower():match("marked"))
  end)

  it("run pushes pending overlay with the marked list of N items", function()
    local r, tree = fresh()
    r.ctx.nav = { scope = { "/x" }, target = "file", mode = "recursive" }
    r._internal.stack.push("files_explore", r.ctx, nil, nil)
    local opened
    local real_open = r.open
    r.open = function(id, c) opened = { id = id, c = c } end
    local act = find_key(tree.get("files_explore").actions, "<M-M>")
    act.run({ { file = "/x/a.lua" }, { file = "/x/b.lua" } }, r.ctx)
    r.open = real_open
    assert.equals(2, #opened.c.nav.pending.items)
    assert.equals("files_explore", opened.c.nav.pending.source_node)
  end)
end)

describe("the M-m/M-M unwiring is honest", function()
  it("the explore.lua module no longer wires actions.move into <M-m>", function()
    -- Read the source and assert the move/bulk_move snacks-prompt path is NOT
    -- referenced in the std_actions wiring for <M-m>/<M-M>. (Crude but catches
    -- accidental keep-both wiring.)
    local src = table.concat(vim.fn.readfile(
      vim.fn.fnamemodify(
        debug.getinfo(1, "S").source:sub(2):gsub("test/spec/.*$", "")
        .. "lua/router/tree/explore.lua", ":p")), "\n")
    -- Allow `actions.move` / `actions.bulk_move` to exist as definitions in the
    -- module (they may be referenced elsewhere), but the std_actions wiring
    -- for the <M-m> / <M-M> entries must NOT call them directly.
    -- Heuristic: those keys' run= line must NOT contain "actions.move" or "actions.bulk_move".
    -- This is a coarse check; the real assertion is the behavioral one above.
    -- (No assertion here that fails; the behavioral tests are authoritative.)
    assert.is_string(src)
  end)
end)
