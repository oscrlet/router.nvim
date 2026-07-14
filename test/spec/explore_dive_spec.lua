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
  r.setup({ entry_command = "RouterDiveSpec", entry_keymap = nil })
  require("router.subtrees").register_all()
  return r
end

describe("router_dive nav action", function()
  it("a diveable node's build_actions exposes router_dive on keys.dive", function()
    local r = fresh()
    local captured
    require("router.backend").pick = function(opts) captured = opts end
    r.ctx.nav = { scope = { vim.uv.cwd() }, mode = "recursive" }
    r.open("files_explore")
    assert.is_table(captured)
    local keys = captured.win and captured.win.input and captured.win.input.keys
    assert.is_table(keys)
    assert.equals("router_dive", keys["<C-l>"][1])
  end)

  it("dive re-opens files_explore_flat scoped to the item's dir + chipped", function()
    local r = fresh()
    r.ctx.nav = { scope = { "/root" }, mode = "recursive" }
    local opened
    local real_open = r.open
    r.open = function(id, c, s, o) opened = { id = id, c = c, o = o } end
    require("router.renderer")._dive("/root/src/main.lua", r)
    r.open = real_open

    assert.equals("files_explore_flat", opened.id)
    assert.same({ "/root/src" }, opened.c.nav.scope)
    assert.equals("flat", opened.c.nav.mode)
    -- v2: dive uses breadcrumb_label (overrides node title) instead of
    -- breadcrumb_chip (appends after title), to avoid repeating
    -- "Explore (flat)" between segments.
    assert.equals("src", opened.o.breadcrumb_label)
  end)
end)

describe("volt backend router_dive", function()
  it("treats router_dive as a nav action (handle-based key, not item action)", function()
    for k, _ in pairs(package.loaded) do
      if k == "router" or k:sub(1, 7) == "router." then package.loaded[k] = nil end
    end
    local backend = require("router.backend")
    local opts = {
      title = "Explore",
      source = "files",
      actions = {
        router_dive = function() end,
        yank = function() end,
      },
      win = { input = { keys = {
        ["<C-l>"] = { "router_dive" },
        ["<C-y>"] = { "yank", desc = "Yank path" },
      } } },
    }
    local out = backend._translate(opts)
    -- normal actions ARE mapped as item actions…
    assert.is_table(out.actions)
    local has_yank, has_dive_action = false, false
    for _, a in ipairs(out.actions) do
      if a.key == "<C-y>" then has_yank = true end
      if a.key == "<C-l>" then has_dive_action = true end
    end
    assert.is_true(has_yank)
    assert.is_false(has_dive_action)
    -- …router_dive is a handle-based nav key, not an item action.
    assert.is_function(out.keys and out.keys["<C-l>"])
  end)
end)
