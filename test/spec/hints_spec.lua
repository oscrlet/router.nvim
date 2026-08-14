local backend = require("router.backend")
require("router.config").setup({ hints = {
  placement = "left", mode = "compact", toggle_key = "<C-b>",
  cell_aspect = 2.53, icon_rows = 3,
} })

local out = backend._translate({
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
}, {}, {})

assert(type(out.hints) == "table", "volt translation must expose Router hint semantics")
assert(out.hints.mode == "compact" and out.hints.placement == "left")
assert(out.hints.icon_rows == 3 and out.hints.cell_aspect == 2.53)
assert(vim.deep_equal(out.hints.items, {
  { key = "<C-b>", label = "Hints", group = "VIEW", action = "toggle_labels" },
  { key = "<C-]>", label = "Actions", group = "ITEM" },
  { key = "<M-r>", label = "Reveal file", group = "ITEM" },
  { key = "<C-o>", label = "Back", group = "NAV" },
}), "hint order/content must be stable and capability-driven")

print("router hints contract: ok")
