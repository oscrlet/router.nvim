# router.nvim

A declarative picker router for Neovim — organize every
[snacks.nvim](https://github.com/folke/snacks.nvim) picker into one
navigable tree behind a single entry command.

## Preview

![Router root menu, dark](docs/demo-dark.png)

<details>
<summary>Light theme</summary>

![Router root menu, light](docs/demo-light.png)

</details>

Actual Router + Volt backend captures with Workbench's presentation/theme attached;
the default Snacks backend has its own appearance. [Capture notes](docs/PREVIEWS.md).

> An animated walkthrough can be recorded with `scripts/record_demo.sh`.

## Why router.nvim?

Snack.picker/telescope are powerful but **flat**: every action is its own
command and keymap, there's no shared navigation between them, no way to
step back after a wrong turn, and no single place to discover what exists.

router.nvim turns that pile of pickers into a **navigable tree**. One entry
command (`:Router`) opens a root menu; each choice pushes a frame, the
breadcrumb tracks your depth, and `<C-h>` walks back one level at a time.
Layers share a context, every node exposes an action menu, and third-party
plugins register their own subtrees — so the whole thing stays discoverable
instead of sprawling into hundreds of keymaps.

### Design: recursively pick everything

The guiding idea is **recursively pick everything**: every screen is just a
picker, and confirming an item either narrows the current list or dives into
the next picker — so navigating the tree and selecting a result are the same
gesture, all the way down.

router.nvim doesn't reimplement picking. It's an orchestration layer on top
of [snacks.nvim](https://github.com/folke/snacks.nvim)'s `picker` — reusing
its fuzzy matcher, sources, and previewers. It renders through snacks by
default, and can optionally reskin everything through a custom
[volt](https://github.com/nvzone/volt) UI (see [Backend](#backend-rendering)).

For an index of in-tree docs, see [`docs/MAP.md`](./docs/MAP.md).

## Features

- Declarative route tree: each node spec describes items, source,
  preview, on_confirm, actions.
- Stack-based navigation with `<C-h>` to go back; `<Esc>` closes the
  picker; `<C-a>` opens an action menu listing every node action.
- Snapshot / restore prompt input, cursor row, and multi-select across
  layers.
- Shared `ctx` table with namespacing helpers (`router.ctx.set/get/ns`).
- Third-party subtree registration: any plugin can drop in nodes under
  the `root` menu via `router.register_subtree(name, spec)`.
- Built-in subtrees covering files / grep (live grep + word) / search
  (scope→kind) / lsp / git / buffers / diagnostics / clipboard (yank ring) /
  utility (zoxide, notifications, all pickers) / help.

## Requirements

- Neovim 0.10+
- `folke/snacks.nvim` with `picker.enabled = true`
- `volt-picker.nvim` — **optional**, only for the volt rendering backend
  (see [Backend](#backend-rendering)). The default `snacks` backend needs
  nothing extra.

## Install

With lazy.nvim:

```lua
{
  "oscrlet/router.nvim",
  dependencies = { "folke/snacks.nvim" },
  lazy = false,
  config = function()
    -- If the host already configures Snacks, enable picker there instead.
    require("snacks").setup({ picker = { enabled = true } })
    require("router").setup({
      entry_command = "Router",
      entry_keymap  = "<leader><leader>",
    })
    require("router.subtrees").register_all()
  end,
}
```

For local development, point lazy at the checkout:

```lua
{
  dir = "~/code/neovim/plugins/router.nvim",
  ...
}
```

## Usage

The keys below describe the default **Snacks backend**. With Volt, configure
`go_back = "<C-o>"` and `action_menu = "<C-]>"` to avoid input-editing conflicts.
Host-specific ijkl or other navigation mappings are not Router defaults.

- `:Router` opens the root menu.
- `:Router <node_id>` opens a specific node directly.
- `<leader><leader>` (configurable via `entry_keymap`) opens root.
- Inside any picker:
  - `<CR>` confirm (route to next node, or run snacks default action
    when the leaf delegates to a snacks source).
  - `<C-h>` go back one level.
  - `<C-a>` open action menu for the current node.
  - `<Esc>` close picker.
  - Node-defined keys (declared in `node.actions`) fire their `run`
    callback and dispatch by `after`.

### File navigator

- `:Nav` opens the chip-scoped recursive-fuzzy file navigator
  (`files_explore`, scope = cwd by default).
- `:Nav flat` / `:Nav dir` / `:Nav dir_flat` open the other twins —
  file/dir × recursive/flat. In-picker `<M-t>` swaps target (file ↔
  dir); `<C-r>` swaps mode (recursive ↔ flat); `<C-l>` dives into the
  selected item's directory (each segment becomes its own breadcrumb
  frame, scope narrowed per level); `<C-o>` walks back one level.
- `router.explore({ target, mode, scope, chip })` — programmatic API
  (e.g. for keymaps): `target ∈ {file,dir}` default `file`,
  `mode ∈ {recursive,flat}` default `recursive`, `scope` default
  `{cwd}`. `router.reveal()` opens the flat navigator on the current
  buffer's directory.

## Defining a subtree

```lua
return {
  parent = "root",
  entry  = { id = "myplugin", label = "My Plugin" },
  nodes = {
    myplugin = {
      title = "My Plugin",
      items = {
        { id = "thing", label = "Do thing" },
      },
      on_confirm = function(item, ctx)
        if item.id == "thing" then return "myplugin_thing" end
      end,
    },
    myplugin_thing = {
      title = "Pick a thing",
      source = "files",                   -- snacks source passthrough
      picker_opts = { dirs = { "/etc" } },
      actions = {
        {
          key = "<C-y>", desc = "Yank path",
          run = function(item) vim.fn.setreg("+", item.file) end,
          after = "stay",
        },
      },
    },
  },
}
```

Register at setup time:

```lua
require("router").register_subtree("myplugin", require("myplugin.subtree"))
```

### Search scopes with the Volt backend

A node with `scopeable = true` can provide `scopes = { { id = "node_id", label = "Scope name" }, ... }`. The scope menu opens the target node with the current prompt. Back restores the parent query and selected item ID. Set the child’s `parent_scope` to the parent node ID to pop that frame when selected. Omit `scopes` for directory selection. A node can provide a ranked, cancellable result source via `picker_opts.live_finder(pattern, publish)` and a per-view hint preference via `picker_opts.hints`. Rows with `disabled = true` remain readable in the preview.

## Registering a source (`register_source`)

For one-off entries you don't want to hand-build a node/subtree for,
`register_source` is a declarative shortcut. It infers what you mean
from the spec and wires the node plus an Everything-palette entry for
you. Two kinds:

**Operation** — runs a function (give it `run`):

```lua
local router = require("router")

router.register_source({
  id    = "reload_config",
  label = "Reload config",
  run   = function() vim.cmd("source $MYVIMRC") end,
  key   = "<leader>rr",          -- optional keymap
})
```

**Search** — a picker over **your** items (give it `items`):

```lua
router.register_source({
  id      = "recent_notes",
  label   = "Recent notes",
  builtin = "files",             -- presentation type (see table below)
  items   = {                    -- content is ALWAYS yours to supply
    { file = "~/notes/todo.md" },
    { file = "~/notes/ideas.md" },
  },
  -- on_select defaults from the builtin (here: edit the file)
})
```

Open it from the `:Router` palette (fuzzy-find `recent notes`), or bind
a key with `key = "<leader>n"`.

### `builtin` — presentation types

`builtin` only decides **how items are rendered, previewed, and
confirmed** — it never fetches data. You always pass `items`. Each
builtin reuses an implemented snacks source's row formatter:

| `builtin` | item shape | preview | default `on_select` |
|-----------|------------|---------|---------------------|
| `files` | `{ file }` | file | edit the file |
| `grep` | `{ file, pos = {lnum, col} }` | file+line | jump to position |
| `dirs` | `{ dir }` | dir | `cd` into it |
| `lines` | `{ file, pos }` | file+line | jump |
| `diagnostics` | `{ file, pos, … }` | file+line | jump |
| `symbols` | `{ file, pos, … }` | file+line | jump |
| `marks` | `{ file, pos, … }` | file+line | jump |
| `item` (default) | `{ label }` | — | **required** (no default) |

### Spec reference

| field | kind | meaning |
|-------|------|---------|
| `id` | both | unique node id (collides → warns, skips) |
| `label` | both | palette label |
| `run` | operation | function to execute on confirm |
| `items` | search | your content (list of item tables) |
| `builtin` | search | presentation type (default `item`) |
| `on_select` | search | confirm handler; defaults from `builtin` |
| `preview` | search | override the builtin preview (`false` to disable) |
| `title` | search | picker title (defaults to `label`) |
| `multi_select`, `actions` | search | passthrough to the node |
| `key` | both | optional keymap(s) — string or list |
| `palette` | both | show in the Everything palette (default `true`) |

`register_source` is a thin layer over `register_node` + the palette;
anything it can't express, drop down to a full node/subtree spec.

## Walkthrough

Press `<leader><leader>` (or `:Router`) and you land on the root menu —
one row per registered subtree:

```
Router > root
> files          Files
  search         Search
  git            Git
  lsp            LSP
  buffers        Buffers
  diagnostics    Diagnostics
  clipboard      Clipboard
  utility        Utility
  help           Help
```

Selecting `search` pushes a frame and replaces the picker with the
search **scope** menu. The breadcrumb in the title reflects depth:

```
Router > root > search
> cwd            current working dir
  buffer_dir     directory of current buffer
  git_root       enclosing git repo
  pick_dir       prompt for one directory
  pick_dirs      prompt for multiple
```

Pick `git_root` and the next frame asks for the **kind**:

```
Router > root > search > kind
> grep           live grep across resolved dirs
  find           find files
  symbol         lsp_workspace_symbols
```

Pick `grep` and you finally land on a real `snacks.picker` `grep`
window with `dirs = { <git root> }` already wired in. `<CR>` opens the
match; `<C-h>` walks back one frame at a time (kind → scope → root);
`<Esc>` closes the picker; `<C-a>` opens the action menu for whichever
node you are currently in.

Other paths worth trying:

- `root → utility → zoxide` — picks a zoxide directory and `cd`s into it.
- `root → clipboard` — yank history with a live preview pane; `<C-d>`
  drops an entry from disk.
- `root → lsp → code_action` / `rename` — direct LSP dispatch (no
  picker).
- `:Router files_oldfiles` — open a leaf node by id.

Spec summary:

- Walkthrough audit: `nvim --headless -u NONE … -c 'luafile
  test/walkthrough.lua'` writes 318 pass / 0 fail to
  `/tmp/router_walkthrough.out`.
- Plenary specs: `:PlenaryBustedDirectory test/spec/` runs the unit
  suite for `stack` / `ctx` / `handle_after` (24 cases).

## Configuration

```lua
require("router").setup({
  entry_command       = "Router",
  entry_keymap        = "<leader><leader>",
  -- File navigator entry. Registers `:<explore_command> [mode]` and the
  -- public `router.explore(opts)` API. mode ∈ file|flat|dir|dir_flat;
  -- in-picker <M-t> / <C-r> swap target/mode so a single entry suffices.
  -- Set to nil/"" to skip command registration (the API still works).
  -- Default name `Nav` avoids collision with netrw's `:Explore`.
  explore_command     = "Nav",
  breadcrumb          = true,
  breadcrumb_max_len  = 80,
  list_cache_ttl      = 60,
  preview_cache_ttl   = 60,
  lazy_subtrees       = false,        -- defer subtree require() until first :Router
  builtin_subtrees    = {  -- subset to enable; default is all
    "files", "search", "git", "lsp", "buffers",
    "clipboard", "diagnostics", "help", "utility",
  },
  -- Rendering backend. Prefer injecting an object with pick(opts) from the
  -- application composition root. "snacks" and "volt" remain compatible.
  backend             = "snacks",     -- backend object | registered name
  keys = {
    action_menu = "<C-a>",
    go_back     = "<C-h>",
    abort       = "<C-c>",    -- close the complete Router Session from any depth
    preview_toggle   = "<C-p>", -- show/hide Preview (or switch page when narrow)
    allocation_cycle = "<C-e>", -- list → balanced → preview allocation
    preview_focus    = "<C-n>", -- move focus between List and Preview
  },
  snacks = {
    layout = { preset = "default" },
  },
  -- Preview command preference for the built-in dir_peek (used by
  -- custom-item nodes whose items carry { dir = ... } / { path = ... } —
  -- e.g. zoxide). Falls through eza → tree → fd → builtin readdir.
  preview = {
    command = "eza",          -- "eza" | "tree" | "fd" | "builtin"
  },
  -- Router owns this semantic state; capable backends only project it.
  presentation = {
    preview = { available = true, visible = true },
    allocation = "balanced", -- "list" | "balanced" | "preview"
    list_render = "normal",  -- "normal" | "compact"
    list_density = "comfortable", -- "comfortable" (3 cells) | "compact" (1 cell)
    focus = "list",          -- "list" | "preview"
  },
  -- Chip strip rendering. The node spec field `footer` accepts a
  -- string, a chip list (`{ {icon?, label?, value?} }`), or a
  -- function returning either — see "Chip strip" below. `style`
  -- controls how chip lists render:
  --
  --   * "pill"     nerd-font half-circle capsules, two-tone hi
  --   * "bracket"  `[ icon label: value ]` segments, font-free
  --   * "plain"    single-line concatenation, no hi groups
  --
  -- `cfg.chips.position` says where the chip strip lives:
  --
  --   * "top"      (default, target — Tier 3) dedicated 1-row window
  --                ABOVE the input window. Modeled after Raycast /
  --                Linear Cmd-K. Breadcrumb is auto-prepended as the
  --                leading chip. Renders via extmark virt_text — does
  --                not touch the input title template.
  --                See `docs/chip-strip-tier3.md` for the design.
  --   * "footer"   input window's BOTTOM border (legacy). Breadcrumb
  --                stays in the title slot via the original snacks
  --                template.
  --   * "off"      no chip strip
  --
  --   * "title"    DEPRECATED. Aliases to "top" with a one-time
  --                notify. Was Tier 2's input-title-row placement;
  --                superseded because the snacks update_titles path
  --                forces NBSP padding and FloatTitle winhighlight
  --                gymnastics that we no longer need with our own row.
  chips = {
    position = "top",   -- "top" | "footer" | "off"
    -- style / chip_sep: unset → inherit from cfg.footer
  },
  footer = {
    style    = "pill",
    chip_sep = "  ",
  },
  -- Picker color preset. "premium" = modern soft layered scheme,
  -- "classic" = original Tier 3 look. See "Theme integration" below.
  theme = {
    preset = "premium",   -- "premium" | "classic"
  },
  -- Picker UI responsiveness (milliseconds before the picker window is
  -- allowed to render). See "Picker responsiveness" below.
  picker_show_delay = 50,
})
```

### Picker presentation

Presentation is navigation state, not backend-local window state. Router
normalizes it in the order `setup config < node spec < open override < restored
frame snapshot`, stores the resolved value on the active frame, and restores it
with Back. The renderer then intersects `preview.available` with the node's
actual preview capability before handing a complete projection to the backend.

The default Volt interaction is `<C-p>` for Preview visibility/page switching,
`<C-e>` for allocation, and `<C-n>` for List/Preview focus. On a constrained
single-region layout, allocation does not change and Preview is shown as a body
page; on a dual layout all three actions are available. Hint content is derived
from this same state, so unavailable or currently meaningless actions are not
advertised. Nodes may provide a partial `presentation` table, and callers may
provide a temporary `overrides.presentation` to `router.open()`.

`presentation.form` selects the reusable physical envelope while leaving
navigation semantics unchanged. `"overlay"` is the default centered
Picker/Preview composition. `"drawer"` keeps one body region, attaches the
envelope to the right edge, and removes the Overlay-only breathing row between
its three-row Query header and body. Form is frame-owned state, so Back and a
restored snapshot reopen the same presentation.

`presentation.list_render` and `presentation.list_density` are independent.
The former chooses rich versus shortened formatter output; the latter chooses
the target's physical grid rhythm. `comfortable` uses a three-cell selection
block for command/tool menus, while `compact` uses one cell for tree and Git
views. Both are ordinary per-node presentation fields and survive in-place
navigation and Back like the form itself.

```lua
router.open("tools", nil, nil, {
  presentation = {
    form = "drawer",
    preview = { available = false, visible = false },
    list_density = "comfortable",
  },
  picker_opts = { width = 43, height = vim.o.lines - 1 },
})
```

### Reusable Hint component

Router owns Hint disclosure and action meaning independently from any picker
backend. `require("router.hints")` exposes `normalize(spec)`, `layout(spec,
state)`, and `cycle(state, spec)` so a Drawer, terminal panel, or future Router
form can project the same `hidden → compact → expanded` grammar.

```lua
require("router").setup({
  hints = {
    placement = "left",
    toggle_key = "<C-b>",
    component = {
      form = "rail",
      modifier = "CTRL",
      states = { "hidden", "compact", "expanded" },
      gap = 2,
      icon_rows = 3,
      cell_aspect = 2.0,
      body_padding = 1,
      divider = true,
      key_style = "ctrl_suffix",
      label_align = "left",
      expand_direction = "left",
      min_body_width = 24,
    },
  },
})
```

Compact renders only key suffixes; Expanded adds the effect labels to the
left while keeping the suffix column and host geometry fixed. The modifier
Header remains compact in both visible states. Renderers may override any
field for another form, but must preserve Hidden as the default and degrade
Expanded before covering the host's minimum body width.

### Backend (rendering)

Router accepts a backend object directly. This is the recommended form for
applications that compose Router with a picker implementation:

```lua
local picker_backend = {
  name = "my-picker",
  pick = function(opts)
    return require("my-picker").open(opts)
  end,
}

require("router").setup({ backend = picker_backend })
```

Named backends can also be registered before setup:

```lua
local router = require("router")
router.register_backend("my-picker", picker_backend)
router.setup({ backend = "my-picker" })
```

`pick(opts)` receives the same Snacks-shaped public picker specification that
Router's renderer produces. Router also keeps two string backends for backward
compatibility:

Backends may additionally implement these optional capabilities:

| Capability | Contract | Missing / return behavior |
| --- | --- | --- |
| `is_alive()` | Return `true` when an existing picker view can be reused. | Missing, `nil`, or `false` selects a fresh container. |
| `abort()` | Tear down the backend's active view synchronously. | Missing is a no-op; Router still resets stack/context and restores its origin. |
| `apply_narrow(spec)` | Apply `spec.subset` in place; `spec` also carries `from_id`, `status`, `snapshot`, and `frame_ctx`. Return non-`nil` when applied. | Missing or `nil` leaves the narrowed Router frame recorded and emits an unavailable notification. |
| `open_menu(parent_id, spec)` | Open a transient menu and return its view id/handle. | Missing or `nil` leaves the parent intact and emits an unavailable notification. |
| `open_source(name)` | Handle a backend-specific source directly and return `true`; return `nil`/`false` to decline it. | Missing or declined falls through to ordinary `pick({ source = name })`. |

Router never locates a concrete picker from its core navigation or tree
modules. An unknown string backend is an error during `setup`, so misspellings
cannot silently select Snacks.

- **`snacks`** (default) — drives `Snacks.picker.pick` directly. This is the
  whole dependency; **`volt-picker.nvim` is not required**.
- **`volt`** — routes through
  [volt-picker.nvim](https://github.com/oscrlet/volt-picker.nvim) for the
  fully-styled floating UI. Opt in at setup:

  ```lua
  require("router").setup({
    backend = "volt",
    keys    = { go_back = "<C-o>", action_menu = "<C-]>" },
  })
  ```

  Pair it with volt-safe keys — `<C-h>` / `<C-a>` collide with insert-mode
  editing in volt's input buffer and are refused. Nodes that need
  snacks-only features (e.g. multi-select callbacks) fall back to the
  `snacks` backend with a one-time notification, so the switch is always
  safe to flip.

### Picker responsiveness

`cfg.picker_show_delay` controls how long Snacks waits before showing
the picker window after `Snacks.picker.pick` is invoked. Snacks's own
default is `5000` ms — the picker frame stays hidden until either the
delay elapses or the first batch of results arrives, which on big repos
means visible lag for live grep / grep_word sources. Router lowers it
to `50` ms by default and applies the override globally via the
`Snacks.picker.pick` hook in `router.chrome`, so every picker —
router-driven, `:TabFind` / `:TabGrep` from `workspace.nvim`, or a
direct `Snacks.picker.*` call — opens its frame almost instantly while
results stream in asynchronously. The injection is independent of
`cfg.theme.preset` (this is a perf knob, not a color knob), and an
explicit `show_delay` on the opts passed to `Snacks.picker.pick` is
preserved as-is. Set `picker_show_delay = nil` to restore Snacks's
default behavior.


`cfg.theme.preset` toggles the picker color scheme. `"premium"` (default)
lifts the chip bar to `one_bg`, paints pills with a soft `nord_blue`
accent on a `one_bg3` neutral, and softens cursor-line / fuzzy-match
groups. It also empties the input window's title row (the chip bar
already carries the breadcrumb, so the title slot would just duplicate
it) and drops the cursor-word chip from grep / LSP / symbol leaves (the
chip bar's breadcrumb + state chips read as the source of truth, and
the live `<cword>` chip churns on every cursor move). Premium also
suppresses the input title's `{live}` indicator (the live-mode nerd
icon that bleeds through when the title is empty) and trims the input
statuscolumn down to just the prompt icon (snacks's default prepends
the active pattern in `SnacksPickerInputSearch` for pre-filled sources
like `grep_word`). An explicit `node.force_title` (e.g. the action
menu's "Narrowed (N)" transient mode) still wins over all premium
chrome overrides — empty-title, `{live}` suppression, and the
statuscolumn trim are skipped when `force_title` is set. Under premium,
the chrome cleanup is also applied globally to pickers opened OUTSIDE
router (workspace.nvim's `:TabFind` / `:TabGrep` / etc., direct
`Snacks.picker.*` calls) via a `Snacks.picker.pick` wrapper, so the
look stays consistent across the editor. When premium is paired with
`cfg.chips.position = "top"` (the default), the same global hook also
opens the chip bar for non-router pickers with a default chip set
(humanized `Source` header chip + `cwd`), so workspace.nvim and direct
snacks calls get the same top tag strip as router-routed pickers. `"classic"` keeps the
original Tier 3 look (chip bar on `darker_black`, `blue` pills, hard
cursor-line / match, breadcrumb-bearing title, cword chip present) —
pick it if your theme palette doesn't define `nord_blue` or you
preferred the prior look.

### Chip strip

Every source-backed leaf surfaces per-node state on a chip strip — a
row of pill-shaped tags carrying things like the active search query,
cwd scope, mode marker, git branch, or count.

The strip's default placement (`cfg.chips.position = "top"`, target —
Tier 3, see `docs/chip-strip-tier3.md`) is a dedicated 1-row window
sitting ABOVE the input window:

```
┌──────────────────────────────────────────────────────┐
│   root > files     cwd  ~/code     ← chips_bar     │
├──────────────────────────────────────────────────────┤
│ > query                                              │
├──────────────────┬───────────────────────────────────┤
│ list             │ preview                           │
└──────────────────┴───────────────────────────────────┘
```

This matches how modern command palettes (Raycast, Linear Cmd-K,
Spotlight) separate location/state context from the query input.

Switch to `"footer"` to pin chips to the input window's bottom border
instead, or `"off"` to disable the strip entirely. `"title"` (Tier 2's
input-title-row placement) is accepted as a deprecated alias of
`"top"` for one release.

Chip definitions are declared on each node spec via the `footer` field
(legacy name retained for back-compat):

```lua
{
  title  = "Search: grep",
  source = "grep",
  -- chip list (or a function returning one); icon/label/value are all
  -- optional individually so a "mode marker" chip (label only) and a
  -- "count" chip (value only) compose alongside full label+value chips
  footer = function(ctx)
    local f = require("router.footer")
    return {
      f.scope(ctx),     -- "scope: git_root", omitted when not set
      f.cwd(),          -- "cwd: ~"
    }
  end,
}
```

Reusable builders in `lua/router/footer.lua`:

| builder      | chip                                |
|--------------|-------------------------------------|
| `cwd()`      | the current working directory       |
| `cword()`    | the cursor word, omitted when empty |
| `mode(lbl)`  | a mode marker (label only)          |
| `count(l,v)` | a count chip (label + value)        |
| `scope(ctx)` | `ctx.search.scope` when set         |
| `branch()`   | git branch (cached 5s, omits if not in a repo) |
| `repo()`     | git repo basename (cached 5s)       |
| `breadcrumb(s)` | the leading location chip (handled automatically when `cfg.chips.position = "title"`); rarely called directly |

All chips — breadcrumb included — share the `RouterFooterChip*` hi
family (blue body, row-bg caps, mask trailing-pad). The breadcrumb
chip carries a `_kind = "breadcrumb"` discriminator on the spec for
back-compat, but the renderer no longer special-cases it; the strip
reads as a single visual row.

To replace the node default at a specific call site, deep-merge through
`router.open(id, nil, nil, { picker_opts = { win = { input = { footer = … } } } })`
when chips live in the footer; for `"top"` placement, set
`picker_opts.win.chips_bar.virt = your_chunks` (the chips_bar window's
extmark renderer reads this override before falling back to the
node-built chunks — see `docs/chip-strip-tier3.md`).

### `:Router <node-id>` arg handling

The entry command trims surrounding whitespace from its argument so
keymaps written as `<cmd> Router foo <CR>` (with stray spaces around
`<cmd>` / `<CR>`) resolve correctly. Empty arg defaults to `root`.

## Theme integration

### Workbench composition and reusable forms

Router owns route state, Back/restore, presentation state and reusable physical
forms; Workbench supplies theme, layout policy and surface coordination. Neither
Workbench nor Workspace is required for standalone Router.

Configure Router once, then call Workbench setup with `integrations.router=true`.
Workbench uses `router.attach_view(id, spec)` to attach its policy to **all**
Router entries, including direct commands and nested navigation. Do not copy
Workbench presentation tables into individual nodes or call Router setup again.
`attach_view` returns a detach callback.

`require("router.forms")` provides `floating(opts)`, `is_alive(handle)`,
`destroy(handle, reason)` for Volt-backed standalone menus, and `open(opts)` for
an embedded list with a caller-provided `container`. Embedded forms do not own
business actions or application theme; their caller owns the parent lifetime.

See [dependency and license notes](DEPENDENCIES.md). Workbench itself currently
has no published remote; install that optional integration from a local checkout.

### Optional Base46 adapter

`router.theme.base46.apply()` maps the active NvChad `base_30` palette
to every `SnacksPicker*` highlight group. Opt in from your theme
post-hook:

```lua
require("router.theme.base46").apply()
```

Returns `false` if `base46` is not on the runtime path.

## Special Thanks

- [folke/snacks.nvim](https://github.com/folke/snacks.nvim) — its `picker`
  is the backend every router node renders through (fuzzy matcher, sources,
  previewers).
- [nvzone/volt](https://github.com/nvzone/volt) — the floating-window +
  extmark rendering toolkit powering the custom picker UI.
- [NvChad/base46](https://github.com/NvChad/base46) — the highlight system
  the picker theming derives its colors from.

## License

[MIT](LICENSE) for this repository's code. External dependencies retain their
own licenses, including Apache-2.0 for Snacks and GPL-3.0 for optional Volt.
See [DEPENDENCIES.md](DEPENDENCIES.md) before distributing a combined bundle.
