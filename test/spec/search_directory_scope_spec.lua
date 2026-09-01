local function fresh()
  for name in pairs(package.loaded) do
    if name == "router" or name:sub(1, 7) == "router." then
      package.loaded[name] = nil
    end
  end

  local received
  local router = require "router"
  router.setup({
    backend = {
      name = "scope-capture",
      pick = function(opts) received = opts end,
    },
    entry_command = "",
    entry_keymap = "",
    explore_command = "",
    theme = { preset = "classic" },
  })
  require("router.subtrees").register_all()
  return router, function() return received end
end

describe("search directory scope", function()
  for _, node_id in ipairs({ "search_grep", "search_find" }) do
    it(node_id .. " lets an invocation cwd define the single scope", function()
      local router, received = fresh()
      router.open(node_id, nil, nil, {
        picker_opts = { cwd = "/repo/lua/mappings" },
      })

      local opts = assert(received())
      assert.equals("/repo/lua/mappings", opts.cwd)
      assert.is_nil(opts.dirs)
      assert.equals("/repo/lua/mappings", opts.source_root)
    end)

    it(node_id .. " preserves an explicit Router context scope", function()
      local router, received = fresh()
      router.ctx.search = {
        scope = "pick_dir",
        dirs = { "/repo/lua/router" },
      }
      router.open(node_id)

      local opts = assert(received())
      assert.same({ "/repo/lua/router" }, opts.dirs)
      assert.equals("/repo/lua/router", opts.source_root)
    end)
  end

  it("search_grep preserves an exact cross-directory file scope", function()
    local router, received = fresh()
    router.ctx.search = {
      scope = "pick_files",
      files = {
        "/repo/lua/router/init.lua",
        "/repo/tests/router_spec.lua",
      },
    }
    router.open("search_grep")

    local opts = assert(received())
    assert.same({
      "/repo/lua/router/init.lua",
      "/repo/tests/router_spec.lua",
    }, opts.files)
    assert.is_nil(opts.dirs)
  end)

  it("adapts exact files to Snacks path arguments only at dispatch", function()
    for name in pairs(package.loaded) do
      if name == "router" or name:sub(1, 7) == "router." then
        package.loaded[name] = nil
      end
    end
    local saved_snacks = _G.Snacks
    local received
    _G.Snacks = { picker = {
      pick = function(opts) received = opts end,
    } }

    local router = require "router"
    router.setup({
      backend = "snacks",
      entry_command = "",
      entry_keymap = "",
      explore_command = "",
      theme = { preset = "classic" },
    })
    require("router.subtrees").register_all()
    router.ctx.search = {
      scope = "pick_files",
      files = { "/repo/a/one.lua", "/repo/b/two.lua" },
    }
    local ok, err = pcall(router.open, "search_grep")
    _G.Snacks = saved_snacks

    assert.is_true(ok, err)
    assert.same({ "/repo/a/one.lua", "/repo/b/two.lua" }, received.files)
    assert.same(received.files, received.dirs)
  end)
end)
