# Picker color scheme — premium refresh

> Status: implemented. Toggle via `cfg.theme.preset`
> (`"premium"` default, `"classic"` fallback). References modern
> command-palette / cmd-K UIs (Raycast, Linear, Catppuccin pickers,
> VS Code Command Palette) and translates the principles onto the
> NvChad `base_30` palette already in use, so users keep their theme
> identity.

## Why the current scheme reads "off"

The Tier 3 chip bar landed with a hard contrast stack:

| layer | current bg key | hex (everforest) |
|---|---|---|
| chip bar     | `darker_black` | `#161616` |
| list         | `darker_black` | `#161616` |
| preview      | `black`        | `#1d2021` |
| input        | `black2`       | `#262626` |

The bar shares a backdrop with the list well, so the eye reads "list
extended upward" rather than "header bar above the input". Worse, the
input is the lightest panel — visually heaviest — even though it's a
single-row prompt. Modern command-palette layouts invert this: the
input is mid-tone and focused, the list is the deep well, and the
header strip is a subtle lift above the input.

Chip pill colors are also too saturated: `blue` (`#7daea3`) on
`darker_black` reads as a UI button rather than a soft tag. Modern
cmd-K interfaces use desaturated pastels for metadata pills.

## Design principles

Borrowed from contemporary command palettes:

1. **Z-axis layering via lightness, not borders.** Each module gets a
   distinct background shade. Adjacent modules differ by ~5–10%
   lightness — enough to read as separate cards, gentle enough to
   feel cohesive.
2. **Inverted weight.** The deepest well is the *content* (list).
   The input prompt sits on a mid-tone. The header bar uses a subtle
   *lift* (lighter than input) to feel like floating chrome.
3. **Soft accents.** Pills, matches, selection use desaturated tones
   from the palette (`nord_blue`, `cyan`, `light_grey`). Pure primary
   accents (`blue`, `red`) are reserved for state changes (errors,
   active match).
4. **Three text levels.** Primary (`white`), secondary (`light_grey`),
   tertiary (`grey_fg`). No more than three foreground tones in any
   one module.
5. **Pill capsules read as tags, not buttons.** Two-tone with the
   secondary tone being a *neutral* shade (lighter than the bar bg),
   not another accent color. Keeps the pill structurally readable
   without competing with the actual content.

## Proposed palette assignments

All keys reference the NvChad `base_30` palette so user themes stay
in control of the actual hex values.

### Layered backgrounds (light → dark)

```
┌────────────────────────────────────┐  one_bg     ← chip bar     (lift above input)
├────────────────────────────────────┤  black2     ← input         (focal mid-tone)
│                                    │
│            list well                │  darker_black  (deepest content well)
│                                    │
│            preview                  │  black      ← preview      (slight lift from list)
└────────────────────────────────────┘
```

| group                          | proposed bg key      | rationale                           |
|--------------------------------|----------------------|-------------------------------------|
| `RouterChipBar`                | `one_bg`             | lift above input — header elevation |
| `RouterChipBarLeft/Right/Sep`  | `one_bg`             | caps blend into bar                 |
| `SnacksPickerInput*`           | `black2` (unchanged) | focal mid-tone                      |
| `SnacksPickerList*`            | `darker_black` (unchanged) | deepest well                  |
| `SnacksPickerPreview*`         | `black` (unchanged)  | one shade above list                |

The picker panes are kept on their existing keys — user themes already
tune those for telescope-parity. Only the chip bar climbs a layer.

### Pill chip colors

| group                       | current bg | proposed bg | rationale                          |
|-----------------------------|------------|-------------|------------------------------------|
| `RouterFooterChipLabel`     | `blue`     | `nord_blue` | desaturated pastel — tag-not-button |
| `RouterFooterChipValue`     | `one_bg2`  | `one_bg3`   | one shade lighter than bar bg → adds visible chip structure on the lifted bar |
| `RouterFooterChipLabelMask` | `blue`     | `nord_blue` | match the label bg (mask invisibility) |
| `RouterFooterChipValueMask` | `one_bg2`  | `one_bg3`   | same                                |

The pill becomes: pastel-blue label half, neutral-light value half,
sitting on a subtly-lifted bar. Reads as a soft, modern tag pair
rather than a UI control.

### Text foreground

