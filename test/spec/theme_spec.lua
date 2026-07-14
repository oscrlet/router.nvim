local theme = require("router.theme.base46")

-- Synthetic palette modeled on a NvChad base_30 table. Keys mirror
-- everforest-ish accents so the test reads naturally; the actual values
-- only need to be distinct strings.
local palette = {
  black         = "#1d2021",
  black2        = "#262626",
  darker_black  = "#161616",
  white         = "#d4be98",
  red           = "#ea6962",
  green         = "#a9b665",
  yellow        = "#d8a657",
  blue          = "#7daea3",
  cyan          = "#89b482",
  purple        = "#d3869b",
  orange        = "#e78a4e",
  light_grey    = "#928374",
  grey_fg       = "#7c6f64",
  grey          = "#5a524c",
  one_bg        = "#2d2a2e",
  one_bg2       = "#34302c",
  one_bg3       = "#3c3836",
  nord_blue     = "#83a598",
}

describe("router.theme.base46.build", function()
  it("borderless: 3-card block layout — input/list/preview each carry "
     .. "self-bg border so adjacent bg deltas form the dividers", function()
    -- Use classic preset so frame-derived selection / match assertions
    -- (Scope-2 softening is a premium-only override) read pre-soft.
    local hl = theme.build(palette, "borderless", nil, nil, "classic")
    -- Input card (lighter strip on top).
    assert.equals(palette.black2, hl.SnacksPickerInput.bg)
    assert.equals(palette.white,  hl.SnacksPickerInput.fg)
    assert.equals(palette.black2, hl.SnacksPickerInputBorder.bg)
    assert.equals(palette.black2, hl.SnacksPickerInputBorder.fg)
    -- List card — bg darker_black, border same as bg (invisible padding).
    assert.equals(palette.darker_black, hl.SnacksPickerList.bg)
    assert.equals(palette.darker_black, hl.SnacksPickerListBorder.bg)
    -- Preview card — palette.one_bg, lifted above list (darker_black)
    -- to read as a distinct surface tier; border same as own bg.
    assert.equals(palette.one_bg, hl.SnacksPickerPreview.bg)
    assert.equals(palette.one_bg, hl.SnacksPickerPreviewBorder.bg)
    assert.equals(palette.one_bg, hl.SnacksPickerPreviewBorder.fg)
    -- Accent rail color group (rendered via the preview signcolumn
    -- when host config enables signcolumn = "yes:1").
    assert.equals(palette.nord_blue, hl.SnacksPickerPreviewSignCol.fg)
    assert.equals(palette.one_bg,    hl.SnacksPickerPreviewSignCol.bg)
    -- Outer-box / un-prefixed Border still match TelescopeBorder for
    -- callers that fall through (e.g. third-party pickers reusing the
    -- generic SnacksPickerBorder name).
    assert.equals(palette.darker_black, hl.SnacksPickerBorder.bg)
    -- Default (no nord_blue override) titles use telescope red/green.
    assert.equals(palette.red,   hl.SnacksPickerInputTitle.bg)
    assert.equals(palette.black, hl.SnacksPickerInputTitle.fg)
    -- Selection / match.
    assert.equals(palette.black2, hl.SnacksPickerListCursorLine.bg)
    assert.equals(palette.black2, hl.SnacksPickerSelected.bg)
    assert.equals(palette.white,  hl.SnacksPickerSelected.fg)
    assert.equals(palette.one_bg, hl.SnacksPickerMatch.bg)
    assert.equals(palette.blue,   hl.SnacksPickerMatch.fg)
  end)

  it("bordered preserves telescope bordered titles + one_bg3 frame "
     .. "borders for the input + outer ring", function()
    local hl = theme.build(palette, "bordered")
    assert.equals(palette.one_bg3, hl.SnacksPickerInputBorder.fg)
    assert.equals(palette.one_bg3, hl.SnacksPickerBorder.fg)
    assert.equals(palette.green,   hl.SnacksPickerListTitle.bg)
    -- PreviewTitle still pulled from telescope override path (blue
    -- bg in bordered style).
    assert.equals(palette.blue,    hl.SnacksPickerPreviewTitle.bg)
    -- Preview card bg lifts to palette.one_bg (modern delta vs list).
    assert.equals(palette.one_bg,  hl.SnacksPickerPreview.bg)
  end)

  describe("classic preset", function()
    it("chip cap + sep bg is anchored to InputBorder.bg (borderless)",
      function()
        -- Borderless preset gives InputBorder a solid bg (palette.black2).
        -- Caps and separators sit IN that border row; their bg must
        -- match it so the half-circles and spacing visually blend
        -- instead of looking like floating colored strips.
        local hl = theme.build(palette, "borderless", nil, nil, "classic")
        local row_bg = hl.SnacksPickerInputBorder.bg
        assert.equals(row_bg, hl.RouterFooterChipLeft.bg,
          "chip left cap bg must match InputBorder bg")
        assert.equals(row_bg, hl.RouterFooterChipRight.bg,
          "chip right cap bg must match InputBorder bg")
        assert.equals(row_bg, hl.RouterFooterChipSep.bg,
          "chip sep bg must match InputBorder bg")
        -- Foreground colors: caps borrow from the segment they extend.
        assert.equals(palette.blue,    hl.RouterFooterChipLeft.fg)
        assert.equals(palette.one_bg2, hl.RouterFooterChipRight.fg)
        assert.equals(palette.grey_fg, hl.RouterFooterChipSep.fg)
        -- Inner segments stay tinted regardless of border style.
        assert.equals(palette.blue,    hl.RouterFooterChipIcon.bg)
        assert.equals(palette.one_bg2, hl.RouterFooterChipValue.bg)
      end)

    it("chip cap + sep bg falls back to darker_black when InputBorder "
       .. "has no explicit bg (bordered style)", function()
        local hl = theme.build(palette, "bordered", nil, nil, "classic")
        assert.is_nil(hl.SnacksPickerInputBorder.bg,
          "sanity: bordered preset really does leave InputBorder bg unset")
        assert.equals(palette.darker_black, hl.RouterFooterChipLeft.bg)
        assert.equals(palette.darker_black, hl.RouterFooterChipRight.bg)
        assert.equals(palette.darker_black, hl.RouterFooterChipSep.bg)
      end)

    it("RouterChipBar bg uses palette.darker_black (distinct from "
      .. "input bg) so the bar reads as a header row above the input, "
      .. "not as a continuation of the input frame", function()
        local hl = theme.build(palette, "borderless", nil, nil, "classic")
        assert.equals(palette.darker_black, hl.RouterChipBar.bg)
        assert.are_not.equal(hl.SnacksPickerInputBorder.bg,
                             hl.RouterChipBar.bg)
      end)

    it("RouterChipBar*Left/Right/Sep mirror the Footer counterparts' fg "
      .. "but bg = bar bg so caps blend into the bar instead of looking "
      .. "like input-border islands", function()
        local hl = theme.build(palette, "borderless", nil, nil, "classic")
        local bar_bg = hl.RouterChipBar.bg
        assert.equals(bar_bg,          hl.RouterChipBarLeft.bg)
        assert.equals(bar_bg,          hl.RouterChipBarRight.bg)
        assert.equals(bar_bg,          hl.RouterChipBarSep.bg)
        assert.equals(palette.blue,    hl.RouterChipBarLeft.fg)
        assert.equals(palette.one_bg2, hl.RouterChipBarRight.fg)
        assert.equals(palette.grey_fg, hl.RouterChipBarSep.fg)
      end)

    it("pill bgs use blue label / one_bg2 value, masks track them", function()
      local hl = theme.build(palette, "borderless", nil, nil, "classic")
      -- Label links to Icon in the classic preset; check the icon bg
      -- directly so the link target is what carries the color.
      assert.equals("RouterFooterChipIcon", hl.RouterFooterChipLabel.link)
      assert.equals(palette.blue,    hl.RouterFooterChipIcon.bg)
      assert.equals(palette.one_bg2, hl.RouterFooterChipValue.bg)
      assert.equals(palette.blue,    hl.RouterFooterChipLabelMask.bg)
      assert.equals(palette.one_bg2, hl.RouterFooterChipValueMask.bg)
    end)

    it("selection / match groups stay on telescope-derived defaults "
       .. "(no Scope-2 softening)", function()
      local hl = theme.build(palette, "borderless", nil, nil, "classic")
      assert.equals(palette.black2, hl.SnacksPickerListCursorLine.bg)
      assert.equals(palette.black2, hl.SnacksPickerSelected.bg)
      assert.equals(palette.blue,   hl.SnacksPickerMatch.fg)
    end)
  end)

  describe("premium preset", function()
    it("RouterChipBar lifts to one_bg with nord_blue accent and one_bg3 "
       .. "value pill bg", function()
      local hl = theme.build(palette, "borderless", nil, nil, "premium")
      assert.equals(palette.one_bg,    hl.RouterChipBar.bg)
      assert.equals(palette.nord_blue, hl.RouterFooterChipLabel.bg)
      assert.equals(palette.darker_black, hl.RouterFooterChipLabel.fg)
      assert.equals(palette.one_bg3,   hl.RouterFooterChipValue.bg)
      assert.equals(palette.white,     hl.RouterFooterChipValue.fg)
      -- Mask groups track the body bgs.
      assert.equals(palette.nord_blue, hl.RouterFooterChipLabelMask.bg)
      assert.equals(palette.one_bg3,   hl.RouterFooterChipValueMask.bg)
      -- Icon links to Label.
      assert.equals("RouterFooterChipLabel", hl.RouterFooterChipIcon.link)
    end)

    it("RouterChipBar*Left/Right/Sep blend into bar bg with accent / "
       .. "value-bg / grey_fg fg", function()
      local hl = theme.build(palette, "borderless", nil, nil, "premium")
      local bar_bg = hl.RouterChipBar.bg
      assert.equals(palette.one_bg, bar_bg)
      assert.equals(bar_bg,            hl.RouterChipBarLeft.bg)
      assert.equals(bar_bg,            hl.RouterChipBarRight.bg)
      assert.equals(bar_bg,            hl.RouterChipBarSep.bg)
      assert.equals(palette.nord_blue, hl.RouterChipBarLeft.fg)
      assert.equals(palette.one_bg3,   hl.RouterChipBarRight.fg)
      assert.equals(palette.grey_fg,   hl.RouterChipBarSep.fg)
    end)

    it("footer-mode caps still anchor to row_bg regardless of preset",
      function()
      local hl = theme.build(palette, "borderless", nil, nil, "premium")
      local row_bg = hl.SnacksPickerInputBorder.bg
      assert.equals(row_bg, hl.RouterFooterChipLeft.bg)
      assert.equals(row_bg, hl.RouterFooterChipRight.bg)
      assert.equals(row_bg, hl.RouterFooterChipSep.bg)
      assert.equals(palette.nord_blue, hl.RouterFooterChipLeft.fg)
      assert.equals(palette.one_bg3,   hl.RouterFooterChipRight.fg)
    end)

    it("Scope-2 softening: cursor-line / selected lift to one_bg, "
       .. "match fg shifts to nord_blue", function()
      local hl = theme.build(palette, "borderless", nil, nil, "premium")
      assert.equals(palette.one_bg,    hl.SnacksPickerListCursorLine.bg)
      assert.equals(palette.one_bg,    hl.SnacksPickerSelected.bg)
      assert.equals(palette.nord_blue, hl.SnacksPickerMatch.fg)
    end)

    it("nord_blue fallback to cyan when palette lacks nord_blue", function()
      local p2 = vim.deepcopy(palette)
      p2.nord_blue = nil
      local hl = theme.build(p2, "borderless", nil, nil, "premium")
      assert.equals(p2.cyan, hl.RouterFooterChipLabel.bg)
      assert.equals(p2.cyan, hl.RouterChipBarLeft.fg)
      assert.equals(p2.cyan, hl.SnacksPickerMatch.fg)
    end)
  end)

  it("breadcrumb chip shares the RouterFooterChip* hi family — no "
     .. "separate breadcrumb-only groups", function()
      -- Earlier iterations gave the breadcrumb chip its own
      -- `RouterChipBreadcrumb*` hi family (green accent) so location
      -- info would read visually distinct from per-node state.  In
      -- practice that two-color row read as inconsistent; the
      -- breadcrumb now renders in the same blue family as state
      -- chips. The dedicated groups must not be installed.
      local hl = theme.build(palette, "borderless")
      assert.is_nil(hl.RouterChipBreadcrumb)
      assert.is_nil(hl.RouterChipBreadcrumbLeft)
      assert.is_nil(hl.RouterChipBreadcrumbRight)
    end)

  it("override mapping translates Telescope* keys to SnacksPicker*", function()
    local raw = {
      TelescopePromptTitle  = { bg = "nord_blue" },
      TelescopePromptPrefix = { fg = "nord_blue" },
      TelescopePreviewTitle = { bg = "nord_blue" },
    }
    local resolved = theme._internal.resolve_overrides(palette, raw)
    assert.equals(palette.nord_blue, resolved.TelescopePromptTitle.bg)
    local snacks = theme._internal.map_overrides_to_snacks(resolved)
    assert.equals(palette.nord_blue, snacks.SnacksPickerInputTitle.bg)
    assert.equals(palette.nord_blue, snacks.SnacksPickerInputSearch.fg)
    assert.equals(palette.nord_blue, snacks.SnacksPickerPrompt.fg)
    assert.equals(palette.nord_blue, snacks.SnacksPickerPreviewTitle.bg)
  end)

  it("nord_blue override propagates to every derived title group "
     .. "(Title / BoxTitle / InputTitle / PreviewTitle)", function()
    local raw = {
      TelescopePromptTitle  = { bg = "nord_blue" },
      TelescopePromptPrefix = { fg = "nord_blue" },
      TelescopePreviewTitle = { bg = "nord_blue" },
    }
    local resolved = theme._internal.resolve_overrides(palette, raw)
    local hl = theme.build(palette, "borderless", resolved)
    -- Every group derived from TelescopePromptTitle inherits nord_blue.
    assert.equals(palette.nord_blue, hl.SnacksPickerInputTitle.bg)
    assert.equals(palette.nord_blue, hl.SnacksPickerTitle.bg)
    assert.equals(palette.nord_blue, hl.SnacksPickerBoxTitle.bg)
    -- Foreground from base telescope hl (black) preserved.
    assert.equals(palette.black, hl.SnacksPickerInputTitle.fg)
    assert.equals(palette.black, hl.SnacksPickerTitle.fg)
    assert.equals(palette.black, hl.SnacksPickerBoxTitle.fg)
    -- Prompt prefix accent.
    assert.equals(palette.nord_blue, hl.SnacksPickerInputSearch.fg)
    assert.equals(palette.black2,    hl.SnacksPickerInputSearch.bg)
    assert.equals(palette.nord_blue, hl.SnacksPickerPrompt.fg)
    -- Preview title.
    assert.equals(palette.nord_blue, hl.SnacksPickerPreviewTitle.bg)
    -- Outer border still telescope's darker_black, untouched by accent.
    assert.equals(palette.darker_black, hl.SnacksPickerBorder.bg)
    assert.equals(palette.darker_black, hl.SnacksPickerBoxBorder.bg)
  end)

  it("apply skips when palette unavailable", function()
    -- explicit nil palette + no base46 available → returns false safely.
    local ok = theme.apply({ palette = nil, style = "borderless",
                             telescope_overrides = {} })
    assert.is_boolean(ok)
  end)

  it("apply with explicit palette installs hl groups", function()
    local applied = theme.apply({
      palette = palette,
      style = "borderless",
      telescope_overrides = {
        TelescopePromptTitle  = { bg = "nord_blue" },
        TelescopePromptPrefix = { fg = "nord_blue" },
        TelescopePreviewTitle = { bg = "nord_blue" },
      },
    })
    assert.is_true(applied)
    local got = vim.api.nvim_get_hl(0, { name = "SnacksPickerInputTitle" })
    -- nvim returns numeric color; compare via integer conversion.
    local function rgb(hex) return tonumber(hex:sub(2), 16) end
    assert.equals(rgb(palette.nord_blue), got.bg)
  end)
end)
