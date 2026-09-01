describe("files subtree Router transitions", function()
  local saved_router
  local saved_snacks

  before_each(function()
    package.loaded["router.tree.files"] = nil
    saved_router = package.loaded.router
    saved_snacks = _G.Snacks
  end)

  after_each(function()
    package.loaded["router.tree.files"] = nil
    package.loaded.router = saved_router
    _G.Snacks = saved_snacks
  end)

  it("routes Grep through search_grep with the exact marked files", function()
    local native_picker_opened = false
    _G.Snacks = {
      picker = setmetatable({}, {
        __index = function()
          return function() native_picker_opened = true end
        end,
      }),
    }

    local subtree = require "router.tree.files"
    local action
    for _, candidate in ipairs(subtree.nodes.files_find_files.actions) do
      if candidate.key == "<C-g>" then action = candidate end
    end
    assert.is_table(action)

    local ctx = {}
    action.run({
      { file = "/repo/lua/router/init.lua" },
      { file = "/repo/tests/router_spec.lua" },
    }, ctx)

    assert.equals("search_grep", action.after)
    assert.is_true(action.bulk)
    assert.same({
      scope = "pick_files",
      files = {
        "/repo/lua/router/init.lua",
        "/repo/tests/router_spec.lua",
      },
    }, ctx.search)

    local single_ctx = {}
    action.run({ file = "/repo/README.md" }, single_ctx)
    assert.same({
      scope = "pick_files",
      files = { "/repo/README.md" },
    }, single_ctx.search)
    assert.is_false(native_picker_opened)
  end)

  it("routes Find files in directory through search_find", function()
    local opened
    package.loaded.router = { open = function(node) opened = node end }
    _G.Snacks = {
      picker = setmetatable({}, {
        __index = function()
          return function() error "native picker must not open" end
        end,
      }),
    }

    local original_input = vim.ui.input
    local original_schedule = vim.schedule
    vim.schedule = function(callback) callback() end
    vim.ui.input = function(_, callback) callback "/repo/lua" end

    local ctx = {}
    local subtree = require "router.tree.files"
    local ok, err = pcall(subtree.nodes.files.on_confirm,
      { id = "find_in_dir" }, ctx)

    vim.ui.input = original_input
    vim.schedule = original_schedule
    assert.is_true(ok, err)
    assert.equals("search_find", opened)
    assert.same({ scope = "pick_dir", dirs = { "/repo/lua" } }, ctx.search)
  end)
end)
