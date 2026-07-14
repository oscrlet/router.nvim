-- Optional integration: derive SnacksPicker* highlight groups from a
-- NvChad base46 palette, mirroring the visuals of the bundled
-- base46 telescope integration so that switching from telescope to
-- snacks.picker keeps the same look (border style, prompt/result/preview
-- titles, selection, matching).
--
-- Inputs:
--   * palette  — table from `require("base46").get_theme_tb("base_30")`
--   * style    — chadrc.ui.telescope.style: "borderless" (default) or "bordered"
--   * override — extra groups to deep-merge on top (the user's existing
--                lua/highlights/telescope.lua overrides translated to
--                Snacks group names; nord_blue accent etc.)
--
-- The plugin does not auto-apply these. Call require("router.theme.base46")
-- .apply() from a colorscheme post-hook (or after base46.load_all_highlights())
-- to install the groups.

local M = {}

-- Telescope -> Snacks group equivalence table. Each Snacks group lists
-- the telescope group it should mirror, plus an optional explicit fallback
-- when telescope does not have a clean analog.
--
-- Frame:
--   SnacksPickerInput        ~ TelescopePromptNormal
--   SnacksPickerInputBorder  ~ TelescopePromptBorder
--   SnacksPickerInputTitle   ~ TelescopePromptTitle
--   SnacksPickerInputSearch  ~ TelescopePromptPrefix (the leading > char)
--   SnacksPickerPrompt       ~ TelescopePromptPrefix
--   SnacksPickerList         ~ TelescopeNormal / TelescopeResultsNormal
--   SnacksPickerListBorder   ~ TelescopeResultsBorder / TelescopeBorder
--   SnacksPickerListTitle    ~ TelescopeResultsTitle
--   SnacksPickerListCursorLine ~ TelescopeSelection (bg only on cursor row)
--   SnacksPickerSelected     ~ TelescopeSelection (the chosen-row fg)
--   SnacksPickerPreview      ~ TelescopePreviewNormal / TelescopeNormal
--   SnacksPickerPreviewBorder ~ TelescopePreviewBorder / TelescopeBorder
--   SnacksPickerPreviewTitle ~ TelescopePreviewTitle
--   SnacksPickerMatch        ~ TelescopeMatching

local function deep_merge(into, from)
  for k, v in pairs(from or {}) do
    if type(v) == "table" and type(into[k]) == "table" then
      into[k] = vim.tbl_deep_extend("force", into[k], v)
    else
      into[k] = v
    end
  end
  return into
end

-- Replicate the relevant subset of NvChad's base46 telescope integration
-- so we can derive SnacksPicker* groups from the same source-of-truth
-- without depending on telescope being loaded.
local function build_telescope(palette, style)
  local c = palette
  local hl = {
    TelescopePromptPrefix    = { fg = c.red,           bg = c.black2 },
    TelescopeNormal          = { bg = c.darker_black },
    TelescopePreviewTitle    = { fg = c.black,         bg = c.green },
    TelescopePromptTitle     = { fg = c.black,         bg = c.red },
    TelescopeSelection       = { bg = c.black2,        fg = c.white },
    TelescopeResultsDiffAdd    = { fg = c.green },
    TelescopeResultsDiffChange = { fg = c.yellow },
    TelescopeResultsDiffDelete = { fg = c.red },
    TelescopeMatching        = { bg = c.one_bg,        fg = c.blue },
  }
  local styles = {
    borderless = {
      TelescopeBorder       = { fg = c.darker_black, bg = c.darker_black },
      TelescopePromptBorder = { fg = c.black2,       bg = c.black2 },
      TelescopePromptNormal = { fg = c.white,        bg = c.black2 },
      TelescopeResultsTitle = { fg = c.darker_black, bg = c.darker_black },
      TelescopePromptPrefix = { fg = c.red,          bg = c.black2 },
    },
    bordered = {
      TelescopeBorder       = { fg = c.one_bg3 },
      TelescopePromptBorder = { fg = c.one_bg3 },
      TelescopeResultsTitle = { fg = c.black,         bg = c.green },
      TelescopePreviewTitle = { fg = c.black,         bg = c.blue },
      TelescopePromptPrefix = { fg = c.red,           bg = "none" },
      TelescopeNormal       = { bg = "none" },
      TelescopePromptNormal = { bg = "none" },
    },
  }
  return vim.tbl_deep_extend("force", hl, styles[style] or styles.borderless)
