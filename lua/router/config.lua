local M = {}

M.defaults = {
  entry_command = "Router",
  entry_keymap = nil,

  -- File navigator entry. Registers `:<explore_command> [mode]` and the
  -- public `router.explore(opts)` API. mode ∈ "file"|"flat"|"dir"|"dir_flat";
  -- the in-picker `<M-t>` / `<C-r>` swap target/mode anyway, so a single
  -- entry usually suffices. Default name `Nav` avoids collision with
  -- netrw's `:Explore`. Set to nil/"" to skip command registration (the
  -- API still works).
  explore_command = "Nav",

  breadcrumb = true,
  breadcrumb_max_len = 80,

  list_cache_ttl = 60,
  preview_cache_ttl = 60,
  lazy_subtrees = false,

  builtin_subtrees = {
    "files", "search", "git", "lsp", "buffers",
    "clipboard", "diagnostics", "help", "utility",
  },

  subtree_overrides = {},

  keys = {
    action_menu  = "<C-a>",
    go_back      = "<C-h>",
    abort        = "<C-c>",      -- close the complete Router Session from any depth
    change_scope = "<M-s>",
    dive         = "<C-l>",
    -- Optional Normal-only tree directions. Set dive=false to reserve its
    -- modified key for query editing in Insert mode.
    normal_dive  = nil,
    normal_back  = nil,
    flat_toggle  = "<C-r>",
    preview_toggle   = "<C-p>",
    allocation_cycle = "<C-e>",
    preview_focus    = "<C-n>",
  },

  -- Picker backend. A table with pick(opts) is used directly (recommended
  -- for composition roots). "snacks" (default) drives Snacks.picker.pick;
  -- "volt" routes through the volt-picker.nvim plugin (volt-rendered) via
  -- router_adapter and now drives snacks's own row formatters (tree /
  -- lsp_symbol / git_status / diagnostics / …) so source coverage matches
  -- snacks. Nodes that depend on snacks-only opts (multi-select cb) fall
  -- back to snacks with a one-time vim.notify.
  --
  -- The library default stays "snacks" (the spec suite intercepts
  -- Snacks.picker.pick). Opt into volt in your router.setup() — and pair
  -- it with volt-safe keys (<C-o> / <C-]>) since <C-h> / <C-a> collide
  -- with insert-mode editing in volt's input buffer and are refused.
  -- See `picker-router-integration.md` for the full guide.
  backend = "snacks",

  -- Explicit, named overrides the renderer applies on top of every
  -- node's resulting picker opts. Use these instead of mutating
  -- snacks's user config when the override should *only* affect
  -- router-driven pickers; use Snacks.config.picker for global picker
  -- defaults that affect every snacks pick site.
  --
  -- Order of precedence in the renderer (lowest → highest):
  --   1. snacks defaults / per-source defaults / Snacks.config.picker
  --   2. cfg.default_layout / cfg.default_preview  ← router-only knobs
  --   3. node.layout / node.preview               ← per-node spec
  --   4. node.picker_opts                          ← per-node escape-hatch
  default_layout  = nil, -- string preset name OR snacks layout table
  default_preview = nil, -- boolean | string preset name | function

  -- Semantic picker presentation. Router owns this state and passes a
  -- complete normalized value to rendering backends. `list_render` controls
  -- content detail; `list_density` independently controls one-cell versus
  -- three-cell target rhythm so individual views can choose their shape.
  presentation = require("router.presentation").defaults,

  -- Built-in dir_peek preview backend selection (used by custom-item
  -- nodes whose items carry { dir = ... } / { path = ... }).
  preview = {
    command = "eza", -- "eza" | "tree" | "fd" | "builtin"
  },

  -- Footer slot rendering. Each `node.footer` may be a string (renders
  -- as a single neutral chunk), a chip list (`{ {icon?, label, value} }`,
  -- rendered per `style` below), or a function returning either form.
  -- Legacy name retained for back-compat; `cfg.chips.{style,chip_sep}`
  -- wins when set.
  footer = {
    style    = "pill",     -- "plain" | "bracket" | "pill"
    chip_sep = "  ",       -- spacing string between chips (pill / bracket)
  },

  -- Chip strip rendering (preferred). Same `style` / `chip_sep` knobs
  -- as `footer` plus a `position` field that says whether the chip
  -- list lives on the input window's bottom border (legacy "footer"
  -- placement) or its top border (the breadcrumb gets prepended as
  -- the leading chip in the latter case). Title placement frees the
  -- breadcrumb-vs-state-info tussle and gives the chip strip a wider
  -- horizontal lane.
  chips = {
    position = "top",      -- "top" | "footer" | "off"
    -- style / chip_sep intentionally unset here. The renderer falls
    -- back to `cfg.footer.{style,chip_sep}` when these are nil so
    -- existing setups that pinned `cfg.footer.style = "bracket"`
    -- continue to work unchanged.
  },

  -- Non-focusable action grammar rendered by capable backends. Compact mode
  -- shows keycaps only; labels remain available to expanded/help surfaces.
  hints = {
    placement = "bottom", -- "left" | "context" | "top" | "bottom" | "hidden"
    mode = "compact",     -- "compact" | "contextual"
    toggle_key = "<C-b>", -- compact suffixes ↔ right-aligned descriptions
    -- Render-neutral component contract. Router owns disclosure and action
    -- meaning; Volt, Workbench drawers, and future hosts only project it.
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

  -- Picker color preset. Affects only the chip-related groups and the
  -- optional Scope-2 selection / match groups; the Telescope-derived
  -- frame groups (Input/List/Preview bg / border / title) are
  -- identical between presets.
  --
  --   * "premium" (default, target) — modern layered scheme: chip bar
  --     lifted to `one_bg`, soft `nord_blue` pill accent, `one_bg3`
  --     value pill bg, softened cursor-line / match groups.
  --   * "classic" — original Tier 3 scheme: chip bar on `darker_black`,
  --     `blue` pills, hard cursor-line / match, kept for users who
  --     prefer the prior look or whose theme palette doesn't have
  --     `nord_blue`.
  theme = {
    preset = "premium",
  },

  -- Picker UI responsiveness. Snacks's default `show_delay` is 5000ms,
  -- which means the picker window doesn't appear until rg's first batch
  -- arrives — on big repos that's >=1s of visible lag. Lowering this
  -- makes the picker frame open almost instantly and rg results stream
  -- in asynchronously.
  picker_show_delay = 50,

  subtrees = {},
}

M.values = vim.deepcopy(M.defaults)
local view
local projected

function M.set_view(spec)
  view = spec
  projected = nil
end

local _title_deprecation_notified = false

function M.setup(user)
  projected = nil
  M.values = vim.tbl_deep_extend("force", M.defaults, user or {})
  M.values.presentation = require("router.presentation").resolve(
    M.values.presentation)
  -- Tier 2 → Tier 3 alias: `position = "title"` → `"top"`. One-time
  -- notify; see `docs/chip-strip-tier3.md`.
  if M.values.chips and M.values.chips.position == "title" then
    M.values.chips.position = "top"
    if not _title_deprecation_notified then
      _title_deprecation_notified = true
      vim.notify(
        "[router] cfg.chips.position = 'title' is deprecated; use 'top'. "
          .. "See docs/chip-strip-tier3.md.",
        vim.log.levels.WARN)
    end
  end
  return M.values
end

function M.get()
  if not view then return M.values end
  if not projected then
    projected = vim.tbl_deep_extend('force', vim.deepcopy(M.values), view.options or {})
    if view.decorate_backend then
      projected.backend = view.decorate_backend(require('router.backend').resolve(M.values.backend))
    end
  end
  return projected
end

return M