| group                    | current fg     | proposed fg    | rationale                  |
|--------------------------|----------------|----------------|----------------------------|
| `RouterFooterChipLabel`  | `darker_black` | `darker_black` | high contrast on pastel    |
| `RouterFooterChipValue`  | `white`        | `white`        | high contrast on neutral   |
| `RouterFooterChipSep`    | `grey_fg`      | `grey_fg`      | tertiary — gentle separator|
| `RouterFooterChipLeft.fg`| `blue`         | `nord_blue`    | curve color matches body   |
| `RouterFooterChipRight.fg`| `one_bg2`     | `one_bg3`      | curve color matches body   |

### Selection / match (optional, scope-2)

| group                          | current                   | proposed                       |
|--------------------------------|---------------------------|--------------------------------|
| `SnacksPickerListCursorLine.bg`| `black2`                  | `one_bg`  (subtle row lift)    |
| `SnacksPickerSelected.bg`      | `black2`                  | `one_bg`                       |
| `SnacksPickerMatch.fg`         | `blue`                    | `nord_blue`                    |
| `SnacksPickerMatch.bg`         | `one_bg`                  | (inherit, `none`)              |

## Scope options

The proposal is broken into three nested scopes so the user can pick
how disruptive to make this:

### Scope 1 (recommended) — chip-bar + chip pills only

Touches only the four `RouterChipBar*` and four `RouterFooterChip*`
groups. Picker panes (input/list/preview) and selection/match
behavior are unchanged.

Files: `lua/router/theme/base46.lua` only.

Effect: chip strip looks distinctly more refined; rest of picker is
identical to today's look. Lowest risk.

### Scope 2 — also tune selection / match

Adds the three `SnacksPicker*CursorLine` / `Selected` / `Match`
groups. Subtle but noticeable: list cursor row gets a gentler lift,
fuzzy-match highlights soften.

Files: `lua/router/theme/base46.lua`.

Effect: list reads more contemporary; match underlines feel less
"alert".

### Scope 3 — full layered backgrounds

Reassigns picker pane backgrounds to a full 4-layer ladder
(bar=one_bg → input=black2 → preview=black → list=darker_black).
The default already matches this for input/preview/list; only
RouterChipBar changes layer.

Effectively the same as Scope 1 unless the user has telescope
overrides that pin specific bg values, in which case Scope 3 means
"override their telescope mapping for the chip bar layer alone".

## Mockup

After Scope 1 + 2 (everforest reference values):

```
                        nord_blue chip body, nord_blue cap, on one_bg bar
                        ┌─────────────────────────────┐
one_bg ▔▔▔▔▔▔ Find Files     cwd ~/.config/nvim   ▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔   ← chip bar
black2 ╭─────────────────────────────── prompt ─────────────────────────╮  ← input
        │ > query▎                                                       │
black2 ╰────────────────────────────────────────────────────────────────╯
darker  ▌ result row 1                                                       ← list well
darker  ▌ result row 2 (cursor)   ← cursor line: one_bg, subtle lift
darker  ▌ result row 3
black   ╭ preview ─────────────────────────────────────────────────────╮  ← preview (one shade lifted)
        │ ...                                                            │
black   ╰────────────────────────────────────────────────────────────────╯
```

Layer ladder reading top-down: lightest (chip bar header) → mid (input) →
deepest (list well) → second-deepest (preview, lifted from list).

## Test plan

`test/spec/theme_spec.lua` updates:

- assert `RouterChipBar.bg == palette.one_bg`
- assert `RouterFooterChipLabel.bg == palette.nord_blue`
- assert `RouterFooterChipValue.bg == palette.one_bg3`
- assert `RouterChipBar*Left/Right/Sep` mirror the new bg
- assert `RouterFooterChip*Mask` track the new label/value bgs
- (Scope 2 only) `SnacksPickerListCursorLine.bg == palette.one_bg`,
  `SnacksPickerMatch.fg == palette.nord_blue`

## Open questions

- **Light theme support.** This proposal targets the dark
  everforest-style palette already shipped. Light themes (NvChad
  `light` palette) need their own shade ladder; the same palette
  keys would invert the lightness ordering. Out of scope for the
  current pass — flag as a TODO if a light-theme user reports issues.
- **`nord_blue` availability.** The everforest palette has
  `nord_blue`; some user themes may not. Fallback when missing:
  `cyan` (also a soft pastel in most palettes). Implementation will
  use `palette.nord_blue or palette.cyan or palette.blue`.
