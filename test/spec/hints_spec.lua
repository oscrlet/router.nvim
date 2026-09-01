describe("router.hints presentation", function()
  local hints = require "router.hints"

  it("normalizes one reusable hidden/compact/expanded Rail contract", function()
    local model = hints.normalize({
      placement = "left",
      toggle_key = "<C-b>",
      component = {
        form = "rail",
        modifier = "CTRL",
        gap = 2,
        icon_rows = 3,
        cell_aspect = 2,
        body_padding = 1,
        divider = true,
        expand_direction = "left",
        min_body_width = 24,
      },
      items = {
        { key = "<C-b>", label = "Hints", emphasis = "focus" },
        { key = "<C-p>", label = "Preview" },
      },
    })

    assert.equals("rail", model.form)
    assert.equals("CTRL", model.modifier)
    assert.same({ "hidden", "compact", "expanded" }, model.states)
    assert.equals(2, model.gap)
    assert.equals(3, model.icon_rows)
    assert.equals(1, model.body_padding)
    assert.is_true(model.divider)
    assert.equals("left", model.expand_direction)
    assert.equals(24, model.min_body_width)
    assert.equals("B", model.items[1].suffix)
    assert.equals("P", model.items[2].suffix)
  end)

  it("keeps the compact key column fixed while labels extend left", function()
    local model = hints.normalize({
      component = { icon_rows = 3, cell_aspect = 2, body_padding = 1 },
      items = {
        { key = "<C-b>", label = "Hints" },
        { key = "<C-p>", label = "Preview" },
      },
    })
    local compact = hints.layout(model, "compact")
    local expanded = hints.layout(model, "expanded")

    assert.equals(6, compact.width)
    assert.equals(compact.key_col,
      expanded.key_col - (expanded.width - compact.width))
    assert.equals(compact.width, expanded.compact_width)
    assert.is_true(expanded.width > compact.width)
    assert.equals("expanded", hints.cycle("compact", model))
    assert.equals("hidden", hints.cycle("expanded", model))
  end)

  it("projects configurable component details through the backend seam", function()
    local config = require "router.config"
    local saved = vim.deepcopy(config.get())
    config.setup({
      hints = {
        placement = "left",
        toggle_key = "<C-b>",
        component = {
          modifier = "CMD",
          gap = 3,
          divider = false,
          expand_direction = "right",
        },
      },
    })
    local out = require("router.backend")._translate({
      title = "Files",
      items = {},
      actions = {},
    })
    assert.equals("rail", out.hints.form)
    assert.equals("CMD", out.hints.modifier)
    assert.equals(3, out.hints.gap)
    assert.is_false(out.hints.divider)
    assert.equals("right", out.hints.expand_direction)
    assert.equals("B", out.hints.items[1].suffix)
    config.values = saved
  end)

  it("keeps generated action hints ordered and capability driven", function()
    local config = require "router.config"
    local saved = vim.deepcopy(config.get())
    config.setup({
      hints = { placement = "left", toggle_key = "<C-b>" },
    })
    local out = require("router.backend")._translate({
      title = "Files",
      items = {},
      actions = {
        router_go_back = function() end,
        router_action_menu = function() end,
        reveal = { fn = function() end, desc = "Reveal file" },
      },
      win = { input = { keys = {
        ["<C-o>"] = { "router_go_back", mode = { "i", "n" } },
        ["<C-]>"] = { "router_action_menu", mode = { "i", "n" } },
        ["<M-r>"] = { "reveal", mode = { "i", "n" }, desc = "Reveal file" },
      } } },
    })
    local ordered = {}
    for _, item in ipairs(out.hints.items) do
      ordered[#ordered + 1] = { item.key, item.label, item.group }
    end
    assert.same({
      { "<C-b>", "Hints", "VIEW" },
      { "<C-]>", "Actions", "ITEM" },
      { "<M-r>", "Reveal file", "ITEM" },
      { "<C-o>", "Back", "NAV" },
    }, ordered)
    config.values = saved
  end)
end)
