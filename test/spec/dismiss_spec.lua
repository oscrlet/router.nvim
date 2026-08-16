local function fresh()
  for name in pairs(package.loaded) do
    if name == "router" or name:sub(1, 7) == "router." then
      package.loaded[name] = nil
    end
  end
  _G.Snacks = nil
  local received = {}
  local lifecycle = { aborts = 0 }
  local router = require("router")
  router.setup({
    backend = {
      name = "dismiss-test",
      pick = function(opts) received[#received + 1] = opts end,
      abort = function() lifecycle.aborts = lifecycle.aborts + 1 end,
    },
    entry_command = "",
    entry_keymap = "",
    explore_command = "",
    theme = { preset = "classic" },
  })
  return router, received, lifecycle
end

describe("router unified Dismiss ladder", function()
  it("leaves Preview focus before consuming query or navigation", function()
    local router = fresh()
    router.register_node("files", { title = "Files", source = "files" })
    router.open("files")
    router.update_presentation({ focus = "preview" })

    local effect = router.dismiss({
      query = "needle",
      snapshot = { prompt = "needle", cursor_idx = 3 },
    })

    assert.equals("presentation", effect.kind)
    assert.equals("list", effect.presentation.focus)
    assert.equals("files", router.current())
    assert.equals(1, router.depth())
    assert.equals("needle", router.stack_snapshot()[1].picker_snapshot.prompt)
  end)

  it("clears a non-empty query without changing node or selection", function()
    local router = fresh()
    router.register_node("files", { title = "Files", source = "files" })
    router.open("files")

    local effect = router.dismiss({
      query = "needle",
      snapshot = {
        prompt = "needle",
        pattern = "needle",
        query = { pattern = "needle" },
        cursor_idx = 3,
        top = 2,
        state = { cursor = 3, top = 2, selected = 3, marks = { { text = "kept" } } },
      },
    })

    assert.equals("clear_query", effect.kind)
    assert.equals("", effect.query)
    assert.equals("files", router.current())
    assert.equals(1, router.depth())
    local snapshot = router.stack_snapshot()[1].picker_snapshot
    assert.equals("", snapshot.prompt)
    assert.equals("", snapshot.pattern)
    assert.equals("", snapshot.query.pattern)
    assert.equals(3, snapshot.cursor_idx)
    assert.equals(3, snapshot.state.selected)
    assert.equals("kept", snapshot.state.marks[1].text)
  end)

  it("backs to the parent frame after local presentation and query are clear", function()
    local router = fresh()
    router.register_node("alpha", { title = "Alpha", source = "files" })
    router.register_node("beta", { title = "Beta", source = "files" })
    router.open("alpha")
    router.update_picker_snapshot({ prompt = "parent", cursor_idx = 4 })
    router.open("beta")

    local effect = router.dismiss({ query = "", snapshot = { prompt = "", cursor_idx = 2 } })

    assert.equals("back", effect.kind)
    assert.equals("alpha", router.current())
    assert.equals(1, router.depth())
    local restored = router.stack_snapshot()[1].picker_snapshot
    assert.equals(4, restored.cursor_idx)
    assert.equals("", restored.prompt)
  end)

  it("closes the root session and restores its caller", function()
    local router, _, lifecycle = fresh()
    router.register_node("root", { title = "Root", source = "files" })
    local caller = vim.api.nvim_get_current_win()
    router.open("root")

    local effect = router.dismiss({ query = "", snapshot = { prompt = "" } })

    assert.equals("close", effect.kind)
    assert.equals(1, lifecycle.aborts)
    assert.equals(0, router.depth())
    assert.is_nil(router.current())
    assert.is_nil(router._origin_win)
    assert.equals(caller, vim.api.nvim_get_current_win())
  end)

  it("projects Router's Dismiss result through the Volt adapter callback", function()
    local router = fresh()
    router.register_node("files", { title = "Files", source = "files" })
    router.open("files")
    router.update_presentation({ focus = "preview" })
    local translated = require("router.backend")._translate({
      source = "files",
      title = "Files",
      presentation = router.current_presentation(),
    })

    assert.is_function(translated.on_dismiss)
    local effect = translated.on_dismiss({
      query = "needle",
      snapshot = { prompt = "needle", cursor_idx = 2 },
    })

    assert.equals("presentation", effect.kind)
    assert.equals("list", effect.presentation.focus)
    assert.is_true(effect.presentation.preview_visible)
    assert.equals("needle", router.stack_snapshot()[1].picker_snapshot.prompt)
  end)

  it("peels presentation, query, child frame, then root in order", function()
    local router, _, lifecycle = fresh()
    router.register_node("parent", { title = "Parent", source = "files" })
    router.register_node("child", { title = "Child", source = "files" })
    router.open("parent")
    router.update_picker_snapshot({ prompt = "", cursor_idx = 4 })
    router.open("child")
    router.update_presentation({ focus = "preview" })

    local first = router.dismiss({
      query = "needle",
      snapshot = { prompt = "needle", cursor_idx = 2 },
    })
    assert.equals("presentation", first.kind)
    assert.equals("child", router.current())
    assert.equals(2, router.depth())

    local second = router.dismiss({
      query = "needle",
      snapshot = { prompt = "needle", cursor_idx = 2 },
    })
    assert.equals("clear_query", second.kind)
    assert.equals("child", router.current())
    assert.equals(2, router.depth())

    local third = router.dismiss({ query = "", snapshot = { prompt = "", cursor_idx = 2 } })
    assert.equals("back", third.kind)
    assert.equals("parent", router.current())
    assert.equals(1, router.depth())
    assert.equals(4, router.stack_snapshot()[1].picker_snapshot.cursor_idx)

    local fourth = router.dismiss({ query = "", snapshot = { prompt = "", cursor_idx = 4 } })
    assert.equals("close", fourth.kind)
    assert.equals(1, lifecycle.aborts)
    assert.equals(0, router.depth())
    assert.is_nil(router.current())
  end)
end)
