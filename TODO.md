# router.nvim TODO

## Pending

### Full source preview adaptation

snacks owns the per-source preview default
(`lua/snacks/picker/config/sources.lua` — e.g. `git_log → git_show`,
`git_branches → git_log`, `lsp_* → preview`, `keymaps/commands →
preview`). The renderer's auto-disable path only fires for nodes
without `source`, so source-backed leaves keep snacks' defaults. The
walkthrough audit (`test/walkthrough.lua`) now drives the real
renderer for every source leaf and asserts:

- `opts.source` is forwarded
- `opts.preview` is not auto-disabled
- the source name is one snacks recognizes

Remaining real-UI verification (smoke check the preview pane renders
non-empty content for each):

- [ ] `git_status` / `git_diff` / `git_log` / `git_log_file` /
      `git_branches` / `git_stash`
- [ ] `lsp_definitions` / `references` / `implementations` /
      `type_definitions` / `lsp_symbols` / `lsp_workspace_symbols`
- [ ] `diagnostics`
- [ ] `keymaps` / `commands`
- [ ] `help` (help_tags)
- [ ] `notifications`
- [ ] `recent`
- [ ] `pickers` (meta)

Document any node spec adjustment if a source needs explicit
`picker_opts` to render a useful preview.

## Phase 3 polish (from picker-router.md §15)

- [x] Cache `items` results across reopen with a TTL. (commit 443937d)
- [x] Lazy-load subtree modules via `cfg.lazy_subtrees`. (commit 2185006)
- [x] NvChad base46 → SnacksPicker* highlight mapping in
      `router.theme.base46`. (commit 50fd745)
- [x] base46 highlight inconsistencies — picker color refresh landed
      via `cfg.theme.preset` ("premium" default / "classic" fallback).
      Premium lifts the chip bar to `one_bg`, switches pills to a soft
      `nord_blue` accent on `one_bg3`, and softens cursor-line / match
      groups. See `docs/picker-color-scheme.md`.

## Phase 4

- [x] README walkthrough (commit pending)
- [ ] README GIF — needs hands-on capture (asciinema or video → gif).
- [x] Plenary busted unit tests for stack / ctx / handle_after.
      (commit 0707bba — 24 pass / 0 fail)

## Chip strip — Tier 3 (top-bar window)

Design: `docs/chip-strip-tier3.md`. Goal: move the chip strip from the
input window's title row into a dedicated 1-row window placed above
the input. Eliminates the snacks `update_titles` HACK fights (NBSP
padding, FloatTitle winhighlight runtime override) and matches modern
command palette layouts (Raycast / Linear Cmd-K).

- [x] Design doc + flowchart (`docs/chip-strip-tier3.md`)
- [x] `lua/router/chips_win.lua` — buffer + extmark renderer
- [x] `lua/router/renderer.lua` — drop title-patch branch; add
      chips_bar branch under `cfg.chips.position = "top"`
- [x] `lua/router/config.lua` — flip default to `"top"`; accept
      `"title"` as deprecated alias with one-time `vim.notify`
- [x] `lua/router/theme/base46.lua` — add `RouterChipBar` group
      anchored to `SnacksPickerInputBorder.bg`
- [x] `test/spec/chips_win_spec.lua` — extmark contents, refresh,
      close
- [x] `test/spec/chip_position_spec.lua` — rewrite for top-bar mode;
      keep footer + off branches; assert "title" alias warns and
      dispatches
- [x] `test/spec/theme_spec.lua` — add `RouterChipBar` bg test
- [x] Delete `lua/router/title.lua` (no longer needed once Tier 2
      is removed)
- [x] README walkthrough diagram refreshed (chips_bar row)
- [ ] Manual smoke via `test/walkthrough.lua` (chips_bar visible
      above input on a real picker)
