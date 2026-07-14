-- Single entry-point for the router visual adapter.
--
--   require("router.theme").apply()
--
-- Pulls in:
--   * router.theme.base46 — derives SnacksPicker* highlight groups from
--     the active NvChad base46 palette + chadrc telescope style + the
--     user's lua/highlights/telescope.lua override (or any analogous
--     override table).
--   * router.theme.layout — registers a "router_block" snacks picker
--     layout preset (3 independent cards, no outer wrapping border;
--     adjacent card-bg differences form the only visible divider).
--
-- Pair with snacks.setup() like:
--
--   require("snacks").setup({
--     picker = vim.tbl_deep_extend("force",
--       { enabled = true },
--       require("router.theme").snacks_picker_opts()),
--   })
--
-- so the layout preset is wired in as the default picker layout.

local M = {}

M.base46 = require("router.theme.base46")
-- The layout preset is theme-agnostic and lives at the top level so it
-- can be used without NvChad/base46. router.theme re-exports it for
-- convenience and back-compat.
M.layout = require("router.layout")

-- Snacks picker opts to deep-merge into snacks.setup({ picker = ... })
function M.snacks_picker_opts()
  return M.layout.snacks_opts()
end

-- Apply highlights now and re-apply on every ColorScheme so base46 cache
-- reloads (theme switch / :NvChadUpdate) do not clobber the mapping.
-- Also installs the router_block layout preset and pins it as the
-- snacks default unless `opts.layout = false`.
-- Returns true on success, false when the palette is unavailable.
function M.apply(opts)
  opts = opts or {}
  if opts.layout ~= false then
    M.layout.install()
    -- Pin as default for newly opened pickers. Snacks.config.picker is
    -- the live user-config table (see snacks/init.lua __index/__newindex
    -- on Snacks.config); picker config is resolved lazily per pick via
    -- snacks.picker.config.get(), so post-setup mutation takes effect.
    if pcall(require, "snacks") and Snacks and Snacks.config then
      Snacks.config.picker = vim.tbl_deep_extend("force",
        Snacks.config.picker or {},
        { layout = { preset = "router_block" } })
    end
  end
  local ok = M.base46.apply(opts)
  if opts.autocmd ~= false then
    vim.api.nvim_create_autocmd("ColorScheme", {
      group    = vim.api.nvim_create_augroup("RouterTheme", { clear = true }),
      callback = function() M.base46.apply(opts) end,
    })
  end

  -- Preview accent rail wiring. snacks's preview module unconditionally
  -- rewrites the preview window's `winhighlight` each time a preview is
  -- shown (snacks.nvim/lua/snacks/picker/core/preview.lua:151), so a
  -- one-shot setting does not survive. We re-append our SignColumn
  -- mapping after that rewrite.
  --
  -- Trigger: `FileType snacks_picker_preview` is the natural choice,
  -- BUT snacks sets the FT inside an `eventignore = "all"` block
  -- (preview.lua:261, 279), so FileType may not fire on initial preview
  -- show and won't re-fire on subsequent items (same scratch buf, same
  -- FT). We additionally hook `BufWinEnter` filtered by FT so the rail
  -- gets re-applied every time snacks swaps the preview content. Both
  -- handlers go through the same idempotent updater, so duplicate
  -- triggering is harmless.
  --
  -- Installed only under premium chrome — classic preset keeps the
  -- original preview look (no rail).
  local preset = nil
  do
    local ok_cfg, cfg = pcall(require, "router.config")
    if ok_cfg and cfg and cfg.get and cfg.get().theme then
      preset = cfg.get().theme.preset
    end
  end
  if preset == "premium" and opts.autocmd ~= false then
    local grp = vim.api.nvim_create_augroup("RouterPreviewRail",
      { clear = true })
    local function apply_rail(win)
      if not win or win == -1 or not vim.api.nvim_win_is_valid(win) then
        return
      end
      local map = "SignColumn:SnacksPickerPreviewSignCol"
      local cur = ""
      pcall(function() cur = vim.wo[win].winhighlight or "" end)
      if cur:find(map, 1, true) then return end
      local new
      if cur:find("SignColumn:[^,]*", 1, false) then
        new = cur:gsub("SignColumn:[^,]*", map, 1)
      elseif cur == "" then
        new = map
      else
        new = cur .. "," .. map
      end
      pcall(function() vim.wo[win].winhighlight = new end)
    end
    vim.api.nvim_create_autocmd("FileType", {
      group   = grp,
      pattern = "snacks_picker_preview",
      callback = function(args) apply_rail(vim.fn.bufwinid(args.buf)) end,
    })
    -- Secondary trigger: snacks's WinResized/M:show path eventually
    -- routes through window enter events. BufWinEnter fires per
    -- preview swap because snacks reassigns the buffer into the
    -- preview window for each item.
    vim.api.nvim_create_autocmd("BufWinEnter", {
      group    = grp,
      callback = function(args)
        if vim.bo[args.buf].filetype ~= "snacks_picker_preview" then
          return
        end
        apply_rail(vim.fn.bufwinid(args.buf))
      end,
    })
  end

  return ok
end

return M
