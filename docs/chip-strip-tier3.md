# Chip Strip — Tier 3: dedicated top-bar window

> **Status:** design. Not yet implemented. Tier 2 (input-window title-row
> placement) is shipped and stays available as a fallback during the
> transition.

## Why

Tier 2 placed the chip strip into the input window's `title` field,
piggy-backing on the floating window's top border row. That works but
keeps fighting the snacks `update_titles` rendering pipeline:

- `vim.trim` and a `%s+` collapse run on every chunk before draw —
  forcing us to pad with NBSP and fall back to invisible mask chunks
  to keep symmetric padding.
- Snacks injects `{" ", "FloatTitle"}` chunks at both ends of any
  non-empty title. We had to runtime-patch `winhighlight` from
  `on_show` so `FloatTitle` resolves to a row-bg group instead of
  `SnacksPickerInputTitle`.
- The whole strip lives in a 1-cell high border row, sharing horizontal
  space with the input prompt's `{title}` / `{live}` / `{flags}`
  template indicators (we already lost those to make room for chips).

Modern command palettes (Raycast, Linear's Cmd-K, Spotlight) put
location and state info on a **dedicated row above the query input**,
not on the input frame itself. The chip strip is *context* — it
belongs in its own visual lane, with breathing room.

## Goal

Move the chip strip into a dedicated 1-row floating window (`chips_bar`)
positioned **above** the input window. Render chip chunks via extmark
virtual text, bypassing the snacks title-template path entirely.

## Layout

### Before (Tier 2)

```
┌───────────────────────────────────────────────────────────┐
│   root > files >   cwd  ~/code   ←  input top border     │
│ > query                                                   │
├───────────────────────────────────────────────────────────┤
│ list                                                      │
└───────────────────────────────────────────────────────────┘
```

### After (Tier 3)

```
┌───────────────────────────────────────────────────────────┐
│   root > files     cwd  ~/code     ←  chips_bar (h=1)    │
├───────────────────────────────────────────────────────────┤
│ > query                            ←  input window        │
├─────────────────────┬─────────────────────────────────────┤
│ list                │ preview                             │
└─────────────────────┴─────────────────────────────────────┘
```

The chip-bar window sits flush above `input`, has no border, no
prompt prefix, no input cursor. Its sole job is to display the chip
strip.

## Architecture

### Critical constraint — bypass snacks layout tree

A first design draft proposed adding a custom `chips_bar` entry to the
layout tree (`{ win = "chips_bar", height = 1 }`) and registering its
opts under `opts.win.chips_bar`. **This does not work.** Snacks
hard-codes the picker's win registry to the three builtins:

```lua
-- snacks/picker/core/picker.lua:242
wins = {
  input   = self.input.win,
  list    = self.list.win,
  preview = self.preview.win,
}
```

When `snacks/layout.lua:M:update_win()` resolves a layout entry whose
`win` field doesn't match a key in this registry it triggers
`assert(w, "win %s not part of layout")` and crashes. There is no
documented extension point for user wins inside the picker layout.

So Tier 3 does NOT touch the snacks layout tree at all. Instead it
opens an **independent floating window**, sibling to (but not part
of) the picker's compound layout, and pins it visually above the
input window.

### New module: `lua/router/chips_win.lua`

Owns the chips_bar window, buffer, and rendering. Independent of
snacks's layout system. Public surface:

```lua
local M = {}

--- Open a 1-row floating window pinned above `picker.input`'s window
--- and paint `chunks` onto it via extmark virt_text. Wires a
--- `WinResized` / `VimResized` autocmd that re-aligns the bar when
--- the input window moves or resizes. Idempotent: if a bar already
--- exists for this picker it is closed and reopened with the new
--- chunks.
---@param picker snacks.Picker
---@param chunks snacks.picker.Text[]
function M.open(picker, chunks) end

--- Close the bar window, drop the buffer, deregister autocmds. Called
--- from the renderer's `on_close` hook (and from `open` itself when
--- a stale bar must be replaced).
---@param picker snacks.Picker
function M.close(picker) end

return M
```

There is **no `refresh` method**. `router.open` and `router.go_back`
(see `lua/router/init.lua`) tear down and reconstruct the picker on
every stack mutation — they call `Snacks.picker.pick(opts)` afresh
rather than mutating in place. That means each stack push/pop runs
the renderer end-to-end, so `chips_win.open` is naturally re-invoked
with fresh chunks on every transition. A separate refresh entry point
would be dead code.

### Window placement

At `on_show` fire time, `picker.input.win.win` is a valid floating
window id (the snacks layout has been laid out — see
`snacks/picker/core/picker.lua:489`). `chips_win.open` reads its
config:

```lua
local input_win  = picker.input.win.win
local input_cfg  = vim.api.nvim_win_get_config(input_win)
-- relative="win" anchors our floating bar to the input window so any
-- subsequent layout shifts (resize, window-position recompute) move
-- both windows together.
local bar_win = vim.api.nvim_open_win(buf, false, {
  relative  = "win",
  win       = input_win,
  anchor    = "SW",                 -- bottom-left of our bar aligns with…
  row       = 0,                    -- …the top edge of input (row=0 of input)
  col       = 0,
  width     = input_cfg.width,
  height    = 1,
  style     = "minimal",
  border    = "none",
  focusable = false,
  zindex    = (input_cfg.zindex or 50) + 1,
  noautocmd = true,
})
```

`anchor = "SW"` + `row = 0` places the bar's bottom edge on the
input's top edge, so the bar visually stacks immediately above the
input window with no gap. `zindex = input.zindex + 1` keeps it
above any list/preview shadows during a resize.

### Resize handling

A WinResized + VimResized autocmd group keyed to the bar's lifetime
re-runs `nvim_win_set_config` whenever the input window moves or
resizes. The autocmd compares against the cached bar id and skips
stale events.

### Renderer dispatch (`lua/router/renderer.lua`)

`cfg.chips.position` becomes a three-way switch:

| value      | effect                                                |
|------------|-------------------------------------------------------|
| `"top"`    | (default) independent floating bar above input — Tier 3 |
| `"footer"` | legacy bottom border of input — Tier 1                |
| `"off"`    | no chip strip                                         |

`"title"` (the Tier 2 mode) is accepted for one release with a
`vim.notify` deprecation; it transparently aliases to `"top"`.

For `position = "top"`, the renderer:

1. Resolves chip list (existing `resolve_footer` path, unchanged).
2. Calls `theme.footer.render(chips, style, chip_sep)` — same chunk
   producer as today.
3. **Does not** mutate `opts.layout` or `opts.win`. The bar lives
   outside the picker's compound layout.
4. Reads override `picker_opts.win.chips_bar.virt` (chunks list) AFTER
   the deep-merge in renderer Layer 4 — if present, it replaces the
   theme-rendered chunks. This preserves the documented escape-hatch
   without putting `opts.win.chips_bar` into the snacks-validated win
   table (which would assert).
5. Schedules `chips_win.open(picker, chunks)` via a chained `on_show`.
6. Schedules `chips_win.close(picker)` via a chained `on_close` (new
   hook — current renderer doesn't set `on_close`; the picker's close
   path will be wired via `Snacks.picker.pick`'s `on_close` opt or, if
   absent, via a `WinClosed` autocmd watching the input window).

### Theme additions (`lua/router/theme/base46.lua`)

One new group:

```lua
RouterChipBar = { bg = row_bg }   -- fills the chip-bar window's empty cells
```

`row_bg` continues to anchor on `SnacksPickerInputBorder.bg`. Why:
the bar sits flush above the input window's top border. With the
input border's `single` style, that top border row has bg = row_bg
(borderless preset) or bg = NormalFloat (bordered preset → falls back
to `darker_black`). Painting the bar with the same bg makes the bar
read as a logical extension of the input window's top frame, even
though they are separate floating windows. If a future preset gives
the input border its own distinct bg, this anchor still tracks it.

The bar's buffer always renders one logical empty line; the chip
chunks are virtual text overlaid on column 0. Empty cells past the
chunks paint `RouterChipBar` (the buffer's `Normal` via
`winhighlight`).

The existing `RouterFooterChip*` family (label, value, caps, sep, mask)
is reused unchanged. Pill capsules render the same on extmarks as they
did on the title row.

### Title module — retired

`lua/router/title.lua` is deleted. No more `Snacks.picker.config.layout`
patching, no more `with_input_title` helper, no more `patch_title`
walker. The Tier 2 title-injection path was a workaround for the lack
of a chips_bar window; once we own a real window, we don't need it.

## Flowchart

```
                ┌──────────────────────────────┐
                │ router.open(node_id)         │
                │ (also fires on go_back —     │
                │  closes & reconstructs the   │
                │  picker, so this whole path  │
                │  re-runs every stack change) │
                └──────────────┬───────────────┘
                               ▼
                ┌──────────────────────────────┐
                │ renderer.show(node, ctx,     │
                │   snapshot)                  │
                │ build opts.title / actions / │
                │   keys / source / finder     │
                └──────────────┬───────────────┘
                               ▼
                ┌──────────────────────────────┐
                │ resolve chip list:           │
                │  breadcrumb + node.footer    │
                │  → theme.footer.render()     │
                │  → snacks chunks list        │
                │  (apply picker_opts override │
                │  if present)                 │
                └──────────────┬───────────────┘
                               ▼
                ┌──────────────────────────────┐
                │ dispatch on cfg.chips.position│
                └─┬───────────┬───────────┬────┘
                  │           │           │
            "top" │           │"footer"   │"off"
                  ▼           ▼           ▼
        ┌─────────────────┐  ┌──────────┐ skip
        │ chain on_show + │  │ inject   │
        │ on_close hooks. │  │ chunks   │
        │ DO NOT touch    │  │ into     │
        │ opts.layout or  │  │ opts.win.│
        │ opts.win — the  │  │ input.   │
        │ bar lives       │  │ footer   │
        │ outside snacks  │  │          │
        │ layout tree.    │  │          │
        └────────┬────────┘  └─────┬────┘
                 │                 │
                 └────────┬────────┘
                          ▼
            ┌──────────────────────────────┐
            │ Snacks.picker.pick(opts)     │
            │  → snacks builds compound    │
            │    layout (input/list/prev)  │
            └──────────────┬───────────────┘
                           ▼
                       on_show fires
                           │
                "top"      │     "footer"
              ┌────────────┴────────────┐
              ▼                         ▼
   ┌──────────────────────┐   ┌────────────────────┐
   │ chips_win.open(      │   │ snacks renders     │
   │   picker, chunks):   │   │ chunks via         │
   │  read input.win cfg  │   │ update_titles      │
   │  nvim_open_win above │   │ on input window's  │
   │  it (relative="win", │   │ bottom border      │
   │  anchor="SW", row=0) │   │                    │
   │  set_extmark virt_   │   │                    │
   │  text on col 0       │   │                    │
   │  install resize      │   │                    │
   │  autocmd group       │   │                    │
   └──────────┬───────────┘   └────────────────────┘
              │
              ▼
   ┌──────────────────────┐
   │ picker close →       │
   │   chips_win.close    │
   │   nvim_win_close +   │
   │   nvim_buf_delete +  │
   │   deregister autocmds│
   └──────────────────────┘
```

## Migration

1. **Default flip.** `cfg.chips.position` default goes from `"title"` →
   `"top"`. Users on `"footer"` are unaffected. Users on `"title"` get
   one notify, then aliased.
2. **Spec rewrite.**
   - `chip_position_spec.lua` drops the title-injection assertions,
     adds chips_bar layout-injection assertions and extmark content
     checks.
   - `theme_spec.lua` keeps the `RouterFooterChip*` mask/cap tests,
     adds a `RouterChipBar` bg test.
3. **README.** Walkthrough diagram updated to show the chips_bar row.
   Configuration section documents `position = "top" | "footer" |
   "off"` and notes that `"title"` is a deprecated alias.
4. **One-release transition.** Tier 2 code paths
   (`router.title.with_input_title`, the FloatTitle winhighlight
   override in renderer, and `cfg.chips.position == "title"`) ship with
   a deprecation warning, then are removed.

## Test Plan

| spec                          | what it covers                                        |
|-------------------------------|-------------------------------------------------------|
| `chips_win_spec.lua` (NEW)    | extmark contents = `theme.footer.render` output       |
| `chips_win_spec.lua`          | refresh re-renders after stack push/pop               |
| `chips_win_spec.lua`          | close clears extmarks + buffer ref                    |
| `chip_position_spec.lua`      | "top" injects chips_bar layout entry + opts.win.chips_bar |
| `chip_position_spec.lua`      | "footer" still wires opts.win.input.footer (legacy)   |
| `chip_position_spec.lua`      | "title" alias notifies once + dispatches to "top"     |
| `chip_position_spec.lua`      | "off" emits no chip wiring at all                     |
| `theme_spec.lua`              | `RouterChipBar.bg == SnacksPickerInputBorder.bg`      |
| `walkthrough.lua` (manual)    | scripted picker open shows chips_bar above input      |

## Files Changed

| file                                            | change                                           |
|-------------------------------------------------|--------------------------------------------------|
| `lua/router/config.lua`                         | `position` default → `"top"`; legacy `"title"` alias with one-time deprecation notify |
| `lua/router/renderer.lua`                       | drop layout-patch branch entirely (was Tier 2 title injection + winhighlight FloatTitle override); add `"top"` branch that chains `on_show` / `on_close` to call into `chips_win` |
| `lua/router/chips_win.lua`                      | NEW — independent floating window, buffer, extmark renderer, resize autocmd |
| `lua/router/title.lua`                          | DELETE — no longer needed once renderer drops the layout patch |
| `lua/router/theme/base46.lua`                   | add `RouterChipBar` hi group anchored to `SnacksPickerInputBorder.bg` |
| `lua/router/theme/footer.lua`                   | unchanged (chunk producer reused)                |
| `lua/router/footer.lua`                         | breadcrumb builder unchanged in shape; comment may note chip strip now lives in independent bar |
| `test/spec/chips_win_spec.lua`                  | NEW — open/close lifecycle, extmark contents, resize autocmd, override path |
| `test/spec/chip_position_spec.lua`              | rewrite — drop layout-patch assertions; assert `opts.layout` / `opts.win` left untouched in `"top"` mode; assert `on_show` chains; assert `"title"` aliasing notify |
| `test/spec/theme_spec.lua`                      | drop title-row anchoring tests; add `RouterChipBar` bg test |
| `README.md`                                     | walkthrough + diagram + config section update    |
| `TODO.md`                                       | mark Tier 3 design landed; track impl tasks      |

## Resolved Open Questions

The earlier draft listed border-line continuity, cursor/mode focus,
and overflow strategy as open. They are decided here:

- **Border continuity.** `border = "none"` on the bar. The bar's bg
  matches the input's top border row (both anchored on
  `SnacksPickerInputBorder.bg`), so the visual frame reads as
  continuous without a literal border draw.
- **Focus.** `focusable = false` on the bar's window config, plus
  `noautocmd = true` on `nvim_open_win` to suppress BufEnter /
  WinEnter events that could re-route focus. `<C-h>` / `<Esc>` are
  bound on the input window, so focus never lands on the bar.
- **Overflow.** Width = input window's width. If chunks exceed the
  width, extmark `virt_text_pos = "overlay"` truncates at the right
  edge — clean failure mode. The breadcrumb's `breadcrumb_max_len`
  config (already in place) caps the worst offender. A future
  iteration may add ellipsis-on-overflow per chip; not in scope.
