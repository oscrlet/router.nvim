_G.Snacks = _G.Snacks or {}
_G.Snacks.picker = _G.Snacks.picker or setmetatable({}, {
  __index = function(_, _) return function(_) end end,
})
_G.Snacks.picker.pick = _G.Snacks.picker.pick or function(_) end

local function reload()
  for k, _ in pairs(package.loaded) do
    if k == "router" or k:sub(1, 7) == "router." then package.loaded[k] = nil end
  end
  return require("router.explore")
end

describe("router.explore.reveal_args", function()
  it("seeds scope from the file's directory, flat mode, preselects file", function()
    local E = reload()
    local args = E.reveal_args("/home/me/proj/src/main.lua")
    assert.same({ "/home/me/proj/src" }, args.ctx_init.nav.scope)
    assert.equals("flat", args.ctx_init.nav.mode)
    assert.equals("main.lua", args.preselect)
    assert.equals("src", args.chip)
  end)

  it("falls back to cwd for an unnamed buffer", function()
    local E = reload()
    local args = E.reveal_args("")
    assert.same({ vim.uv.cwd() }, args.ctx_init.nav.scope)
    assert.equals("flat", args.ctx_init.nav.mode)
    assert.is_nil(args.preselect)
  end)
end)

describe("router.reveal", function()
  it("opens files_explore_flat scoped+chipped with empty-prompt snapshot", function()
    for k, _ in pairs(package.loaded) do
      if k == "router" or k:sub(1, 7) == "router." then package.loaded[k] = nil end
    end
    local r = require("router")
    r.setup({ entry_command = "RouterRevealSpec", entry_keymap = nil })
    require("router.subtrees").register_all()

    -- Name the current buffer so reveal takes the named-file branch.
    vim.api.nvim_buf_set_name(0, "/tmp/foo/bar.lua")

    local opened
    local real_open = r.open
    r.open = function(id, ctx_init, snapshot, overrides)
      opened = { id = id, ctx_init = ctx_init, snapshot = snapshot, overrides = overrides }
    end
    r.reveal()
    r.open = real_open

    assert.equals("files_explore_flat", opened.id)
    assert.same({ "/tmp/foo" }, opened.ctx_init.nav.scope)
    assert.equals("flat", opened.ctx_init.nav.mode)
    assert.same({ prompt = "" }, opened.snapshot)
    assert.equals("foo", opened.overrides.breadcrumb_chip)
  end)
end)
