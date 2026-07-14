-- Premium-mode picker chrome cleanup, extracted so it can apply
-- equally to router-driven pickers and to pickers opened elsewhere
-- (workspace.nvim's :TabFind / :TabGrep / direct Snacks.picker.*).
--
-- "Chrome" here means two snacks internals that leak through the
-- breadcrumb-via-chip-bar story:
--
--   1. The input window's `title_tpl` expands `{live}` to a live-mode
--      nerd icon even when `{title}` is empty. We want a truly empty
--      title row under premium so the chip bar above it stays solo.
--   2. The input window's statuscolumn prepends the search pattern
--      in `SnacksPickerInputSearch` before the prompt icon (for
--      pre-pattern sources like grep_word). Premium drops that to a
--      bare prompt icon so the chip bar is the sole pattern surface.
--
-- See renderer.lua's commit history for the inline ancestor.

local M = {}

local MARKER = "__router_chrome"

local function preset()
  local ok, cfg = pcall(function() return require("router.config").get() end)
  if not ok or type(cfg) ~= "table" then return nil end
  return cfg.theme and cfg.theme.preset or nil
end

-- Map a snacks `opts.source` string to a human-readable label used as
-- the leading "header" chip for non-router-routed pickers. Mirrors the
-- breadcrumb's role in router flows.
local SOURCE_LABELS = {
  files         = "Files",
  grep          = "Grep",
  grep_word     = "Grep Word",
  grep_buffers  = "Grep Buffers",
  buffers       = "Buffers",
  recent        = "Recent",
  oldfiles      = "Old files",
}

local function title_case(word)
  if not word or word == "" then return word end
  local lower = word:lower()
  return lower:sub(1, 1):upper() .. lower:sub(2)
end

local function humanize_source(name)
  if type(name) ~= "string" or name == "" then return nil end
  local mapped = SOURCE_LABELS[name]
  if mapped then return mapped end
  if name:sub(1, 4) == "lsp_" then
    local rest = name:sub(5)
    local parts = {}
    for w in rest:gmatch("[^_]+") do
      parts[#parts + 1] = title_case(w)
    end
    return "LSP " .. table.concat(parts, " ")
  end
  if name:sub(1, 4) == "git_" then
    local rest = name:sub(5)
    local parts = {}
    for w in rest:gmatch("[^_]+") do
      parts[#parts + 1] = title_case(w)
    end
    return "Git " .. table.concat(parts, " ")
  end
  local parts = {}
  for w in name:gmatch("[^_]+") do
    parts[#parts + 1] = title_case(w)
  end
  return table.concat(parts, " ")
end

--- Apply premium chrome cleanup to a snacks picker opts table.
--- Idempotent; mutates and returns `opts`. Under classic preset
--- (or when `opts.force_chrome == false`) this is a no-op.
---@param opts table|nil
---@return table|nil
function M.apply(opts)
  if type(opts) ~= "table" then return opts end
  -- Perf knob: inject picker_show_delay before any preset / force_chrome
  -- early-outs. This is independent of color preset (perf, not theme)
  -- and runs for every opts table that flows through Snacks.picker.pick.
  -- The `nil` guard preserves explicit caller overrides.
  do
    local ok_cfg, cfg = pcall(function() return require("router.config").get() end)
    if ok_cfg and type(cfg) == "table"
      and opts.show_delay == nil
      and cfg.picker_show_delay ~= nil
    then
      opts.show_delay = cfg.picker_show_delay
    end
  end
  if opts.force_chrome == false then return opts end
  if opts[MARKER] then return opts end
  if preset() ~= "premium" then return opts end

  opts[MARKER] = true

  -- Title clear. If a caller already pinned a non-empty title and did
  -- NOT pass force_chrome = false, we still clear it: the chip bar
  -- carries location info under premium. Callers who want their title
  -- preserved must opt out via force_chrome = false (renderer does
  -- this for nodes carrying force_title).
  opts.title = ""

  local prev_on_show = opts.on_show
  opts.on_show = function(picker)
    if prev_on_show then pcall(prev_on_show, picker) end
    pcall(function()
      local input = picker and picker.input
      if not input or not input.win then return end
      input.win.opts = input.win.opts or {}
      input.win.opts.title = ""
      input.win.meta = input.win.meta or {}
      input.win.meta.title_tpl = ""
      if type(picker.update_titles) == "function" then
        pcall(picker.update_titles, picker)
      end
      -- update_titles short-circuits via deep_equal when both the
      -- cached opts.title and the new empty title match, so a stale
      -- toggle title from snacks's initial update_titles (called
      -- before on_show) can stick around. Force-clear via the win
      -- config to break the deep_equal cache.
      if input.win.win
        and vim.api.nvim_win_is_valid(input.win.win)
      then
        pcall(vim.api.nvim_win_set_config, input.win.win, {
          title = "",
        })
        input.win.opts.title = ""
      end
    end)
    pcall(function()
      local input = picker and picker.input
      if not input then return end
      -- Idempotency: cache the original (snacks-prototype)
      -- statuscolumn ONCE so repeat on_show fires don't keep
      -- re-wrapping our own closure into deeper layers.
      if input._router_statuscolumn_orig == nil then
        input._router_statuscolumn_orig = input.statuscolumn or false
      end
      input.statuscolumn = function(self)
        local prompt = (self.picker and self.picker.opts
          and self.picker.opts.prompt) or " "
        return ("%%#SnacksPickerPrompt#%s%%*"):format(prompt)
      end
      if type(input.update) == "function" then
        pcall(input.update, input)
      end
    end)
  end

  local prev_on_close = opts.on_close
  opts.on_close = function(picker)
    if prev_on_close then pcall(prev_on_close, picker) end
    pcall(function()
      local input = picker and picker.input
      if not input then return end
      local orig = input._router_statuscolumn_orig
      if orig == false then
        input.statuscolumn = nil
      elseif orig ~= nil then
        input.statuscolumn = orig
      end
      input._router_statuscolumn_orig = nil
    end)
  end

  -- Chip-bar default wiring for non-router-routed pickers
  -- (workspace.nvim's :TabFind / :TabGrep, direct Snacks.picker.* calls).
  -- Skipped when:
  --   * the renderer routed this opts (marks `_router_routed`) — the
  --     renderer already wires a richer chip list with breadcrumb +
  --     node.footer chunks;
  --   * cfg.chips.position is not "top".
  --
  -- The default chip set is: a "header" chip mirroring the source name
  -- (humanized) using the same breadcrumb visual treatment, followed by
  -- a cwd chip. This keeps top-strip visual parity with router flows.
  do
    local ok_cfg, cfg = pcall(function() return require("router.config").get() end)
    if ok_cfg and type(cfg) == "table"
      and not opts._router_routed
      and (cfg.chips and cfg.chips.position or "top") == "top"
    then
      local chips = {}
      local human = humanize_source(opts.source)
      if human then
        local ok_f, footer = pcall(require, "router.footer")
        if ok_f then
          local crumb = footer.breadcrumb(human)
          if crumb then chips[#chips + 1] = crumb end
          local cwd_chip = footer.cwd()
          if cwd_chip then chips[#chips + 1] = cwd_chip end
        end
      else
        local ok_f, footer = pcall(require, "router.footer")
        if ok_f then
          local cwd_chip = footer.cwd()
          if cwd_chip then chips[#chips + 1] = cwd_chip end
        end
      end

      local chunks
      if #chips > 0 then
        local fcfg     = cfg.footer or {}
        local chipscfg = cfg.chips  or {}
        local style    = chipscfg.style    or fcfg.style    or "pill"
        local chip_sep = chipscfg.chip_sep or fcfg.chip_sep or "  "
        local ok_th, theme_footer = pcall(require, "router.theme.footer")
        if ok_th then
          chunks = theme_footer.render(chips, style, chip_sep)
        end
      end

      if chunks ~= nil then
        local prev_on_show2 = opts.on_show
        opts.on_show = function(picker)
          if prev_on_show2 then pcall(prev_on_show2, picker) end
          pcall(function()
            require("router.chips_win").open(picker, chunks)
          end)
        end

        local prev_on_close2 = opts.on_close
        opts.on_close = function(picker)
          if prev_on_close2 then pcall(prev_on_close2, picker) end
          pcall(function()
            require("router.chips_win").close(picker)
          end)
        end
      end
    end
  end

  return opts
end

-- Exposed for tests.
M._internal = { humanize_source = humanize_source }

--- Install a global wrapper on `Snacks.picker.pick` so every picker
--- — whether router-driven or opened directly — flows through
--- `M.apply` first. Idempotent; safe to call before snacks loads
--- (silent no-op until a later retry).
function M.install_global_hook()
  local Snacks = _G.Snacks
  if not Snacks or not Snacks.picker then return end
  if Snacks.picker._router_chrome_orig then return end
  local orig = Snacks.picker.pick
  if type(orig) ~= "function" then return end
  Snacks.picker._router_chrome_orig = orig
  Snacks.picker.pick = function(a, b, ...)
    -- snacks supports two call shapes:
    --   pick(opts)                — opts table first
    --   pick(source, opts)        — source string + opts table
    -- Either way, hunt down the opts table and apply chrome to it.
    if type(a) == "table" then
      pcall(M.apply, a)
    elseif type(a) == "string" then
      -- Snacks call shape `pick(source, opts)`: the source name lives
      -- in `a`, not in `b.source`, so propagate it into opts (when
      -- not already set) before chrome.apply runs — otherwise the
      -- default chip bar can't humanize the source.
      if type(b) ~= "table" then b = {} end
      if b.source == nil then b.source = a end
      pcall(M.apply, b)
      return orig(a, b, ...)
    end
    return orig(a, b, ...)
  end
end

--- Restore the original `Snacks.picker.pick`. Used by tests.
function M.uninstall_global_hook()
  local Snacks = _G.Snacks
  if not Snacks or not Snacks.picker then return end
  local orig = Snacks.picker._router_chrome_orig
  if not orig then return end
  Snacks.picker.pick = orig
  Snacks.picker._router_chrome_orig = nil
end

return M