end

-- Map an effective Telescope* group table -> SnacksPicker* groups.
local function build_frame(tel)
  local function pick(name)
    return tel[name] and vim.deepcopy(tel[name]) or {}
  end
  -- Like pick(), but force fg = bg so a "single" border drawn around the
  -- card uses line-drawing chars whose foreground blends into the card
  -- background — invisible 1-cell padding instead of a visible frame.
  local function pick_solid(name)
    local v = pick(name)
    if v.bg then v.fg = v.bg end
    return v
  end
  return {
    -- Outer wrapping box (router_block layout disables this with
    -- border = "none", but third-party callers may still hit these
    -- groups through the un-prefixed SnacksPickerBorder fallback).
    -- Force fg = bg so border characters are invisible.
    SnacksPickerBorder           = pick_solid("TelescopeBorder"),
    SnacksPickerTitle            = pick("TelescopePromptTitle"),
    SnacksPickerBoxBorder        = pick_solid("TelescopeBorder"),
    SnacksPickerBoxTitle         = pick("TelescopePromptTitle"),

    SnacksPickerInput            = pick("TelescopePromptNormal"),
    SnacksPickerInputBorder      = pick_solid("TelescopePromptBorder"),
    SnacksPickerInputTitle       = pick("TelescopePromptTitle"),
    SnacksPickerInputSearch      = pick("TelescopePromptPrefix"),
    SnacksPickerPrompt           = pick("TelescopePromptPrefix"),

    -- Results card — same bg as TelescopeNormal. Border drawn but its
    -- fg/bg both equal the card bg, so the 1-cell padding looks solid;
    -- adjacent cards' bg differences are the only visible divider.
    SnacksPickerList             = pick("TelescopeNormal"),
    SnacksPickerListBorder       = pick_solid("TelescopeNormal"),
    SnacksPickerListTitle        = pick("TelescopeResultsTitle"),
    SnacksPickerListCursorLine   = { bg = pick("TelescopeSelection").bg },
    SnacksPickerSelected         = pick("TelescopeSelection"),

    -- Preview card overrides land in build_decoration so we have the
    -- palette in scope.
    SnacksPickerPreviewTitle     = pick("TelescopePreviewTitle"),
    SnacksPickerPreviewCursorLine= { bg = pick("TelescopeSelection").bg },

    SnacksPickerMatch            = pick("TelescopeMatching"),
    SnacksPickerSearch           = pick("TelescopeMatching"),
  }
end

