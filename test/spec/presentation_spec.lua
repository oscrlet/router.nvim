local function fresh(opts)
  for name in pairs(package.loaded) do
    if name == "router" or name:sub(1, 7) == "router." then
      package.loaded[name] = nil
    end
  end
  _G.Snacks = nil

  local received = {}
  local router = require("router")
  router.setup(vim.tbl_deep_extend("force", {
    backend = {
      name = "presentation-test",
      pick = function(pick_opts) received[#received + 1] = pick_opts end,
      apply_narrow = function() return true end,
    },
    entry_command = "",
    entry_keymap = "",
    explore_command = "",
    theme = { preset = "classic" },
  }, opts or {}))
  return router, received
end

local DEFAULT_PRESENTATION = {
  form = "overlay",
  preview = { available = true, visible = true },
  allocation = "balanced",
  list_render = "normal",
  list_density = "comfortable",
  focus = "list",
}

describe("router preview presentation state", function()
  it("reduces presentation actions centrally for dual and single layouts", function()
    local presentation = require("router.presentation")

    local dual = presentation.reduce(DEFAULT_PRESENTATION,
      "toggle_preview", { mode = "dual", dual = true, focusable = true })
    assert.is_false(dual.preview.visible)
    assert.equals("list", dual.focus)
    dual = presentation.reduce(dual,
      "toggle_preview", { mode = "dual", dual = true, focusable = true })
    assert.is_true(dual.preview.visible)
    assert.equals("list", dual.focus)

    local single = presentation.reduce(DEFAULT_PRESENTATION,
      "toggle_preview", { mode = "single", dual = false, focusable = true })
    assert.is_true(single.preview.visible)
    assert.equals("preview", single.focus)
    single = presentation.reduce(single,
      "toggle_preview", { mode = "single", dual = false, focusable = true })
    assert.is_false(single.preview.visible)
    assert.equals("list", single.focus)

    local page = presentation.reduce(DEFAULT_PRESENTATION,
      "toggle_focus", { mode = "fullscreen", dual = false, focusable = true })
    assert.is_true(page.preview.visible)
    assert.equals("preview", page.focus)
    page = presentation.reduce(page,
      "toggle_focus", { mode = "fullscreen", dual = false, focusable = true })
    assert.is_true(page.preview.visible)
    assert.equals("list", page.focus)

    local fixed = presentation.reduce(DEFAULT_PRESENTATION,
      "toggle_focus", { mode = "dual", dual = true, focusable = false })
    assert.same(DEFAULT_PRESENTATION, fixed)

    local allocation = DEFAULT_PRESENTATION
    for index, expected in ipairs({ "preview", "list", "balanced" }) do
      allocation = presentation.reduce(allocation,
        "cycle_allocation", { mode = "dual", dual = true, focusable = true })
      assert.equals(expected, allocation.allocation)
      assert.equals(index == 1 and "compact" or "normal",
        allocation.list_render)
    end
    local narrow = presentation.reduce(DEFAULT_PRESENTATION,
      "cycle_allocation", { mode = "single", dual = false, focusable = true })
    assert.same(DEFAULT_PRESENTATION, narrow)
    local explicit_narrow = presentation.reduce(DEFAULT_PRESENTATION,
      "cycle_allocation", { mode = "dual", dual = false, focusable = true })
    assert.same(DEFAULT_PRESENTATION, explicit_narrow)
  end)

  it("passes a complete default state to the backend and public stack snapshot", function()
    local router, received = fresh()
    router.register_node("files", { title = "Files", source = "files" })

    router.open("files")

    assert.same(DEFAULT_PRESENTATION, received[1].presentation)
    assert.same({
      toggle_preview = "<C-p>",
      cycle_allocation = "<C-e>",
      toggle_focus = "<C-n>",
    }, received[1].presentation_keys)
    local frames = router.stack_snapshot()
    assert.same(DEFAULT_PRESENTATION, frames[1].picker_snapshot.presentation)
    assert.same(DEFAULT_PRESENTATION, router.current_presentation())

    frames[1].picker_snapshot.presentation.focus = "preview"
    assert.equals("list", router.stack_snapshot()[1].picker_snapshot.presentation.focus)
  end)

  it("treats drawer as a restorable Router presentation form", function()
    local router, received = fresh()
    router.register_node("tools", { title = "Tools", source = "files" })

    router.open("tools", nil, nil, {
      presentation = { form = "drawer" },
    })

    assert.equals("drawer", received[1].presentation.form)
    assert.equals("drawer", router.current_presentation().form)
    assert.equals("drawer",
      router.stack_snapshot()[1].picker_snapshot.presentation.form)
  end)

  it("lets each Router view choose comfortable or compact target density", function()
    local router, received = fresh()
    router.register_node("tools", {
      title = "Tools",
      items = { { text = "Explorer" }, { text = "Git Status" } },
      presentation = { list_density = "comfortable" },
    })
    router.register_node("tree", {
      title = "Tree",
      source = "files",
      presentation = { list_density = "compact" },
    })

    router.open("tools")
    assert.equals("comfortable", received[1].presentation.list_density)
    router.open("tree")
    assert.equals("compact", received[2].presentation.list_density)
  end)

  it("resolves config < node < open override without changing source or actions", function()
    local router, received = fresh({
      presentation = {
        preview = { available = true, visible = false },
      allocation = "list",
      list_render = "normal",
      list_density = "comfortable",
      focus = "list",
      },
    })
    local action = { key = "x", desc = "Keep action", run = function() end }
    router.register_node("layered", {
      title = "Layered",
      source = "files",
      actions = { action },
      presentation = {
        preview = { visible = true },
        allocation = "preview",
        list_render = "compact",
        list_density = "compact",
        focus = "preview",
      },
    })

    router.open("layered", nil, nil, {
      presentation = { list_render = "compact", list_density = "comfortable" },
    })

    assert.same({
      form = "overlay",
      preview = { available = true, visible = true },
      allocation = "preview",
      list_render = "compact",
      list_density = "comfortable",
      focus = "preview",
    }, received[1].presentation)
    assert.equals("files", received[1].source)
    assert.is_function(received[1].actions.router_node_action_1)
    assert.equals(action, router._internal.tree.get("layered").actions[1])
  end)

  it("keeps runtime presentation in picker snapshots and restores it on Back", function()
    local router, received = fresh()
    router.register_node("alpha", { title = "Alpha", source = "files" })
    router.register_node("beta", { title = "Beta", source = "files" })
    router.open("alpha")

    local runtime = {
      form = "drawer",
      preview = { available = true, visible = true },
      allocation = "preview",
      list_render = "compact",
      list_density = "comfortable",
      focus = "preview",
    }
    router.update_picker_snapshot({ prompt = "alpha query", presentation = runtime })
    router.update_picker_snapshot({ prompt = "alpha query 2", cursor = 4 })

    assert.same(runtime,
      router.stack_snapshot()[1].picker_snapshot.presentation)

    router.open("beta")
    router.go_back()

    assert.same(runtime, received[#received].presentation)
    assert.equals("", received[#received].pattern)
    assert.equals("alpha", router.current())
  end)

  it("inherits presentation into a narrow frame without sharing parent state", function()
    local router, received = fresh()
    router.register_node("files", { title = "Files", source = "files" })
    router.open("files")
    local runtime = {
      form = "drawer",
      preview = { available = true, visible = true },
      allocation = "preview",
      list_render = "compact",
      list_density = "comfortable",
      focus = "preview",
    }
    router.update_presentation(runtime)

    router.navigate({
      kind = "narrow", from_id = "files", query = "init",
      subset = { { file = "/tmp/init.lua" } },
    })

    local frames = router.stack_snapshot()
    assert.equals(2, #frames)
    assert.same(runtime, frames[1].picker_snapshot.presentation)
    assert.same(runtime, frames[2].picker_snapshot.presentation)

    router.update_presentation({ preview = { visible = false }, focus = "list" })
    frames = router.stack_snapshot()
    assert.is_true(frames[1].picker_snapshot.presentation.preview.visible,
      "child presentation update must not mutate its parent frame")
    assert.is_false(frames[2].picker_snapshot.presentation.preview.visible)

    router.go_back()
    assert.equals("files", router.current())
    assert.same(runtime, router.current_presentation())
    assert.same(runtime, received[#received].presentation)
  end)

  it("rejects unknown presentation values at config, node, override, and snapshot boundaries", function()
    assert.has_error(function()
      fresh({ presentation = { allocation = "wide" } })
    end, "router presentation.allocation: expected list|balanced|preview, got wide")

    local router = fresh()
    router.register_node("bad-node", {
      title = "Bad node",
      source = "files",
      presentation = { focus = "input" },
    })
    assert.has_error(function() router.open("bad-node") end,
      "router presentation.focus: expected list|preview, got input")

    router.register_node("valid", { title = "Valid", source = "files" })
    assert.has_error(function()
      router.open("valid", nil, nil,
        { presentation = { preview = { visible = "yes" } } })
    end, "router presentation.preview.visible: expected boolean, got string")
    assert.has_error(function()
      router.open("valid", nil,
        { presentation = { future_mode = true } })
    end, "router presentation.future_mode: unknown field")
  end)

  it("marks preview unavailable from the resolved node capability", function()
    local router, received = fresh()
    router.register_node("plain", {
      title = "Plain items",
      items = { { text = "one" } },
      presentation = {
        allocation = "preview",
        list_render = "compact",
        focus = "preview",
      },
    })

    router.open("plain")

    assert.same({
      form = "overlay",
      preview = { available = false, visible = false },
      allocation = "preview",
      list_render = "compact",
      list_density = "comfortable",
      focus = "list",
    }, received[1].presentation)
    assert.same(received[1].presentation,
      router.stack_snapshot()[1].picker_snapshot.presentation)
  end)

  it("projects state at the Volt adapter and accepts runtime state callbacks", function()
    local router, received = fresh()
    router.register_node("files", { title = "Files", source = "files" })
    router.open("files")

    local translated = require("router.backend")._translate(received[1])
    assert.same({
      form = "overlay",
      preview_available = true,
      preview_visible = true,
      allocation = "balanced",
      list_render = "full",
      list_density = "comfortable",
      focus = "list",
    }, translated.presentation)
    assert.same(translated.presentation, translated.snapshot.presentation)
    assert.same(received[1].presentation_keys, translated.presentation_keys)

    translated.on_presentation_change({
      preview_available = true,
      preview_visible = true,
      allocation = "preview",
      list_render = "compact",
      list_density = "comfortable",
      focus = "preview",
    })
    assert.same({
      form = "overlay",
      preview = { available = true, visible = true },
      allocation = "preview",
      list_render = "compact",
      list_density = "comfortable",
      focus = "preview",
    }, router.stack_snapshot()[1].picker_snapshot.presentation)

    local committed = router.stack_snapshot()[1].picker_snapshot.presentation
    local rejected, err = translated.on_presentation_change({
      preview_available = true,
      preview_visible = "yes",
      allocation = "balanced",
      list_render = "full",
      focus = "list",
    })
    assert.is_nil(rejected)
    assert.matches("backend_state.preview_visible", err, 1, true)
    assert.same(committed,
      router.stack_snapshot()[1].picker_snapshot.presentation)

    router.open("files")
    router.go_back()
    assert.equals("compact", received[#received].presentation.list_render)
    assert.equals("preview", received[#received].presentation.allocation)
  end)

  it("derives dynamic P/E/N hints from normalized presentation", function()
    local router, received = fresh({ hints = { placement = "left" } })
    router.register_node("files", { title = "Files", source = "files" })
    router.open("files")

    local visible = require("router.backend")._translate(received[1]).hints.items
    local by_action = {}
    for _, hint in ipairs(visible) do
      if hint.action then by_action[hint.action] = hint end
    end
    assert.same({ key = "<C-p>", suffix = "P", label = "Preview off", group = "VIEW",
      action = "toggle_preview" }, by_action.toggle_preview)
    assert.same({ key = "<C-e>", suffix = "E", label = "Size", group = "VIEW",
      action = "cycle_allocation" }, by_action.cycle_allocation)
    assert.same({ key = "<C-n>", suffix = "N", label = "Inspect", group = "VIEW",
      action = "toggle_focus" }, by_action.toggle_focus)

    received[1].presentation.preview.visible = false
    local hidden = require("router.backend")._translate(received[1]).hints.items
    by_action = {}
    for _, hint in ipairs(hidden) do
      if hint.action then by_action[hint.action] = hint end
    end
    assert.equals("Preview on", by_action.toggle_preview.label)
    assert.is_nil(by_action.cycle_allocation)
    assert.is_nil(by_action.toggle_focus)
  end)

  it("owns backend presentation actions and returns refreshed state and hints", function()
    local router, received = fresh({ hints = { placement = "left" } })
    router.register_node("files", { title = "Files", source = "files" })
    router.open("files")

    local translated = require("router.backend")._translate(received[1])
    assert.is_function(translated.on_presentation_action)

    local result = translated.on_presentation_action("toggle_preview", {
      mode = "single", dual = false, focusable = true,
    })
    assert.is_true(result.presentation.preview_visible)
    assert.equals("preview", result.presentation.focus)
    local actions = {}
    for _, hint in ipairs(result.hints.items) do
      if hint.action then actions[hint.action] = hint end
    end
    assert.is_not_nil(actions.toggle_preview)
    assert.equals("Preview off", actions.toggle_preview.label)
    assert.is_nil(actions.cycle_allocation)
    assert.is_not_nil(actions.toggle_focus)
    assert.equals("List", actions.toggle_focus.label)

    local contextual = translated.on_presentation_context({
      mode = "single", dual = false, focusable = true,
    })
    actions = {}
    for _, hint in ipairs(contextual.hints.items) do
      if hint.action then actions[hint.action] = hint end
    end
    assert.is_nil(actions.cycle_allocation)
    assert.is_not_nil(actions.toggle_focus)

    result = translated.on_presentation_action("toggle_preview", {
      mode = "single", dual = false, focusable = true,
    })
    assert.is_false(result.presentation.preview_visible)
    assert.equals("list", result.presentation.focus)
    actions = {}
    for _, hint in ipairs(result.hints.items) do
      if hint.action then actions[hint.action] = hint end
    end
    assert.is_not_nil(actions.toggle_preview)
    assert.is_nil(actions.cycle_allocation)
    assert.is_nil(actions.toggle_focus)
    assert.same({
      form = "overlay",
      preview = { available = true, visible = false },
      allocation = "balanced",
      list_render = "normal",
      list_density = "comfortable",
      focus = "list",
    }, router.stack_snapshot()[1].picker_snapshot.presentation)

    router.update_presentation({ preview = { visible = true }, focus = "list" })
    result = translated.on_presentation_context({
      mode = "single", dual = false, focusable = true,
    })
    actions = {}
    for _, hint in ipairs(result.hints.items) do
      if hint.action then actions[hint.action] = hint end
    end
    assert.equals("Preview", actions.toggle_preview.label)
  end)

  it("projects Router-owned allocation density through the action callback", function()
    local _, received = fresh({ hints = { placement = "left" } })
    local router = require("router")
    router.register_node("files", { title = "Files", source = "files" })
    router.open("files")

    local translated = require("router.backend")._translate(received[1])
    local result = translated.on_presentation_action("cycle_allocation", {
      mode = "dual", dual = true, focusable = true,
    })
    assert.equals("preview", result.presentation.allocation)
    assert.equals("compact", result.presentation.list_render)
  end)

  it("keeps presentation on replace navigation and active refresh", function()
    local router, received = fresh()
    router.register_node("alpha", { title = "Alpha", source = "files" })
    router.register_node("beta", {
      title = "Beta",
      source = "files",
      presentation = { allocation = "list", list_render = "compact" },
    })
    router.open("alpha")

    router.navigate({ kind = "replace", to_id = "beta" })
    assert.equals("list", received[#received].presentation.allocation)
    assert.equals("compact", received[#received].presentation.list_render)
    assert.same(received[#received].presentation,
      router.stack_snapshot()[1].picker_snapshot.presentation)

    router.update_presentation({ focus = "preview" })
    router.refresh_active()
    assert.equals("preview", received[#received].presentation.focus)
  end)
end)
