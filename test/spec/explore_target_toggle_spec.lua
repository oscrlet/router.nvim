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
  r.setup({ entry_command = "RouterTargetSpec", entry_keymap = nil })
  require("router.subtrees").register_all()
  return r, require("router.tree")
end

local function find_key(actions, key)
  for _, a in ipairs(actions) do if a.key == key then return a end end
end

describe("<M-t> target toggle", function()
  it("present on all four explore nodes", function()
    local _, tree = fresh()
    for _, id in ipairs({ "files_explore", "files_explore_flat", "dirs_explore", "dirs_explore_flat" }) do
      assert.is_table(find_key(tree.get(id).actions, "<M-t>"))
    end
  end)

  it("from files_explore opens dirs_explore with target=dir, scope preserved", function()
    local r, tree = fresh()
    r.ctx.nav = { scope = { "/x" }, mode = "recursive", target = "file" }
    r._internal.stack.push("files_explore", r.ctx, nil, nil)
    local opened
    local real_open = r.open
    r.open = function(id, c) opened = { id = id, c = c } end
    find_key(tree.get("files_explore").actions, "<M-t>").after(r.ctx)
    r.open = real_open
    assert.equals("dirs_explore", opened.id)
    assert.same({ "/x" }, opened.c.nav.scope)
    assert.equals("dir", opened.c.nav.target)
  end)

  it("from dirs_explore_flat opens files_explore_flat with target=file", function()
    local r, tree = fresh()
    r.ctx.nav = { scope = { "/x" }, mode = "flat", target = "dir" }
    r._internal.stack.push("dirs_explore_flat", r.ctx, nil, nil)
    local opened
    local real_open = r.open
    r.open = function(id, c) opened = { id = id, c = c } end
    find_key(tree.get("dirs_explore_flat").actions, "<M-t>").after(r.ctx)
    r.open = real_open
    assert.equals("files_explore_flat", opened.id)
    assert.equals("file", opened.c.nav.target)
  end)

  it("clears ctx.nav.pending (cancels any in-flight op)", function()
    local r, tree = fresh()
    r.ctx.nav = { scope = { "/x" }, target = "file", pending = { kind = "move", items = {} } }
    r._internal.stack.push("files_explore", r.ctx, nil, nil)
    local opened
    local real_open = r.open
    r.open = function(id, c) opened = { id = id, c = c } end
    find_key(tree.get("files_explore").actions, "<M-t>").after(r.ctx)
    r.open = real_open
    assert.is_nil(opened.c.nav.pending)
  end)
end)

describe("<C-r> mode toggle (dynamic per current node)", function()
  it("from files_explore goes to files_explore_flat", function()
    local r, tree = fresh()
    r.ctx.nav = { scope = { "/x" }, target = "file" }
    r._internal.stack.push("files_explore", r.ctx, nil, nil)
    local opened
    local real_open = r.open
    r.open = function(id) opened = id end
    find_key(tree.get("files_explore").actions, "<C-r>").after(r.ctx)
    r.open = real_open
    assert.equals("files_explore_flat", opened)
  end)

  it("from dirs_explore goes to dirs_explore_flat (NOT files_explore_flat)", function()
    local r, tree = fresh()
    r.ctx.nav = { scope = { "/x" }, target = "dir" }
    r._internal.stack.push("dirs_explore", r.ctx, nil, nil)
    local opened
    local real_open = r.open
    r.open = function(id) opened = id end
    find_key(tree.get("dirs_explore").actions, "<C-r>").after(r.ctx)
    r.open = real_open
    assert.equals("dirs_explore_flat", opened)
  end)

  it("from dirs_explore_flat goes to dirs_explore (NOT files_explore)", function()
    local r, tree = fresh()
    r.ctx.nav = { scope = { "/x" }, target = "dir" }
    r._internal.stack.push("dirs_explore_flat", r.ctx, nil, nil)
    local opened
    local real_open = r.open
    r.open = function(id) opened = id end
    find_key(tree.get("dirs_explore_flat").actions, "<C-r>").after(r.ctx)
    r.open = real_open
    assert.equals("dirs_explore", opened)
  end)
end)