-- Auxiliary semantic groups that telescope does not own. Kept palette-driven
-- with the same accent the legacy mapping used so the rest of the picker
-- (git/lsp/buffer/keymap/icon decorations) stays coherent.
local function build_decoration(c)
  return {
    SnacksPickerTotals           = { fg = c.light_grey },
    SnacksPickerToggle           = { fg = c.black,         bg = c.green },
    SnacksPickerSpinner          = { fg = c.yellow },
    SnacksPickerLabel            = { fg = c.cyan },
    SnacksPickerComment          = { fg = c.light_grey,    italic = true },
    SnacksPickerDelim            = { fg = c.grey_fg },
    SnacksPickerDimmed           = { fg = c.grey_fg },
    SnacksPickerBold             = { fg = c.white,         bold = true },
    SnacksPickerItalic           = { italic = true },
    SnacksPickerSpecial          = { fg = c.purple },
    SnacksPickerDesc             = { fg = c.light_grey },
    SnacksPickerCode             = { fg = c.cyan },
    SnacksPickerCmd              = { fg = c.green },
    SnacksPickerRegister         = { fg = c.yellow },
    SnacksPickerTime             = { fg = c.light_grey },
    SnacksPickerIdx              = { fg = c.yellow },
    SnacksPickerRow              = { fg = c.yellow },
    SnacksPickerCol              = { fg = c.orange },
    SnacksPickerTree             = { fg = c.grey_fg },
    SnacksPickerRule             = { fg = c.one_bg3 },
    SnacksPickerBox              = { fg = c.one_bg3 },
    SnacksPickerPickWin          = { fg = c.black,         bg = c.green },
    SnacksPickerUnselected       = { fg = c.light_grey },

    -- Preview card sits on palette.one_bg — two shades above the list
    -- (palette.darker_black) so the right column reads as a distinct
    -- "surface" tier. The bg delta is the right-column divider; no
    -- separator chars needed.
    SnacksPickerPreview          = { bg = c.one_bg },
    SnacksPickerPreviewBorder    = { fg = c.one_bg, bg = c.one_bg },
    -- 1-column accent rail along the preview window's signcolumn.
    -- Host config must set `signcolumn = "yes:1"` on the preview win
    -- (Task B) for the rail to render. fg is the rail color; bg matches
    -- the preview body so the cell blends except for the glyph column.
    SnacksPickerPreviewSignCol   = { fg = c.nord_blue or c.cyan, bg = c.one_bg },

    SnacksPickerFile             = { fg = c.white },
    SnacksPickerDirectory        = { fg = c.blue },
    SnacksPickerDir              = { fg = c.light_grey },
    SnacksPickerPathHidden       = { fg = c.grey_fg },
    SnacksPickerPathIgnored      = { fg = c.grey_fg,       italic = true },
    SnacksPickerLink             = { fg = c.cyan },
    SnacksPickerLinkBroken       = { fg = c.red },
    SnacksPickerFileType         = { fg = c.light_grey },

    SnacksPickerGit              = { fg = c.orange },
    SnacksPickerGitMsg           = { fg = c.white },
    SnacksPickerGitType          = { fg = c.green },
    SnacksPickerGitScope         = { fg = c.yellow },
    SnacksPickerGitBreaking      = { fg = c.red,           bold = true },
    SnacksPickerGitDate          = { fg = c.light_grey },
    SnacksPickerGitAuthor        = { fg = c.light_grey,    italic = true },
    SnacksPickerGitCommit        = { fg = c.purple },
    SnacksPickerGitBranch        = { fg = c.cyan },
    SnacksPickerGitBranchCurrent = { fg = c.green,         bold = true },
    SnacksPickerGitDetached      = { fg = c.orange },
    SnacksPickerGitIssue         = { fg = c.purple },
    SnacksPickerGitStatus        = { fg = c.yellow },
    SnacksPickerGitStatusAdded   = { fg = c.green },
    SnacksPickerGitStatusModified= { fg = c.yellow },
    SnacksPickerGitStatusDeleted = { fg = c.red },
    SnacksPickerGitStatusRenamed = { fg = c.cyan },
    SnacksPickerGitStatusCopied  = { fg = c.purple },
    SnacksPickerGitStatusStaged  = { fg = c.green },
    SnacksPickerGitStatusUnmerged= { fg = c.red,           bold = true },
    SnacksPickerGitStatusUntracked = { fg = c.light_grey },

    SnacksPickerLspAttached      = { fg = c.green },
    SnacksPickerLspAttachedBuf   = { fg = c.cyan },
    SnacksPickerLspEnabled       = { fg = c.green },
    SnacksPickerLspDisabled      = { fg = c.grey_fg },
    SnacksPickerLspUnavailable   = { fg = c.red },
    SnacksPickerDiagnosticCode   = { fg = c.yellow },
    SnacksPickerDiagnosticSource = { fg = c.light_grey },

    SnacksPickerBufNr            = { fg = c.yellow },
    SnacksPickerBufFlags         = { fg = c.orange },
    SnacksPickerBufType          = { fg = c.light_grey },

    SnacksPickerKeymapLhs        = { fg = c.cyan },
    SnacksPickerKeymapRhs        = { fg = c.light_grey },
    SnacksPickerKeymapMode       = { fg = c.yellow },
    SnacksPickerKeymapNowait     = { fg = c.orange },

    SnacksPickerManPage          = { fg = c.cyan },
    SnacksPickerManSection       = { fg = c.yellow },
    SnacksPickerManDesc          = { fg = c.light_grey },
    SnacksPickerAuEvent          = { fg = c.cyan },
    SnacksPickerAuGroup          = { fg = c.purple },
    SnacksPickerAuPattern        = { fg = c.yellow },
    SnacksPickerIcon             = { fg = c.blue },
    SnacksPickerIconCategory     = { fg = c.purple },
    SnacksPickerIconName         = { fg = c.white },
    SnacksPickerIconSource       = { fg = c.light_grey },

    SnacksPickerNotificationMessage = { fg = c.white },

    SnacksPickerUndoAdded        = { fg = c.green },
    SnacksPickerUndoRemoved      = { fg = c.red },
    SnacksPickerUndoSaved        = { fg = c.cyan },
    SnacksPickerUndoCurrent      = { fg = c.yellow,        bold = true },
  }
