local M = {}

local function format_item(item)
  if type(item.display) == "function" then
    local ok, out = pcall(item.display, item)
    if ok and out then return out end
  end
  -- Use no explicit highlight group so the row inherits the list
  -- window's Normal mapping (SnacksPickerList). Using "Normal" here
  -- forces nvim's global Normal bg onto each item, which differs from
  -- the picker's list bg and paints visible rectangles per row.
  if type(item.display) == "string" then return { { item.display } } end
  local label = item.label or item.text or item.id or tostring(item)
  return { { label } }
end

local function resolve_title(node, ctx, breadcrumb)
  -- An explicit force_title bypasses the breadcrumb. Used by callers
  -- that open the same node in a transient mode (e.g. the action
  -- menu's "Pick from current" → "Narrowed (N)") and want the title
  -- to reflect that context rather than the stack path.
  if node.force_title then return node.force_title end
  if breadcrumb and #breadcrumb > 0 then return breadcrumb end
  if type(node.title) == "function" then
    local ok, t = pcall(node.title, ctx)
    if ok and t then return t end
  end
  return node.title or node._id or "Router"
end

--- Resolve `node.footer` to its raw value (string | chip[] | nil).
--- The renderer post-processes this through `theme.footer.render` so
--- callers don't pre-shape per-style chunks; chip lists, plain
--- strings, and a function returning either form all flow through
--- the same pipeline.
---@param node table
---@param ctx table
---@return string|table|nil
local function resolve_footer(node, ctx)
  local f = node.footer
  if type(f) == "function" then
    local ok, out = pcall(f, ctx)
    if not ok then return nil end
    f = out
  end
  if type(f) == "string" then
    if f == "" then return nil end
    return f
  end
  if type(f) == "table" and #f > 0 then return f end
  return nil
end

-- items() result cache: { [node_id] = { items, expires_at } }
local items_cache = {}

local function resolve_items(node, ctx)
  local items = node.items
  if type(items) ~= "function" then return items end

  local cfg = require("router.config").get()
  local ttl = node.list_cache_ttl
  if ttl == nil then ttl = cfg.list_cache_ttl end
  if node.cache == false then ttl = 0 end

  if ttl and ttl > 0 then
    local hit = items_cache[node._id]
    if hit and hit.expires_at > vim.uv.now() then
      return hit.items
    end
  end

  local ok, out = pcall(items, ctx)
  if not ok then
    vim.notify(("[router] items() error in %s: %s"):format(node._id, out),
      vim.log.levels.ERROR)
    return {}
  end
  out = out or {}

  if ttl and ttl > 0 then
    items_cache[node._id] = {
      items      = out,
      expires_at = vim.uv.now() + ttl * 1000,
    }
  end
  return out
end

local function invalidate_items_cache(node_id)
  if node_id then items_cache[node_id] = nil
  else items_cache = {} end
end

local function safe_call(fn, ...)
  if type(fn) ~= "function" then return nil end
  local ok, ret = pcall(fn, ...)
  if not ok then
    vim.notify("[router] " .. tostring(ret), vim.log.levels.ERROR)
    return nil
  end
  return ret
end

function M.snapshot(picker)
  if not picker then return nil end
  local snap = {}
  if picker.input and picker.input.get then
    local ok, v = pcall(picker.input.get, picker.input)
    if ok then snap.prompt = v end
  end
  if picker.list and picker.list.cursor then
    snap.cursor = picker.list.cursor
  end
  if picker.selected then
    local ok, v = pcall(picker.selected, picker, { fallback = false })
    if ok then snap.selected = v end
  end
  return snap
end

local function restore_snapshot(picker, snapshot)
  if not snapshot or not picker or not picker.list then return end
  vim.schedule(function()
    if snapshot.cursor then
      local list = picker.list
      if type(list.goto) == "function" then
        pcall(list.goto, list, snapshot.cursor)
      elseif type(list._move) == "function" then
        pcall(list._move, list, snapshot.cursor, true)
      end
    end
    if snapshot.selected and #snapshot.selected > 0 then
      local list = picker.list
      if type(list.set_selected) == "function" then
        pcall(list.set_selected, list, snapshot.selected)
      end
    end
  end)
end

-- Resolve a dive from the selected item and re-open the FLAT navigator
-- scoped to the target directory. Multi-chip v2: each descended segment
-- pushes its own frame (one chip per level, scope narrowed to that level),
-- so <C-o> walks back one level at a time and the breadcrumb shows each
-- segment as a separate chip — never joined with " > ", never absolute.
function M._dive(item_or_path, router)
  local Explore = require("router.explore")
  local item = type(item_or_path) == "string"
    and { file = item_or_path } or item_or_path
  -- scope fallback to cwd (matches tree/explore.lua's scope_dirs default), so
  -- chips are computed relative to cwd rather than "/" when ctx.nav.scope
  -- was never initialized (e.g. raw `router.open("files_explore")` entries).
  local scope = (router.ctx.nav and router.ctx.nav.scope and router.ctx.nav.scope[1])
                or vim.uv.cwd() or "/"
  local r = Explore.dive_segments(item, scope)
  if not r then router.open(router.current_node_id()); return end
  -- Target-aware twin: stay in the user's mode (dir <-> file).
  local target_node = (router.ctx.nav and router.ctx.nav.target == "dir")
    and "dirs_explore_flat" or "files_explore_flat"
  local stack = require("router.stack")
  -- Push one frame per intermediate segment (silent, no render). Each frame's
  -- ctx_snapshot pins the scope to that intermediate dir; the segment name is
  -- stored as `label` (which REPLACES the node title in the breadcrumb) so
  -- intermediate frames render as plain "a > b > …" instead of repeating
  -- "Explore (flat)" between each segment. go_back preserves this label via
  -- init.lua's prev.label handoff.
  local cum = scope
  for i = 1, #r.chips - 1 do
    cum = (cum == "/" and "" or cum) .. "/" .. r.chips[i]
    local nav_i = vim.deepcopy(router.ctx.nav or {})
    nav_i.scope = { cum }
    nav_i.mode  = "flat"
    router.ctx.nav = nav_i
    stack.push(target_node, router.ctx, nil, r.chips[i])
  end
  -- Final frame: real open, renders the picker. Use breadcrumb_label to
  -- override the node title with the leaf segment — same reason as above
  -- (no repeated "Explore (flat)" between segments).
  local nav = vim.deepcopy(router.ctx.nav or {})
  nav.scope = { r.dir }
  nav.mode  = "flat"
  router.open(target_node, { nav = nav }, { prompt = "" },
    { breadcrumb_label = r.chips[#r.chips] })
end

function M._build_actions(node, node_id, router)
  local cfg = require("router.config").get()
  local keys_cfg = cfg.keys or {}

  local actions = {
    router_go_back = function(picker)
      router.update_picker_snapshot(M.snapshot(picker))
      router.go_back()
    end,
    router_abort = function(picker)
      pcall(picker.close, picker)
      router.abort()
    end,
  }

  if node.on_confirm then
    actions.confirm = function(picker, item)
      if item and item.disabled then return end
      router.update_picker_snapshot(M.snapshot(picker))
      local next_id = safe_call(node.on_confirm, item, router.ctx)
      if next_id then
        -- Navigation: skip close so the picker session stays alive; the
        -- follow-up router.open routes through update_session in place
        -- (no flicker). iter BL — was: picker:close() then router.open.
        router.open(next_id)
      else
        -- Leaf confirm (no navigation target): tear down the picker.
        -- On volt, picker.close is the session's teardown fn threaded
        -- through stub_picker in backend.translate.
        picker:close()
      end
    end
  end

  local mode = { "i", "n" }
  local keys = {
    [keys_cfg.go_back or "<C-h>"] = { "router_go_back", mode = mode },
  }
  if keys_cfg.abort and keys_cfg.abort ~= "" then
    keys[keys_cfg.abort] = { "router_abort", mode = mode }
  end

  -- Router-only sibling metadata for keys (NOT inside keys[a.key], because
  -- snacks's win.map passes the whole key spec to vim.keymap.set, which
  -- strictly rejects unknown opts). backend.translate reads it from
  -- opts._router_key_meta to thread `after`/`bulk` to the volt backend.
  local key_meta = {}
  if node.actions then
    for i, action in ipairs(node.actions) do
      if action.key then
        local name = "router_node_action_" .. tostring(i)
        local a = action
        actions[name] = function(picker)
          local item
          if a.bulk and type(picker.selected) == "function" then
            item = picker:selected({ fallback = true })
          else
            item = picker:current()
          end
          router.update_picker_snapshot(M.snapshot(picker))
          safe_call(a.run, item, router.ctx)
          router.handle_after(a.after, node_id, picker)
        end
        -- desc travels with the keymap so backends that build their own
        -- action menu from win.input.keys (volt) can show a label instead
        -- of the internal action name.
        keys[a.key] = { name, mode = mode, desc = a.desc }
        key_meta[a.key] = { after = a.after, bulk = a.bulk }
      end
    end
  end

  -- Action menu is always available — even when the node has no custom
  -- actions, the menu still offers "Pick from current" for re-picking
  -- the post-fuzzy subset.
  actions.router_action_menu = function(picker)
    local item = picker:current()
    -- Snapshot the filtered (post-fuzzy) item set so the action menu
    -- can offer "Pick from current" without re-running the source.
    local filtered = nil
    if type(picker.items) == "function" then
      local ok, out = pcall(picker.items, picker)
      if ok and type(out) == "table" then filtered = out end
    end
    local snap = M.snapshot(picker)
    router.update_picker_snapshot(snap)
    -- Volt's bridge picker carries its effective action list (router node
    -- actions OR the volt picker's default file actions for action-less
    -- nodes) as `node_actions`; snacks pickers don't, so fall back to the
    -- node's own actions.
    local acts = (type(picker) == "table" and type(picker.node_actions) == "table")
      and picker.node_actions or node.actions or {}
    M.show_action_menu(acts, item, node_id, router, filtered, snap and snap.prompt)
  end
  keys[keys_cfg.action_menu or "<C-a>"] = { "router_action_menu", mode = mode }

  if node.scopeable then
    actions.router_change_scope = function(picker)
      router.update_picker_snapshot(M.snapshot(picker))
      M.show_scope_menu(node_id, router)
    end
    keys[keys_cfg.change_scope or "<M-s>"] =
      { "router_change_scope", mode = mode, desc = "Change scope" }
  end

  if node.diveable then
    actions.router_dive = function(picker)
      local item = picker:current()
      router.update_picker_snapshot(M.snapshot(picker))
      M._dive(item or {}, router)
    end
    if keys_cfg.dive ~= false then
      keys[keys_cfg.dive or "<C-l>"] =
        { "router_dive", mode = mode, desc = "Dive into directory" }
    end
    if keys_cfg.normal_dive then
      keys[keys_cfg.normal_dive] = { 'router_dive', mode = 'n', desc = 'Dive into directory' }
    end
    if keys_cfg.normal_back then
      keys[keys_cfg.normal_back] = { 'router_go_back', mode = 'n', desc = 'Parent directory' }
    end
  end

  return actions, keys, key_meta
end

-- 阶段2 RC-2.3: only the snacks backend needs Snacks.picker. Menus now run
-- through navigate{kind="menu"} → picker.new_menu (styled volt session; falls
-- back to picker.new_subpicker overlay if absent) and the main
-- render routes through backend.pick, which picks the configured backend. So
-- a Snacks guard must only fire under backend="snacks"; under volt (snacks
-- unloaded) it would wrongly block action/scope menus and the picker itself.
local function snacks_backend_unavailable()
  local cfg = require("router.config").get()
  if (cfg and cfg.backend) ~= "snacks" then return false end
  local Snacks = _G.Snacks or (pcall(require, "snacks") and require("snacks"))
  return not (Snacks and Snacks.picker)
end

function M.show_action_menu(node_actions, parent_item, parent_node_id,
                            router, filtered_items, query)
  if snacks_backend_unavailable() then
    vim.notify("[router] snacks.picker not available", vim.log.levels.ERROR)
    return
  end

  query = query or ""
  local items = {}

  -- Built-in: re-pick over the post-fuzzy subset as a deeper layer whose
  -- breadcrumb chip is the query that produced it. Only meaningful when a
  -- query is active — an empty query hasn't narrowed anything.
  if filtered_items and #filtered_items > 0 and query ~= "" then
    local desc = ("Pick from current (%d items)"):format(#filtered_items)
    table.insert(items, {
      idx      = 0,
      key      = "",
      desc     = desc,
      text     = desc,
      _builtin = "pick_from_current",
    })
  end

  for i, a in ipairs(node_actions or {}) do
    local desc = a.desc or a.key or ("action " .. i)
    table.insert(items, {
      idx     = i,
      key     = a.key or "",
      desc    = desc,
      text    = (a.key or "") .. " " .. desc,
      action  = a,
    })
  end

  -- Built-in: change the directory scope of a scopeable node. Re-opens the
  -- node scoped to the chosen dirs as a chipped layer (see show_scope_menu).
  local parent_node = require("router")._internal.tree.get(parent_node_id) or {}
  if type(parent_node.on_confirm) == "function" then
    table.insert(items, 1, {
      idx      = -2,
      key      = "<CR>",
      desc     = "Open selected",
      text     = "Open selected",
      _builtin = "confirm",
    })
  end
  if parent_node.scopeable then
    table.insert(items, {
      idx      = -1,
      key      = "",
      desc     = "Change scope…",
      text     = "Change scope…",
      _builtin = "change_scope",
    })
  end

  if #items == 0 then
    -- Nothing actionable — opening an empty picker is just noise.
    -- Re-open the parent so we land back where the user was.
    router.open(parent_node_id)
    return
  end

  -- 阶段2 Commit 5 (+ 2026-06-01): the action menu is a used-and-discarded menu
  -- rendered by picker.new_menu (full styled volt session, matcher fuzzy) or the
  -- new_subpicker overlay fallback. Either way it does NOT enter the router stack
  -- and does NOT clobber the parent View — only the render form is styled now.
  -- on_choice runs the picked item; dismiss (Esc) keeps the parent frame.
  router.navigate({
    kind   = "menu",
    to_id  = parent_node_id,
    items  = items,
    format = function(it)
      return {
        { string.format("%-44s", it.desc), "SnacksPickerLabel" },
        { " [" .. it.key .. "]",           "SnacksPickerComment" },
      }
    end,
    on_choice = function(it)
        if not it then return end
        if it._builtin == "change_scope" then
          M.show_scope_menu(parent_node_id, router)
          return
        end
        if it._builtin == "confirm" then
          local next_id = safe_call(parent_node.on_confirm, parent_item, router.ctx)
          if next_id then
            router.open(next_id)
          else
            router.abort()
          end
          return
        end
        if it._builtin == "pick_from_current" then
          -- 阶段2 C6 (裁决1 + 契约4): narrow is a first-class navigate kind.
          -- Router carries ONLY the materialized subset + the parent frame id;
          -- the picker owns the content-level two-state (source-backed: keep
          -- source defaults / format / preview vs custom-item: feed items
          -- directly). Router no longer touches source / vim.NIL / finder
          -- overrides for narrowing. The breadcrumb label is the query.
          router.navigate({
            kind    = "narrow",
            subset  = filtered_items,
            from_id = parent_node_id,
            query   = query,
          })
          return
        end
        if not it.action then return end
        safe_call(it.action.run, parent_item, router.ctx)
        local after = it.action.after
        if after == nil or after == "stay" then
          router.open(parent_node_id)
        elseif after == "close" then
          -- Genuine close: the overlay is already dismissed; reset the stack.
          router.handle_after("close", parent_node_id, nil)
        else
          -- "back" / "refresh" / target string / fn → in-place via router.open
          -- chain or handle_after.
          router.handle_after(after, parent_node_id, nil)
        end
    end,
  })
end

-- Transient scope chooser for directory-scoped nodes. Like show_action_menu
-- it is a backend.pick overlay (not a router-tree node), so it leaves no
-- breadcrumb frame. Selecting a scope re-opens the parent node scoped to the
-- resolved dirs, pushing a breadcrumb chip.
function M.show_scope_menu(parent_node_id, router)
  if snacks_backend_unavailable() then
    vim.notify("[router] snacks.picker not available", vim.log.levels.ERROR)
    return
  end
  local node = require("router.tree").get(parent_node_id)
  local scopes = node and node.scopes
  local items = {}
  for i, o in ipairs(scopes or require("router.scope").all()) do
    items[#items + 1] = { idx = i, id = o.id, label = o.label, text = o.label, get = o.get }
  end

  -- 阶段2 Commit 5 (+ 2026-06-01): scope chooser renders via picker.new_menu
  -- (styled session; new_subpicker fallback), mirroring show_action_menu. It does
  -- not enter the router stack and does not clobber the parent View; picking a scope re-opens the parent scoped
  -- to the resolved dirs (a chipped layer). Dismiss (Esc) keeps the parent.
  router.navigate({
    kind   = "menu",
    to_id  = parent_node_id,
    items  = items,
    format = function(it)
      return { { it.label, "SnacksPickerLabel" } }
    end,
    on_choice = function(it)
        if scopes and it then
          if it.id == parent_node_id then return end
          local session = router.active_session()
          local snap = session and session.snapshot and session.snapshot() or {}
          local selected = session and session.current and session.current()
          router.update_picker_snapshot({ prompt = snap.pattern, selected_id = selected and selected.id })
          if node.parent_scope == it.id and router.depth() > 1 then return router.go_back() end
          return router.open(it.id, nil, { prompt = snap.pattern or "" })
        end
        if not it or not it.get then return end
        it.get(function(dirs, chip)
          if not dirs or #dirs == 0 then
            router.open(parent_node_id)   -- cancelled → land back on parent
            return
          end
          router.open(parent_node_id, nil, { prompt = "" },
            { picker_opts = { dirs = dirs }, breadcrumb_chip = chip })
        end)
    end,
  })
end

function M.show(node, ctx, snapshot)
  if snacks_backend_unavailable() then
    vim.notify("[router] snacks.picker not available", vim.log.levels.ERROR)
    return
  end

  local router = require("router")
  local cfg = require("router.config").get()

  local items = resolve_items(node, ctx)
  local title = resolve_title(node, ctx,
    cfg.breadcrumb and router.breadcrumb() or nil)

  local actions, keys, key_meta = M._build_actions(node, node._id, router)

  local opts = {
    title = title,
    pattern = snapshot and snapshot.prompt or nil,
    selected_id = snapshot and snapshot.selected_id or nil,
    presentation = vim.deepcopy(node.presentation),
    presentation_keys = {
      toggle_preview = cfg.keys and cfg.keys.preview_toggle or nil,
      cycle_allocation = cfg.keys and cfg.keys.allocation_cycle or nil,
      toggle_focus = cfg.keys and cfg.keys.preview_focus or nil,
    },
    actions = actions,
    win = { input = { keys = keys } },
    -- Sibling metadata read by router.backend.translate to thread node
    -- action `after`/`bulk` through to the volt backend without polluting
    -- win.input.keys[k] (which snacks passes verbatim to vim.keymap.set).
    _router_key_meta = key_meta,
    on_show = function(picker)
      if snapshot then restore_snapshot(picker, snapshot) end
    end,
  }

  -- Helper: tag items with target_node when node.child_prefix is set.
  -- Mutates in place; safe to re-run because the guard skips items that
  -- are already tagged.
  local function tag_child_prefix(its)
    if not node.child_prefix or type(its) ~= "table" then return its end
    for _, it in ipairs(its) do
      if it.id and it.target_node == nil then
        it.target_node = node.child_prefix .. it.id
      end
    end
    return its
  end

  if node.source then
    opts.source = node.source
  else
    -- Custom-item nodes: we own items and display formatting because no
    -- snacks source pipeline applies.
    --
    -- Wire opts.finder (function) instead of opts.items (table) so that
    -- `picker:find({ refresh = true })` — driven by `after = "refresh"`
    -- — re-invokes resolve_items() and picks up post-mutation state
    -- (clipboard delete, project rename, …). With opts.items, Snacks
    -- captures the array reference once and refresh sees no change.
    tag_child_prefix(items)  -- initial tag for auto-preview decision below
    opts.finder = function()
      -- Subtree mutating actions (e.g. clipboard delete) call
      -- `renderer.invalidate_items_cache(node_id)` before triggering
      -- `after = "refresh"`, so this re-resolution sees fresh data.
      return tag_child_prefix(resolve_items(node, ctx)) or {}
    end
    -- builtin presentation types render author items through a snacks
    -- source formatter (volt's snacks_format path). Otherwise fall back to
    -- the router's plain text row renderer.
    if type(node.snacks_format) == "string" then
      opts.snacks_format = node.snacks_format
    else
      opts.format = format_item
    end
  end

  -- Layer 2: cfg.default_* — router-only fill-ins. Only set when the
  -- node has not already pinned the same field. Never overrides what
  -- snacks resolves from its own user config (Snacks.config.picker)
  -- when the router has nothing to say.
  if cfg.default_layout ~= nil and node.layout == nil then
    opts.layout = cfg.default_layout
  end
  if cfg.default_preview ~= nil and node.preview == nil then
    opts.preview = cfg.default_preview
  end

  -- Layer 3: per-node spec.
  if node.layout ~= nil then opts.layout = node.layout end
  if node.preview ~= nil then opts.preview = node.preview end

  -- Layer 4: picker_opts escape-hatch — last word.
  local pick_opts = node.picker_opts
  if type(pick_opts) == "function" then
    local ok, out = pcall(pick_opts, ctx)
    pick_opts = ok and out or nil
  end
  if pick_opts then
    opts = vim.tbl_deep_extend("force", opts, pick_opts)
  end

  -- Layer 5: chip strip. Three placements:
  --   * "top"     — dedicated 1-row floating window above the input
  --                 (Tier 3, default; see `docs/chip-strip-tier3.md`).
  --                 Breadcrumb auto-prepends. Renders via extmark
  --                 virt_text in `router.chips_win`. Does NOT mutate
  --                 `opts.layout` or `opts.win`.
  --   * "footer"  — input window's bottom border (legacy).
  --   * "off"     — no chip wiring at all.
  --
  -- cfg.chips.{style,chip_sep} take precedence; legacy
  -- cfg.footer.{style,chip_sep} fills missing fields.
  do
    local chips_cfg = cfg.chips  or {}
    local fcfg      = cfg.footer or {}
    local position  = chips_cfg.position or "top"
    local style     = chips_cfg.style    or fcfg.style    or "pill"
    local chip_sep  = chips_cfg.chip_sep or fcfg.chip_sep or "  "
    local node_chips = resolve_footer(node, ctx)

    if position == "top" then
      -- Build a chip list: breadcrumb (when enabled and non-empty)
      -- followed by the node's own chips.
      local chips = {}
      if cfg.breadcrumb then
        local crumb = router.breadcrumb()
        local cb    = require("router.footer").breadcrumb(crumb)
        if cb then chips[#chips + 1] = cb end
      end
      if type(node_chips) == "string" and node_chips ~= "" then
        chips[#chips + 1] = { value = node_chips }
      elseif type(node_chips) == "table" then
        for _, c in ipairs(node_chips) do
          chips[#chips + 1] = c
        end
      end
      local rendered
      if #chips > 0 then
        rendered = require("router.theme.footer").render(
          chips, style, chip_sep)
      end

      -- picker_opts override: `picker_opts.win.chips_bar.virt` (a
      -- chunks list) replaces the theme-rendered chunks. Read AFTER
      -- the deep-merge so callers can swap chunks without touching
      -- theme code. We do not mutate opts.win.chips_bar — snacks
      -- would reject an unknown win key.
      local override
      if opts.win and opts.win.chips_bar then
        local cb = opts.win.chips_bar
        if type(cb) == "table" and type(cb.virt) == "table" then
          override = cb.virt
        end
        opts.win.chips_bar = nil
      end
      local chunks = override or rendered

      if chunks ~= nil then
        -- Premium chrome cleanup (title clear + statuscolumn patch).
        -- force_title is an explicit caller choice — opt the node out
        -- so chrome.apply preserves the pinned title and skips the
        -- statuscolumn rewrite. Chrome wires opts.on_show/on_close;
        -- chip wiring chains on top below so chips fires last.
        if node.force_title then
          opts.force_chrome = false
        end
        -- Mark these opts as already router-routed so chrome.apply
        -- (also called via the global Snacks.picker.pick hook) does
        -- not double-wire its default chip bar on top of ours.
        opts._router_routed = true
        require("router.chrome").apply(opts)

        local prev_on_show = opts.on_show
        opts.on_show = function(picker)
          if prev_on_show then pcall(prev_on_show, picker) end
          pcall(function()
            require("router.chips_win").open(picker, chunks)
          end)
        end

        local prev_on_close = opts.on_close
        opts.on_close = function(picker)
          if prev_on_close then pcall(prev_on_close, picker) end
          pcall(function()
            require("router.chips_win").close(picker)
          end)
        end
      end
    elseif position == "footer" then
      if node_chips ~= nil then
        local rendered = require("router.theme.footer").render(
          node_chips, style, chip_sep)
        if rendered ~= nil then
          opts.win = opts.win or {}
          opts.win.input = opts.win.input or {}
          if opts.win.input.footer == nil then
            opts.win.input.footer     = rendered
            opts.win.input.footer_pos = opts.win.input.footer_pos or "left"
          end
        end
      end
    else
      -- "off" (or unknown) — no chip wiring.
    end
  end

  -- Custom-item nodes (no snacks source) have no .file on items, so
  -- snacks's per-source preview default would just show "no preview
  -- available". Two paths:
  --   * If items carry navigation/dir hints, wire the matching default
  --     preview function from router.preview and turn the pane ON.
  --   * Otherwise default preview OFF.
  if not node.source then
    if opts.preview == nil then
      local auto = require("router.preview").auto(items)
      opts.preview = auto or false
    end
    local pane_on = opts.preview ~= false and opts.preview ~= nil
    if type(opts.layout) ~= "table" then
      opts.layout = type(opts.layout) == "string"
        and { preset = opts.layout, preview = pane_on }
        or { preview = pane_on }
    elseif opts.layout.preview == nil then
      opts.layout.preview = pane_on
    end
  end

  -- Resolve semantic availability only after the concrete preview source has
  -- been selected (including custom-item auto preview). Router owns the final
  -- state; backends receive it verbatim and do not infer capability/focus.
  do
    local actual_available = opts.preview ~= false
      and (node.source ~= nil or opts.preview ~= nil)
    opts.presentation = router.finalize_presentation(
      opts.presentation, actual_available)
  end

  -- iter-volt-1: dispatch via backend so cfg.backend = "volt" routes to
  -- the volt-rendered picker through router_adapter. Default still
  -- snacks.picker.pick — no behavior change for existing users.
  local backend = require("router.backend")
  opts.source_root = backend._source_root(opts)
  router.update_source_root(opts.source_root)
  router._adopt_session(backend.pick(opts, router.active_session()))
end

M.invalidate_items_cache = invalidate_items_cache

return M
