# router.nvim — map

Single entry point. Each section points at its authoritative doc.

## 现状（2026-05）

Declarative snacks.picker router with breadcrumb-based stack
navigation, third-party subtree registration, theme integration
(NvChad base46), and a Tier-3 chip strip rendered in a dedicated
floating window above the input.

| pillar | status | doc |
|---|---|---|
| Picker routing (stack, ctx, actions, action menu) | shipped (Phase 1–3) | [`README.md`](../README.md) §Usage / §Walkthrough |
| Subtree DSL + builtins (files/search/git/lsp/buffers/clipboard/utility/help) | shipped | [`README.md`](../README.md) §Defining a subtree |
| Chip strip — Tier 3 (independent floating bar above input) | shipped, default `cfg.chips.position = "top"` | [`chip-strip-tier3.md`](./chip-strip-tier3.md) |
| Theme — premium preset (modern soft layered) | shipped, default `cfg.theme.preset = "premium"` | [`picker-color-scheme.md`](./picker-color-scheme.md) |
| Premium chrome global hook (covers workspace.nvim / direct snacks pickers) | shipped, `router.chrome` module | [`README.md`](../README.md) §`theme.preset` |
| Picker responsiveness (`show_delay = 50`) | shipped, `cfg.picker_show_delay` | [`README.md`](../README.md) §Configuration |
| Plenary unit suite | **150 / 0 / 0** | `test/spec/` |

Toggles user can flip:

```lua
require("router").setup({
  theme = { preset = "premium" },  -- "classic" rolls back to original look
  chips = { position = "top" },    -- "footer" / "off" alternatives
  picker_show_delay = 50,          -- raise to revert snacks's 5000ms default
})
```

## TODO

Active items live in [`TODO.md`](../TODO.md). Highlights:

- Phase 4 — GIF capture, real-UI smoke checks for source previews
- Chip strip — manual smoke of the chips_bar window
- Tier 3 — base46 highlight inconsistencies under non-everforest palettes

## Future directions

Not in scope today; each becomes a real plan when picked up.

| direction | sketch | spin-off doc when started |
|---|---|---|
| Light theme support | `picker-color-scheme.md` open question — premium ladder for NvChad `light` palette inverts lightness ordering | `docs/picker-color-scheme-light.md` |
| Overflow strategy in chip bar | ellipsize / wrap when chunks exceed input width; today truncated by `virt_text_pos = "overlay"` | `docs/chip-strip-overflow.md` |
| `{live}` / `{flags}` indicators as chip badges | re-introduce snacks's title-template indicators inside the chip bar | extension of `chip-strip-tier3.md` |
| Dynamic chip refresh on cword change | chips_bar re-renders mid-picker when context shifts (e.g. cword chip, branch chip) | new |
| workspace.nvim project / tab chip integration | first-class chips for tab scope + workspace name | new |
| Powerline arrow style | `chip-strip-tier3.md` non-pill style | extension of `picker-color-scheme.md` |
| Module rename `footer.lua` → `chips.lua` | pure naming cleanup; legacy back-compat alias | trivial |

## Sibling maps

- [`../../workspace.nvim/docs/MAP.md`](file:///Users/bytedance/code/neovim/plugins/workspace.nvim/docs/MAP.md) — workspace.nvim (project / session / tab manager, integrates as a router subtree + receives chrome via the global hook)
- [`~/.config/nvim/MAP.md`](file:///Users/bytedance/.config/nvim/MAP.md) — user-side meta-map covering nvim config + both plugins

## Legacy / archive

- [`RALPH_PROGRESS.md`](../RALPH_PROGRESS.md) — early iteration log; superseded by the Tier-3 / premium docs above
- Tier 2 chip strip (input title row injection) — removed in Tier 3 commit; `cfg.chips.position = "title"` still accepted as deprecated alias of `"top"` (one-time `vim.notify`)
