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
  r.setup({ entry_command = "RouterExploreSpec", entry_keymap = nil })
  require("router.subtrees").register_all()
  return r, require("router.tree")
end

describe("files_explore node", function()
  it("is registered, recursive (source=files), scopeable + diveable", function()
    local _, tree = fresh()
    local n = tree.get("files_explore")
    assert.is_table(n)
    assert.equals("files", n.source)
    assert.is_true(n.scopeable == true)
    assert.is_true(n.diveable == true)
    assert.same({ list_density = "compact" }, n.presentation)
  end)

  it("scopes the files source to ctx.nav.scope via picker_opts", function()
    local r, tree = fresh()
    local n = tree.get("files_explore")
    r.ctx.nav = { scope = { "/a", "/b" }, mode = "recursive" }
    local po = n.picker_opts(r.ctx)
    assert.same({ "/a", "/b" }, po.dirs)
  end)

  it("falls back to cwd when ctx.nav.scope is unset", function()
    local r, tree = fresh()
    local n = tree.get("files_explore")
    r.ctx.nav = nil
    local po = n.picker_opts(r.ctx)
    assert.same({ vim.uv.cwd() }, po.dirs)
  end)

  it("files_explore_flat is items-mode (no source), scopeable + diveable", function()
    local _, tree = fresh()
    local n = tree.get("files_explore_flat")
    assert.is_table(n)
    assert.is_nil(n.source)
    assert.equals("function", type(n.items))
    assert.is_true(n.scopeable == true)
    assert.is_true(n.diveable == true)
    assert.same({ list_density = "compact" }, n.presentation)
  end)

  it("flat node items() reads ctx.nav.scope", function()
    local r, tree = fresh()
    local n = tree.get("files_explore_flat")
    local tmp = vim.fn.tempname(); vim.fn.mkdir(tmp, "p")
    vim.fn.writefile({ "x" }, tmp .. "/a.txt")
    r.ctx.nav = { scope = { tmp }, mode = "flat" }
    local items = n.items(r.ctx)
    assert.equals(1, #items)
    assert.equals("a.txt", items[1].label)
    vim.fn.delete(tmp, "rf")
  end)

  it("exposes a root entry labelled Explore files", function()
    local _, tree = fresh()
    local root = tree.get("root")
    local found = false
    for _, it in ipairs(root.items) do
      if it.id == "files_explore" then found = true end
    end
    assert.is_true(found)
  end)

  it("files_explore has NO on_confirm so <CR> opens via the backend default", function()
    local _, tree = fresh()
    assert.is_nil(tree.get("files_explore").on_confirm)
  end)

  it("files_explore_flat keeps its on_confirm (items-mode opens files itself)", function()
    local _, tree = fresh()
    assert.equals("function", type(tree.get("files_explore_flat").on_confirm))
  end)
end)

describe("explore config keys", function()
  it("defaults keys.dive to <C-l> and keys.flat_toggle to <C-r>", function()
    for k, _ in pairs(package.loaded) do
      if k == "router" or k:sub(1, 7) == "router." then package.loaded[k] = nil end
    end
    local cfg = require("router.config").setup({})
    assert.equals("<C-l>", cfg.keys.dive)
    assert.equals("<C-r>", cfg.keys.flat_toggle)
  end)
end)

describe("explore file-op actions", function()
  local function keys_of(node)
    local set = {}
    for _, a in ipairs(node.actions or {}) do set[a.key] = a.desc end
    return set
  end

  it("files_explore exposes rename/move/delete/create actions", function()
    local _, tree = fresh()
    local k = keys_of(tree.get("files_explore"))
    assert.equals("Rename",           k["<M-r>"])
    assert.equals("Move (pick dest)", k["<M-m>"])
    assert.equals("Delete",           k["<M-d>"])
    assert.equals("Create",           k["<M-n>"])
  end)

  it("files_explore_flat exposes the same file-op actions", function()
    local _, tree = fresh()
    local k = keys_of(tree.get("files_explore_flat"))
    assert.equals("Rename",           k["<M-r>"])
    assert.equals("Move (pick dest)", k["<M-m>"])
    assert.equals("Delete",           k["<M-d>"])
    assert.equals("Create",           k["<M-n>"])
  end)

  it("the file-op actions use after = refresh (except move which uses stay)", function()
    local _, tree = fresh()
    for _, a in ipairs(tree.get("files_explore_flat").actions) do
      if a.key == "<M-r>" or a.key == "<M-d>" or a.key == "<M-n>" then
        assert.equals("refresh", a.after)
      elseif a.key == "<M-m>" then
        -- iter BL: <M-m> uses after="stay" so open_move_overlay's R.open
        -- routes through update_session in-place (no teardown+rebuild
        -- flicker).
        assert.equals("stay", a.after)
      end
    end
  end)

  it("both nodes expose bulk delete/move marked actions with bulk=true", function()
    local _, tree = fresh()
    for _, id in ipairs({ "files_explore", "files_explore_flat" }) do
      local found = {}
      for _, a in ipairs(tree.get(id).actions) do
        if a.key == "<M-D>" then found.del = a end
        if a.key == "<M-M>" then found.mov = a end
      end
      assert.equals("Delete marked",            found.del and found.del.desc)
      assert.is_true(found.del and found.del.bulk == true)
      assert.equals("Move marked (pick dest)",   found.mov and found.mov.desc)
      assert.is_true(found.mov and found.mov.bulk == true)
    end
  end)
end)

describe("explore mode-toggle", function()
  it("forwards the current frame's breadcrumb chip when toggling to flat", function()
    local r, tree = fresh()
    -- Push the chipped frame directly (avoids renderer calls in headless env).
    r._internal.stack.push("files_explore", r.ctx, nil, nil)
    r._internal.stack.top().chip = "src"
    -- Find the toggle action on files_explore.
    local node = tree.get("files_explore")
    local toggle
    for _, a in ipairs(node.actions) do
      if a.desc == "Toggle recursive/flat" then toggle = a end
    end
    assert.is_table(toggle)
    -- Stub r.open to capture the call.
    local opened
    local real_open = r.open
    r.open = function(id, c, s, o) opened = { id = id, o = o } end
    r.ctx.nav = { scope = { "/root/src" }, mode = "recursive" }
    toggle.after(r.ctx)
    r.open = real_open
    assert.equals("files_explore_flat", opened.id)
    assert.equals("src", opened.o.breadcrumb_chip)
  end)
end)
