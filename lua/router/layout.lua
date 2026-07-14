-- Snacks picker layout preset: three independent cards
-- (input / list / preview) with no outer wrapping box. Each card
-- draws a "single" border which the SnacksPicker[Win]Border highlight
-- groups can blank out (fg = bg) so the 1-cell padding stays visible
-- but the border characters do not. Adjacent cards then divide
-- naturally through their background-color difference.
--
-- This module is **standalone** — it has no NvChad / base46 dependency.
-- The colors come from whatever set up SnacksPicker* highlights you
-- ship (router.theme.base46 is one option; any other adapter that
-- defines SnacksPicker{Input,List,Preview}{,Border,Title} works).
--
-- Public API:
--   require("router.layout").preset      -- the layout table
--   require("router.layout").install()   -- inject into snacks layouts
--   require("router.layout").snacks_opts() -- merge into snacks.setup
--   require("router.layout").pin()       -- pin as default at runtime

local M = {}

-- The preset itself. Exported so host configs can drop it into
-- snacks.setup({ picker = { layouts = { router_block = preset } } }).
M.preset = {
  reverse = false,
  layout = {
    box = "vertical",
    backdrop = false,
    width = 0.85,
    min_width = 100,
    height = 0.85,
    border = "none",

    -- Prompt card on top — lighter background (SnacksPickerInput bg).
    {
      win = "input",
      height = 1,
      border = "single",
      title = " {title} {live} {flags} ",
      title_pos = "center",
    },

    -- Results + preview side-by-side, each its own card.
    {
      box = "horizontal",
      { win = "list", border = "single" },
      {
        win = "preview",
        title = " {preview} ",
        title_pos = "center",
        border = "single",
        width = 0.55,
      },
    },
  },
}

-- Inject the preset into snacks's layouts module under `router_block`.
-- Returns the preset table for composition.
function M.install()
  local ok, layouts = pcall(require, "snacks.picker.config.layouts")
  if ok and type(layouts) == "table" then
    layouts.router_block = M.preset
  end
  return M.preset
end

-- Convenience builder for snacks.setup({ picker = ... }) merge:
--   require("snacks").setup({ picker = vim.tbl_deep_extend("force",
--     { enabled = true }, require("router.layout").snacks_opts()) })
function M.snacks_opts()
  return {
    layout = { preset = "router_block" },
    layouts = { router_block = M.preset },
  }
end

-- Pin router_block as snacks's default picker layout at runtime.
-- Useful when snacks.setup has already run (e.g. from a separate
-- plugin spec) and we cannot inject the layout via setup opts.
-- Idempotent and safe to call before snacks loads (no-op).
function M.pin()
  M.install()
  if package.loaded.snacks and Snacks and Snacks.config then
    Snacks.config.picker = vim.tbl_deep_extend("force",
      Snacks.config.picker or {},
      { layout = { preset = "router_block" } })
    return true
  end
  return false
end

return M
