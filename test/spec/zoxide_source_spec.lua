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
  r.setup({ entry_command = "RouterCatalogSpec", entry_keymap = nil })
  require("router.subtrees").register_all()
  return r, require("router.tree")
end

describe("utility_zoxide", function()
  it("uses the snacks zoxide source (file-format rendering)", function()
    local _, tree = fresh()
    assert.equals("zoxide", tree.get("utility_zoxide").source)
  end)

  it("on_confirm tcd's to the chosen dir (item.file)", function()
    local _, tree = fresh()
    local node = tree.get("utility_zoxide")
    local sched = vim.schedule
    vim.schedule = function(fn) fn() end
    local got
    local real_tcd = vim.cmd.tcd
    vim.cmd.tcd = function(o) got = o end

    node.on_confirm({ file = "/home/me/proj" })

    vim.cmd.tcd = real_tcd
    vim.schedule = sched
    assert.same({ args = { "/home/me/proj" } }, got)
  end)

  it("preview overrides the boolean item.dir with the real path for dir_peek", function()
    local _, tree = fresh()
    local node = tree.get("utility_zoxide")
    assert.equals("function", type(node.preview))

    local captured
    local preview_mod = require("router.preview")
    local real = preview_mod.dir_peek
    preview_mod.dir_peek = function(ctx) captured = ctx end

    -- snacks files_zoxide item shape: file = path, dir = true (boolean flag).
    local ctx = { item = { file = "/home/me/proj", text = "/home/me/proj", dir = true },
                  preview = {} }
    node.preview(ctx)

    preview_mod.dir_peek = real
    assert.equals("/home/me/proj", captured.item.dir)
  end)
end)