end

-- Footer chip groups (pill style, used by router.theme.footer).
--
-- Two-tone capsule: icon+label segment in `accent`, value segment one
-- shade dimmer. The half-circle caps and inter-chip separator sit IN
-- the input window's border row, so their bg must match that row's bg
-- — otherwise pill caps and seps render as floating colored strips
-- against a different border tint. We anchor those bg fields to the
-- already-resolved `SnacksPickerInputBorder.bg`, which itself is a
-- function of the chosen telescope style ("borderless" → palette.black2,
-- "bordered" → palette.one_bg3 / NormalFloat fallback).
---@param c table palette
---@param frame table previously-resolved SnacksPicker* frame groups
---@param preset string|nil "premium" (default) | "classic"
local function build_chips(c, frame, preset)
  preset = preset or "premium"
  local input_border = frame and frame.SnacksPickerInputBorder or {}
  local row_bg = input_border.bg
  -- Borderless preset gives InputBorder solid bg; bordered preset
  -- leaves bg unset (border draws as a line on NormalFloat). Fall
  -- back to the float bg so a "no fill" border row still gets a
  -- coherent backdrop for the caps.
  if row_bg == nil or row_bg == "none" or row_bg == "NONE" then
    row_bg = c.darker_black
  end

  if preset == "classic" then
    -- Original Tier 3 scheme. Bar backdrop = darker_black (same shade
    -- as SnacksPickerList) so the strip reads as a chrome row above
    -- the input.
    local bar_bg = c.darker_black
    return {
      RouterChipBar         = { bg = bar_bg },

      RouterFooterChipIcon  = { fg = c.darker_black, bg = c.blue },
      RouterFooterChipLabel = { link = "RouterFooterChipIcon" },
      RouterFooterChipValue = { fg = c.white,        bg = c.one_bg2 },

      RouterFooterChipLeft  = { fg = c.blue,         bg = row_bg },
      RouterFooterChipRight = { fg = c.one_bg2,      bg = row_bg },
      RouterFooterChipSep   = { fg = c.grey_fg,      bg = row_bg },

      RouterFooterChipLabelMask = { fg = c.blue,    bg = c.blue    },
      RouterFooterChipValueMask = { fg = c.one_bg2, bg = c.one_bg2 },

      RouterChipBarLeft     = { fg = c.blue,         bg = bar_bg },
      RouterChipBarRight    = { fg = c.one_bg2,      bg = bar_bg },
      RouterChipBarSep      = { fg = c.grey_fg,      bg = bar_bg },
    }
  end

  -- "premium" preset (default). Modern soft layered scheme:
  --   * bar lifted to `one_bg` (one shade above the input panel)
  --   * pastel `nord_blue` pill accent (falls back to cyan, then blue,
  --     for palettes that don't define nord_blue)
  --   * `one_bg3` neutral value bg
  local bar_bg   = c.one_bg
  local accent   = c.nord_blue or c.cyan or c.blue
  local value_bg = c.one_bg3

  return {
    RouterChipBar         = { bg = bar_bg },

    RouterFooterChipLabel = { fg = c.darker_black, bg = accent },
    RouterFooterChipIcon  = { link = "RouterFooterChipLabel" },
    RouterFooterChipValue = { fg = c.white,        bg = value_bg },

    -- Footer-mode caps + sep continue to anchor on row_bg so the
    -- legacy footer placement keeps blending into the input border
    -- row regardless of preset.
    RouterFooterChipLeft  = { fg = accent,         bg = row_bg },
    RouterFooterChipRight = { fg = value_bg,       bg = row_bg },
    RouterFooterChipSep   = { fg = c.grey_fg,      bg = row_bg },

    RouterFooterChipLabelMask = { fg = accent,   bg = accent   },
    RouterFooterChipValueMask = { fg = value_bg, bg = value_bg },

    -- Top-mode caps + sep blend INTO the bar bg.
    RouterChipBarLeft     = { fg = accent,         bg = bar_bg },
    RouterChipBarRight    = { fg = value_bg,       bg = bar_bg },
    RouterChipBarSep      = { fg = c.grey_fg,      bg = bar_bg },
  }
end

-- Public builder. Returns the full SnacksPicker* table for `palette`+`style`.
--   * `telescope_overrides`: resolved Telescope* override table (palette
--     keys already swapped to hex). Applied at the Telescope layer BEFORE
--     deriving SnacksPicker groups, so every derived group (Title /
--     BoxTitle / InputTitle / PreviewTitle / …) inherits the same accent.
--   * `snacks_overrides`: escape-hatch table keyed by SnacksPicker* names,
--     deep-merged last. Use only when a snacks group has no telescope
--     analog.
function M.build(palette, style, telescope_overrides, snacks_overrides, preset)
  if preset == nil then
    local ok, cfg = pcall(require, "router.config")
    if ok and cfg and cfg.get and cfg.get().theme then
      preset = cfg.get().theme.preset
    end
  end
  preset = preset or "premium"
  local tel = build_telescope(palette, style or "borderless")
  if telescope_overrides then
    tel = vim.tbl_deep_extend("force", tel, telescope_overrides)
  end
  local hl = build_frame(tel)
  deep_merge(hl, build_decoration(palette))
  -- Chips need the resolved frame groups (specifically
  -- SnacksPickerInputBorder.bg) so their cap/sep bg matches the
  -- input window's border row. Run after frame is in `hl`.
  deep_merge(hl, build_chips(palette, hl, preset))
  -- Scope-2 softening (premium only): lift the cursor row + selection
  -- to one_bg, recolor the fuzzy-match fg to the accent. Match bg is
  -- left to whatever the telescope-derived frame produced — we only
  -- recolor the fg.
  if preset == "premium" then
    local accent = palette.nord_blue or palette.cyan or palette.blue
    local soft = {
      SnacksPickerListCursorLine = { bg = palette.one_bg },
      SnacksPickerSelected       = vim.tbl_deep_extend("force",
        hl.SnacksPickerSelected or {}, { bg = palette.one_bg }),
      SnacksPickerMatch          = vim.tbl_deep_extend("force",
        hl.SnacksPickerMatch or {}, { fg = accent }),
    }
    deep_merge(hl, soft)
  end
  deep_merge(hl, snacks_overrides or {})
  return hl
end

-- Translate the user's lua/highlights/telescope.lua override convention
-- (applied to Telescope group names with palette keys as string values)
-- into the matching SnacksPicker* names. Pass the *resolved* override table
-- (string color keys already swapped to actual hex) — see resolve_overrides.
local function map_overrides_to_snacks(tel_overrides)
  local mapping = {
    TelescopePromptTitle   = "SnacksPickerInputTitle",
    TelescopePromptPrefix  = "SnacksPickerInputSearch",
    TelescopePreviewTitle  = "SnacksPickerPreviewTitle",
    TelescopePromptBorder  = "SnacksPickerInputBorder",
    TelescopePromptNormal  = "SnacksPickerInput",
    TelescopeBorder        = "SnacksPickerListBorder",
    TelescopeResultsTitle  = "SnacksPickerListTitle",
    TelescopeNormal        = "SnacksPickerList",
    TelescopeSelection     = "SnacksPickerSelected",
    TelescopeMatching      = "SnacksPickerMatch",
  }
  local out = {}
  for k, v in pairs(tel_overrides or {}) do
    local snacks = mapping[k]
    if snacks then out[snacks] = vim.deepcopy(v) end
    -- Mirror the prompt-prefix accent on SnacksPickerPrompt too.
    if k == "TelescopePromptPrefix" then
      out.SnacksPickerPrompt = vim.deepcopy(v)
    end
  end
  return out
end

-- Resolve string palette keys (e.g. fg = "nord_blue") to actual color
-- values from the palette. Leaves explicit "#xxxxxx" / "none" untouched.
local function resolve_overrides(palette, raw)
  local function resolve(value)
    if type(value) ~= "string" then return value end
    if value:sub(1, 1) == "#" or value == "none" or value == "NONE" then
      return value
    end
    return palette[value] or value
  end
  local out = {}
  for group, def in pairs(raw or {}) do
    local resolved = {}
    for k, v in pairs(def) do resolved[k] = resolve(v) end
    out[group] = resolved
  end
  return out
end

local function default_palette()
  local ok, base46 = pcall(require, "base46")
  if not ok then return nil end
  local ok2, palette = pcall(base46.get_theme_tb, "base_30")
  if not ok2 or type(palette) ~= "table" then return nil end
  return palette
end

local function default_style()
  local ok, chadrc = pcall(require, "chadrc")
  if ok and chadrc and chadrc.ui and chadrc.ui.telescope
    and chadrc.ui.telescope.style then
    return chadrc.ui.telescope.style
  end
  return "borderless"
end

local function default_user_overrides()
  local ok, mod = pcall(require, "highlights.telescope")
  if ok and type(mod) == "table" and type(mod.override) == "table" then
    return mod.override
  end
  return {}
end

-- opts: { palette?, style?, telescope_overrides?, snacks_overrides?, preset? }
function M.apply(opts)
  opts = opts or {}
  local palette = opts.palette or default_palette()
  if not palette then
    vim.notify("[router.theme.base46] base46 palette unavailable",
      vim.log.levels.WARN)
    return false
  end
  local style = opts.style or default_style()
  local tel_over = opts.telescope_overrides or default_user_overrides()
  local resolved = resolve_overrides(palette, tel_over)
  local extra = opts.snacks_overrides or {}
  local preset = opts.preset
  if preset == nil then
    local ok, cfg = pcall(require, "router.config")
    if ok and cfg and cfg.get and cfg.get().theme then
      preset = cfg.get().theme.preset
    end
  end
  local hl = M.build(palette, style, resolved, extra, preset)
  for name, def in pairs(hl) do
    vim.api.nvim_set_hl(0, name, def)
  end
  return true
end

-- Exposed for tests.
M._internal = {
  build_telescope     = build_telescope,
  build_frame         = build_frame,
  build_decoration    = build_decoration,
  build_chips         = build_chips,
  resolve_overrides   = resolve_overrides,
  map_overrides_to_snacks = map_overrides_to_snacks,
}

return M
