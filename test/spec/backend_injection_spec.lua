local function fresh()
  for name in pairs(package.loaded) do
    if name == "router" or name:sub(1, 7) == "router." then
      package.loaded[name] = nil
    end
  end
  _G.Snacks = nil
  return require("router")
end

describe("router picker backend injection", function()
  it("routes a public open through the backend object passed to setup", function()
    local received
    local router = fresh()
    router.setup({
      backend = {
        name = "test",
        pick = function(opts)
          received = opts
          return "test-handle"
        end,
      },
      entry_command = "",
      entry_keymap = "",
      explore_command = "",
      theme = { preset = "classic" },
    })
    router.register_node("test.injected", {
      title = "Injected backend",
      items = { { text = "visible item" } },
    })

    router.open("test.injected")

    assert.is_table(received)
    assert.equals("Injected backend", received.title)
    assert.is_function(received.finder)
    assert.equals("visible item", received.finder(received, {})[1].text)
  end)

  it("routes a registered backend name through the same public open", function()
    local called = false
    local router = fresh()
    router.register_backend("portable", {
      pick = function()
        called = true
      end,
    })
    router.setup({
      backend = "portable",
      entry_command = "",
      entry_keymap = "",
      explore_command = "",
      theme = { preset = "classic" },
    })
    router.register_node("test.registered", {
      title = "Registered backend",
      items = {},
    })

    router.open("test.registered")

    assert.is_true(called)
  end)

  it("restores a frame's temporary picker root when Back reopens it", function()
    local received = {}
    local router = fresh()
    router.setup({
      backend = {
        name = "test",
        pick = function(opts) received[#received + 1] = opts end,
      },
      entry_command = "",
      entry_keymap = "",
      explore_command = "",
      theme = { preset = "classic" },
    })
    router.register_node("test.alpha", {
      title = "Alpha",
      source = "files",
      picker_opts = { cwd = "/tmp/default-alpha" },
    })
    router.register_node("test.beta", {
      title = "Beta",
      source = "files",
      picker_opts = { cwd = "/tmp/beta" },
    })

    router.open("test.alpha", nil, nil, {
      picker_opts = { cwd = "/tmp/alpha-override" },
    })
    router.open("test.beta")
    router.go_back()

    local restored = received[#received]
    assert.equals("/tmp/alpha-override", restored.cwd)
    assert.equals("/tmp/alpha-override", restored.source_root)
    assert.equals("/tmp/alpha-override", router.current_source_root())
  end)

  it("fails fast when setup names an unregistered backend", function()
    local router = fresh()
    assert.has_error(function()
      router.setup({ backend = "missing-backend" })
    end, 'unknown router backend "missing-backend"; register it first')
  end)

  it("uses injected lifecycle capabilities without loading Volt", function()
    local calls = { alive = 0, abort = 0, narrow = 0, menu = 0 }
    local old_preload = package.preload["volt-picker"]
    package.preload["volt-picker"] = function()
      error("injected backend must not search for Volt")
    end
    local router = fresh()
    router.setup({
      backend = {
        pick = function() end,
        is_alive = function() calls.alive = calls.alive + 1; return true end,
        abort = function() calls.abort = calls.abort + 1; return true end,
        apply_narrow = function() calls.narrow = calls.narrow + 1; return true end,
        open_menu = function() calls.menu = calls.menu + 1; return 17 end,
      },
      entry_command = "", entry_keymap = "", explore_command = "",
      theme = { preset = "classic" },
    })
    router.register_node("test.lifecycle", { title = "Lifecycle", items = {} })
    router.navigate({ kind = "open", to_id = "test.lifecycle" })
    router.navigate({ kind = "narrow", from_id = "test.lifecycle", subset = {}, query = "q" })
    router.navigate({ kind = "menu", to_id = "test.lifecycle", items = {} })
    router.abort()

    assert.is_true(calls.alive > 0)
    assert.equals(1, calls.narrow)
    assert.equals(1, calls.menu)
    assert.equals(1, calls.abort)
    assert.is_nil(package.loaded["volt-picker"])
    package.preload["volt-picker"] = old_preload
  end)

  it("keeps the backend session as Router-owned lifecycle state", function()
    local session = { id = "session-a" }
    local seen_alive, seen_abort
    local router = fresh()
    router.setup({
      backend = {
        name = "owned",
        pick = function() return session end,
        is_alive = function(active)
          seen_alive = active
          return active == session
        end,
        abort = function(active)
          seen_abort = active
          return true
        end,
      },
      entry_command = "", entry_keymap = "", explore_command = "",
      theme = { preset = "classic" },
    })
    router.register_node("test.owned", { title = "Owned", items = {} })

    router.navigate({ kind = "open", to_id = "test.owned" })
    assert.equals(session, router.active_session())

    -- A follow-up open asks the backend about the exact session Router owns;
    -- it must not discover an unrelated module-global picker singleton.
    router.navigate({ kind = "open", to_id = "test.owned" })
    assert.equals(session, seen_alive)

    router.abort()
    assert.equals(session, seen_abort)
    assert.is_nil(router.active_session())
  end)

  it("degrades missing optional capabilities without changing the backend", function()
    local picks = 0
    local router = fresh()
    router.setup({
      backend = { pick = function() picks = picks + 1 end },
      entry_command = "", entry_keymap = "", explore_command = "",
      theme = { preset = "classic" },
    })
    router.register_node("test.minimal", { title = "Minimal", items = {} })

    router.navigate({ kind = "open", to_id = "test.minimal" })
    router.navigate({ kind = "narrow", from_id = "test.minimal", subset = {}, query = "q" })
    router.navigate({ kind = "menu", to_id = "test.minimal", items = {} })
    router.abort()

    assert.equals(1, picks)
    assert.equals(0, router.depth())
  end)
end)
