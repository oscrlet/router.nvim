-- router/backend.lua — picker-backend dispatcher.
--
-- The renderer hands a snacks-shaped opts table to `M.pick(opts)`. We
-- route it to an injected object, a registered implementation, or one of
-- the two compatibility implementations:
--
--   "snacks" (default)
--     ↳ Snacks.picker.pick(opts) unchanged.
--
--   "volt"
--     ↳ delegates concrete plugin discovery to router.backends.volt.
--       Nodes that depend on snacks-only opts (custom previewer fn,
--       layout overrides we haven't translated yet, multi-select cb,
--       etc.) fall back to snacks with a one-time warning so the
--       router stays useful while the adapter catches up.
--
-- `M.pick_used_backend(opts)` reports the actual backend name
-- backend selected for these opts after any compatibility fallback.

local M = {}
local registered = {}

function M.register(name, implementation)
  assert(type(name) == "string" and name ~= "", "backend name must be a non-empty string")
  assert(type(implementation) == "table" and type(implementation.pick) == "function",
    "backend must provide pick(opts)")
  registered[name] = implementation
  return implementation
end

local function snacks_backend()
  return { name = "snacks", pick = function(opts)
    local Snacks = _G.Snacks or require("snacks")
    assert(Snacks and Snacks.picker, "[router] snacks.picker not available")
    if type(opts.files) == "table" and #opts.files > 0 then
      opts = vim.tbl_extend("force", {}, opts, { dirs = opts.files })
    end
    return Snacks.picker.pick(opts)
  end }
end

function M.resolve(selected)
  selected = selected or "snacks"
  if type(selected) == "table" then
    assert(type(selected.pick) == "function", "backend must provide pick(opts)")
    return selected
  end
  assert(type(selected) == "string", "backend must be an object or registered name")
  if registered[selected] then return registered[selected] end
  if selected == "snacks" then return snacks_backend() end
  if selected == "volt" then return require("router.backends.volt") end
  error(("unknown router backend %q; register it first"):format(selected))
end

function M.current()
  return M.resolve(require("router.config").get().backend)
end

function M.capability(name, ...)
  local fn = M.current()[name]
  if type(fn) ~= "function" then return nil end
  return fn(...)
end

-- Status-chip icons (volt backend). Identity via SHAPE, not colour — the
-- chips render flat (one hl), so the glyph is what tells a breadcrumb apart at
-- a glance. The keyword→glyph map lives in router.footer (shared with the
-- in-place narrow path so chips keep their icons when narrowing).
local U = vim.fn.nr2char
local crumb_icon = require("router.footer").crumb_icon
local crumb_kind = require("router.footer").crumb_kind

local _fallback_notified = {}

local function absolute_path(path, base)
  path = vim.fs.normalize(vim.fn.expand(tostring(path)))
  local absolute = path:sub(1, 1) == "/"
    or path:match("^%a:[/\\]") ~= nil
    or path:match("^[/\\][/\\]") ~= nil
  if absolute then return path end
  base = vim.fs.normalize(vim.fn.expand(tostring(base or vim.fn.getcwd())))
  local base_absolute = base:sub(1, 1) == "/"
    or base:match("^%a:[/\\]") ~= nil
    or base:match("^[/\\][/\\]") ~= nil
  if not base_absolute then
    base = vim.fs.normalize(vim.fn.getcwd() .. "/" .. base)
  end
  return vim.fs.normalize(base .. "/" .. path)
end

local function source_root(opts)
  local root, anchor = opts.source_root, opts.cwd
  if root == nil and type(opts.dirs) == "table" and #opts.dirs == 1 then
    root, anchor = opts.dirs[1], opts.cwd
  end
  if root == nil then
    root, anchor = opts.cwd or vim.fn.getcwd(), vim.fn.getcwd()
  end
  root = absolute_path(root, anchor)
  if opts.source == "git_files" then
    local marker = vim.fs.find(".git", { upward = true, path = root })[1]
    if marker then root = vim.fs.dirname(marker) end
  end
  return root
end

local function notify_fallback(reason)
  if _fallback_notified[reason] then return end
  _fallback_notified[reason] = true
  vim.notify(
    "[router] volt backend: falling back to snacks (" .. reason .. ")",
    vim.log.levels.WARN
  )
end

-- Decide whether the opts table can be served by the volt adapter today.
-- Returns true if all referenced snacks features are translatable. We
-- ACCEPT function previewers (volt falls back to its file/item default
-- preview rather than rejecting the whole opts) — losing the custom
-- preview is better than punting to snacks for every router node.
local function volt_can_handle(opts)
  if type(opts) ~= "table" then return false, "non-table opts" end
  if opts.multi or opts.multi_select then
    return false, "multi-select not yet supported by volt backend"
  end
  return true, nil
end

-- Build adapter-shape opts from snacks-shape opts.
local function translate(opts)
  local search_root = source_root(opts)
  -- Recover the layer label as a LIST of per-frame titles so the volt
  -- adapter can render each as its own pill. chrome.apply may have
  -- cleared opts.title; always reconstruct from router.breadcrumb_segments()
  -- + current node.
  local layer_segments = {}
  do
    local ok_router, router = pcall(require, "router")
    if ok_router and router.breadcrumb_segments then
      layer_segments = router.breadcrumb_segments() or {}
    end
    -- breadcrumb_segments includes the current frame's title already if
    -- the node is on the stack. If we ended up with an empty list, fall
    -- back to opts.title.
    if #layer_segments == 0 and opts.title and opts.title ~= "" then
      layer_segments = { opts.title }
    end
  end
  local layer = (#layer_segments > 0) and layer_segments or (opts.title or "")

  -- Snacks's opts.finder is `function(picker_opts, ctx) → items_table
  -- | streaming_fn`. Most router nodes return items synchronously.
  -- Volt picker expects `function(opts, on_batch, on_done) → cancel_fn`.
  -- Wrap the snacks signature into the volt one.
  local snacks_finder = opts.finder
  local volt_finder = nil
  if type(snacks_finder) == "function" then
    volt_finder = function(p_opts, on_batch, on_done)
      local function deliver(result)
        if type(result) == "table" and #result > 0 then on_batch(result) end
        on_done()
      end
      local ok, result = pcall(snacks_finder, p_opts or {}, {})
      if not ok then on_done(); return function() end end
      if type(result) == "table" then
        deliver(result)
      elseif type(result) == "function" then
        -- snacks streaming protocol: result is a coroutine-style fn we
        -- pump by calling result(yield) where yield emits an item.
        local pcall_ok, perr = pcall(function()
          local items = {}
          result(function(item) items[#items + 1] = item end)
          deliver(items)
        end)
        if not pcall_ok then
          vim.notify("[router] finder streaming error: " .. tostring(perr),
            vim.log.levels.WARN)
          on_done()
        end
      else
        on_done()
      end
      return function() end
    end
  end

  local title_text = (type(layer) == "table")
    and table.concat(layer, " > ")
    or  tostring(layer or "")

  -- Router's public state uses a nested preview capability/visibility pair.
  -- Volt's runtime projection is intentionally flat; keep that translation at
  -- this adapter boundary so neither side has to own the other's schema.
  local router_presentation = opts.presentation
  local presentation_codec = require("router.presentation")
  local volt_presentation = type(router_presentation) == "table"
    and presentation_codec.to_backend(router_presentation) or nil
  local volt_snapshot
  if opts.pattern ~= nil or volt_presentation ~= nil then
    volt_snapshot = {
      pattern = opts.pattern,
      presentation = vim.deepcopy(volt_presentation),
    }
  end

  local build_runtime_hints

  local out = {
    title       = title_text,
    items       = opts.items,
    finder      = volt_finder,
    live_finder = opts.live_finder,
    selected_id = opts.selected_id,
    format      = opts.format,
    snacks_format = opts.snacks_format,
    -- Router keeps exact file scopes distinct from directory scopes. Volt's
    -- grep finder ultimately targets Snacks/ripgrep, whose path-argument API
    -- is named `dirs` but accepts both files and directories; adapt only at
    -- this backend boundary.
    cwd         = opts.cwd,
    dirs        = opts.files or opts.dirs,
    files       = opts.files,
    source_root = search_root,
    live        = opts.live,
    snapshot    = volt_snapshot,
    presentation = vim.deepcopy(volt_presentation),
    presentation_keys = vim.deepcopy(opts.presentation_keys),
    on_show     = opts.on_show,
    -- 阶段2 Commit 2: the picker reports a close reason; router decides abort
    -- vs keep. The old sequence-counter + 30ms deferred-abort dance is gone —
    -- instead a navigation that re-opens flags the next close via the
    -- transaction guard (router._begin_nav), and
    -- router._consume_expected_close() yields the expected reason (suppressing
    -- abort). With no explicit reason and no pending transaction, a genuine
    -- close → abort.
    on_close = function(reason, view_id)
      local ok_router, router = pcall(require, "router")
      if not ok_router then return end
      -- A deferred dismissal may arrive after a new picker already opened.
      local active = view_id and router.active_session()
      reason = reason or router._consume_expected_close() or "abort"
      if active and active.id ~= view_id then return end
      router._dispatch_close(reason)
    end,
    -- preview routing:
    --   "preview" (string)  → volt's built-in item/file preview
    --   function            → a router preview fn (dir_peek / node_peek for
    --                         directory + router-layer menu items). Forward
    --                         it so volt invokes it through a ctx bridge,
    --                         keeping dir/zoxide/menu previews aligned with
    --                         the snacks backend.
    preview     = (opts.preview == "preview") and "item"
                  or (type(opts.preview) == "function") and "fn"
                  or nil,
    preview_fn  = (type(opts.preview) == "function") and opts.preview or nil,
    -- Status chips carry a leading icon (identity by shape) and a `kind`
    -- token (identity by colour — volt maps it to a muted semantic hue on the
    -- glyph). `left` becomes a chip dict (or array of them); `right` (cwd) gets
    -- a folder glyph in the nav family.
    status = {
      left  = (type(layer) == "table")
        and (function()
              local pills = {}
              for i, seg in ipairs(layer) do
                pills[i] = { icon = crumb_icon(seg), label = seg, kind = crumb_kind(seg) }
              end
              return pills
            end)()
        or  { icon = crumb_icon(layer), label = tostring(layer or ""), kind = crumb_kind(layer) },
      right = { icon = U(0xF07C), label = vim.fn.fnamemodify(search_root, ":~"), kind = "nav" },
    },
  }

  if type(opts.source) == "string" then
    out._source = opts.source
  end

  -- snacks's opts.actions[name] may be either:
  --   * a plain function(picker, item)            ← router's renderer style
  --   * a table { fn = function(picker, item), desc = ..., mode = ... }
  -- opts.win.input.keys[key] = name (or { name, mode = ... }) binds key
  -- to action. Special name "confirm" fires on <CR> (== volt's on_confirm).
  local function action_fn(action)
    if type(action) == "function" then return action end
    if type(action) == "table" then return action.run or action.fn end
    return nil
  end
  local function action_desc(action, name)
    if type(action) == "table" then return action.desc or name end
    return name
  end
  local function action_after(action)
    if type(action) == "table" then return action.after end
    return nil
  end

  -- A picker stub. Router action handlers call picker:close(); for
  -- ACTIONS we swallow (the adapter closes around the run). For CONFIRM
  -- we thread the picker session's teardown fn through stub_picker.close
  -- so renderer's actions.confirm can choose to close only on leaf
  -- confirms — for navigation confirms the close is skipped and the
  -- singleton survives for in-place update.
  --
  -- Some handlers touch picker.items / picker:current — stub those. The
  -- renderer wraps every node action as `function(picker) local item =
  -- picker:current() … end` (renderer.lua), i.e. it pulls the item from
  -- the picker, NOT from the 2nd arg. So `:current()` MUST return the item
  -- volt selected, or the node's run gets nil and crashes. We thread the
  -- volt-supplied item through stub_picker(item).
  local function stub_picker(item, close_fn)
    return {
      close   = close_fn or function() end,
      current = function() return item end,
      items   = function() return item and { item } or {} end,
    }
  end

  local actions = opts.actions
  if type(actions) == "table" then
    -- ── confirm → adapter on_confirm ──
    -- The picker fires on_confirm(item, teardown_fn) per iter BL contract.
    -- Thread teardown_fn through stub_picker.close so the renderer's
    -- actions.confirm calls it only for leaf confirms (next_id == nil).
    local cfn = action_fn(actions.confirm)
    if cfn then
      out.on_confirm = function(item, close_fn)
        pcall(cfn, stub_picker(item, close_fn), item)
      end
    end

    -- ── Named keys → adapter opts.actions ──
    -- after/bulk live on opts._router_key_meta (NOT inside keys[k]) because
    -- snacks's win.map passes the whole key spec to vim.keymap.set, which
    -- strictly rejects unknown opts. renderer.show builds this sibling map.
    local keys_map = (opts.win and opts.win.input and opts.win.input.keys) or {}
    local key_meta = opts._router_key_meta or {}
    local name_to_key = {}
    local name_to_desc = {}
    local name_to_after = {}
    local name_to_bulk = {}
    for k, v in pairs(keys_map) do
      local name = (type(v) == "table" and v[1]) or v
      if type(name) == "string" then
        name_to_key[name] = k
        if type(v) == "table" and v.desc then name_to_desc[name] = v.desc end
        local meta = key_meta[k]
        if meta and meta.after ~= nil then name_to_after[name] = meta.after end
        if meta and meta.bulk  ~= nil then name_to_bulk[name]  = meta.bulk  end
      end
    end

    -- Router *navigation* actions are not item actions. The renderer's
    -- router_go_back / router_abort / router_action_menu handlers expect a
    -- real snacks picker that closes itself; the volt stub_picker can't tear
    -- the picker down. Route them to volt-native facilities instead:
    --   router_go_back / router_abort → opts.keys[key](handle): real
    --     teardown via the volt handle + router.go_back()/abort().
    --   router_action_menu            → opts.action_menu_key so volt opens
    --     its own inner action menu listing the mapped node actions.
    local nav_names = {
      router_go_back      = true,
      router_abort        = true,
      router_action_menu  = true,
      router_change_scope = true,
      router_dive         = true,
    }

    local mapped = {}
    for name, action in pairs(actions) do
      if name ~= "confirm" and not nav_names[name] then
        local k  = name_to_key[name]
        local fn = action_fn(action)
        if k and fn then
          mapped[#mapped + 1] = {
            key   = k,
            desc  = name_to_desc[name] or action_desc(action, name),
            run   = function(item) pcall(fn, stub_picker(item), item) end,
            after = name_to_after[name] ~= nil and name_to_after[name] or action_after(action),
            bulk  = name_to_bulk[name],
          }
        end
      end
    end
    out.actions = (#mapped > 0) and mapped or nil

    -- ── Navigation keys → handle-based opts.keys ──
    -- abort = genuine exit → tear down so the next M.open builds fresh.
    -- back  = in-place navigation → leave the singleton alive so
    --         picker.M.open routes through update_session (no window
    --         flicker between frames).
    local function nav_key(name, kind)
      local key = name_to_key[name]
      if not key or key == "" then return end
      out.keys = out.keys or {}
      out.keys[key] = function(handle)
        local ok_r, router = pcall(require, "router")
        if not ok_r then return end
        -- Preserve the typed query so the re-opened frame can restore it.
        if handle and handle.snapshot then
          local ok_s, snap = pcall(handle.snapshot)
          if ok_s and type(snap) == "table" and snap.pattern then
            pcall(router.update_picker_snapshot, { prompt = snap.pattern })
          end
        end
        if kind == "back" then
          -- 阶段1 (裁决3): backend no longer knows about depth. The
          -- stack-bottom == abort decision now lives in router.go_back,
          -- which tears down the active View itself (via picker.destroy)
          -- when there is no previous frame to re-open. Backend just
          -- delegates — it must NOT call handle.teardown on back.
          pcall(router.go_back)
        else
          -- Router owns the complete close transaction. Its abort path asks
          -- the backend to destroy the active View synchronously, resets the
          -- stack/context, and restores the origin as one operation. Calling
          -- handle.teardown here first would report a reason-less close on a
          -- scheduled callback and temporarily leave Router state behind.
          pcall(router.abort)
        end
      end
    end
    nav_key("router_go_back", "back")
    nav_key("router_abort", "abort")

    -- Change-scope key → transient scope chooser, in place.
    -- No teardown: change_scope is in-place navigation. The scope menu
    -- opens via update_session on the same picker session, then the
    -- scope confirm re-opens the parent node — also in-place. The
    -- transaction guard keeps the parent frame on the stack while the
    -- chooser is open (reason "replaced": top swapped in place).
    do
      local cs_key = name_to_key["router_change_scope"]
      if cs_key and cs_key ~= "" then
        out.keys = out.keys or {}
        out.keys[cs_key] = function(_handle)
          local ok_r, router = pcall(require, "router")
          if not ok_r then return end
          -- RC-2.5: the scope chooser is an overlay (navigate{kind="menu"});
          -- its dismiss routes on_dismiss → _dispatch_close("dismissed_overlay")
          -- and a choice re-opens the parent via on_choice. Neither needs a
          -- transaction guard, so do NOT arm _begin_nav here — a leaked pending
          -- would be wrongly consumed by the next genuine close.
          local node_id = router.current_node_id and router.current_node_id()
          require("router.renderer").show_scope_menu(node_id, router)
        end
      end
    end

    -- Dive key → descend into the selected item's directory, in place.
    -- The volt handle exposes the focused item via handle.current
    -- (mirrors snacks picker:current()); fall back to no-op when absent.
    -- No teardown: dive is in-place navigation. _dive will trigger
    -- router.open → picker.M.update_session, which swaps content
    -- in the same picker windows. Tearing down here would force
    -- a full rebuild (5 windows close + 5 windows open) — the
    -- visible flicker between frames.
    do
      local dive_key = name_to_key["router_dive"]
      if dive_key and dive_key ~= "" then
        out.keys = out.keys or {}
        out.keys[dive_key] = function(handle)
          local ok_r, router = pcall(require, "router")
          if not ok_r then return end
          local item
          if handle and type(handle.current) == "function" then
            local ok_i, it = pcall(handle.current); if ok_i then item = it end
          end
          -- 阶段2 C7: dive is a navigate kind. navigate owns the transaction +
          -- frame_ctx (reuse, in-place); the target resolution stays in
          -- explore.dive_segments via renderer._dive.
          router.navigate({ kind = "dive", item = item or {} })
        end
      end
    end

    -- ── Action menu → renderer's router_action_menu, via a bridge picker ──
    -- The volt picker builds a bridge (current / items=matched / close /
    -- node_actions / input.get) and invokes out.on_action_menu(bridge) on
    -- the menu key. We reuse the renderer's handler (single source for the
    -- menu content + pick-from-current narrowing) by calling it with the
    -- bridge instead of a live snacks picker.
    local menu_fn = action_fn(actions.router_action_menu)
    local menu_key = name_to_key["router_action_menu"]
    if menu_fn and menu_key and menu_key ~= "" then
      out.on_action_menu_key = menu_key
      out.on_action_menu = function(bridge)
        -- RC-2.4: the action menu is now an overlay (menu_fn → show_action_menu
        -- → navigate{kind="menu"} → new_subpicker). The old bridge.close
        -- _begin_nav wrapper was a pre-C5 bridge that now only leaks a pending
        -- close reason — removed. bridge.close runs unchanged.
        return menu_fn(bridge)
      end
    end

    -- Semantic Hint Bar model. Router owns capability/order/labels; the
    -- backend only decides how this non-focusable region is rendered.
    local hints_cfg = vim.tbl_extend("force", require("router.config").get().hints or {}, opts.hints or {})
    if hints_cfg.placement ~= "hidden" then
      table.sort(mapped, function(a, b) return tostring(a.key) < tostring(b.key) end)
      local back_key = name_to_key.router_go_back

      -- Build the entire model from semantic state each time. This keeps the
      -- labels and P/E/N availability correct after an in-place transition;
      -- Volt only replaces the returned render model.
      build_runtime_hints = function(presentation, context)
        local hint_items = {}
        if hints_cfg.toggle_key and hints_cfg.toggle_key ~= "" then
          hint_items[#hint_items + 1] = {
            key = hints_cfg.toggle_key, label = "Hints", group = "VIEW",
            action = "toggle_labels",
          }
        end
        local presentation_keys = opts.presentation_keys or {}
        local runtime_mode = context and context.mode or "dual"
        local dual = context and context.dual
        if dual == nil then dual = runtime_mode == "dual" end
        local focusable = not context or context.focusable ~= false
        if presentation and presentation.preview
            and presentation.preview.available == true then
          local visible = presentation.preview.visible == true
          local toggle_key = presentation_keys.toggle_preview
          if toggle_key and toggle_key ~= "" then
            local toggle_label
            if not visible then
              toggle_label = "Preview on"
            elseif not dual and presentation.focus ~= "preview" then
              toggle_label = "Preview"
            else
              toggle_label = "Preview off"
            end
            hint_items[#hint_items + 1] = {
              key = toggle_key,
              label = toggle_label,
              group = "VIEW",
              action = "toggle_preview",
            }
          end
          if visible and dual then
            local allocation_key = presentation_keys.cycle_allocation
            if allocation_key and allocation_key ~= "" then
              hint_items[#hint_items + 1] = {
                key = allocation_key, label = "Size", group = "VIEW",
                action = "cycle_allocation",
              }
            end
          end
          if visible and focusable then
            local focus_key = presentation_keys.toggle_focus
            if focus_key and focus_key ~= "" then
              hint_items[#hint_items + 1] = {
                key = focus_key,
                label = presentation.focus == "preview" and "List" or "Inspect",
                group = "VIEW",
                action = "toggle_focus",
              }
            end
          end
        end
        if menu_fn and menu_key and menu_key ~= "" then
          hint_items[#hint_items + 1] = {
            key = menu_key, label = "Actions", group = "ITEM",
          }
        end
        for _, action in ipairs(mapped) do
          hint_items[#hint_items + 1] = {
            key = action.key, label = action.desc, group = "ITEM",
          }
        end
        if back_key and back_key ~= "" then
          hint_items[#hint_items + 1] = {
            key = back_key, label = "Back", group = "NAV",
          }
        end
        if #hint_items == 0 then return nil end
        -- Project the complete render-neutral component. This lets another
        -- host reuse Router's semantics and geometry without copying a
        -- backend-specific subset of the configuration.
        return require("router.hints").normalize(vim.tbl_deep_extend(
          "force", vim.deepcopy(hints_cfg), { items = hint_items }))
      end
      out.hints = build_runtime_hints(opts.presentation, nil)
      if hints_cfg.placement == "context" and menu_fn and menu_key and menu_key ~= "" then
        out.status.right = {
          out.status.right,
          { label = menu_key, kind = "alt", emphasis = "focus" },
        }
      end
    end
  end

  -- Unified Esc seam. Volt reports only runtime view context; Router chooses
  -- the Dismiss layer and has already performed any Back/Close transition.
  -- The adapter projects only the local presentation effect into Volt's flat
  -- protocol, leaving navigation semantics out of the backend.
  out.on_dismiss = function(context)
    local ok_router, router = pcall(require, "router")
    if not ok_router or type(router.dismiss) ~= "function" then return nil end
    local effect = router.dismiss(context)
    if type(effect) ~= "table" then return nil end
    effect = vim.deepcopy(effect)
    if effect.presentation ~= nil then
      effect.presentation = presentation_codec.to_backend(effect.presentation)
    end
    return effect
  end

  if volt_presentation then
    -- Preferred runtime seam: Volt reports intent + concrete layout context;
    -- Router reduces the active frame and returns the new projection and hint
    -- model atomically.
    out.on_presentation_action = function(action, context)
      local ok_router, router = pcall(require, "router")
      if not ok_router or type(router.reduce_presentation) ~= "function" then
        return nil
      end
      local next_state = router.reduce_presentation(action, context)
      if not next_state then return nil end
      return {
        presentation = presentation_codec.to_backend(next_state),
        hints = build_runtime_hints and build_runtime_hints(next_state, context)
          or nil,
      }
    end

    -- Context refresh is used on initial mount and responsive-mode changes so
    -- E/N visibility never lags behind the actual layout. No transition is
    -- performed and the active frame remains the sole state source.
    out.on_presentation_context = function(context)
      local ok_router, router = pcall(require, "router")
      if not ok_router or type(router.current_presentation) ~= "function" then
        return nil
      end
      local state = router.current_presentation()
      if not state then return nil end
      return {
        presentation = presentation_codec.to_backend(state),
        hints = build_runtime_hints and build_runtime_hints(state, context)
          or nil,
      }
    end

    -- Compatibility seam for public handle.set_presentation(). This commits a
    -- complete codec-validated value; it intentionally does not run a second
    -- semantic transition.
    out.on_presentation_change = function(next_state)
      local ok_router, router = pcall(require, "router")
      if not ok_router or type(router.update_presentation) ~= "function" then
        return nil
      end
      local ok_state, decoded = pcall(presentation_codec.from_backend, next_state)
      if not ok_state then return nil, decoded end
      return router.update_presentation(decoded)
    end
  end

  return out
end

--- @param opts table  snacks-shape picker opts
--- @return any | nil   whatever the backend returned (handle / nil)
function M.pick(opts, active_session)
  local cfg = require("router.config").get()
  local backend = (cfg and cfg.backend) or "snacks"

  -- Public injection seam: applications may supply a backend object instead
  -- of asking Router to locate a plugin by name.  The object receives the
  -- same snacks-shaped picker opts produced by the renderer, which keeps the
  -- Router core independent of the concrete picker implementation.
  if type(backend) == "table" or registered[backend] then
    return M.resolve(backend).pick(opts, active_session)
  end

  if backend == "volt" then
    local can, reason = volt_can_handle(opts)
    if can then
      local adapter = require("router.backends.volt")
      local result, adapter_reason = adapter.pick(opts, active_session)
      if adapter_reason then notify_fallback(adapter_reason) else return result end
    else
      notify_fallback(reason or "unknown reason")
    end
  end

  -- Default / fallback path: snacks.
  if backend ~= "snacks" then return M.resolve(backend).pick(opts, active_session) end
  return M.resolve("snacks").pick(opts, active_session)
end

function M.pick_used_backend(opts)
  local cfg = require("router.config").get()
  if type(cfg and cfg.backend) == "table" then
    return cfg.backend.name or "custom"
  end
  if registered[cfg and cfg.backend] then return cfg.backend end
  if (cfg and cfg.backend) ~= "volt" then return "snacks" end
  local can = volt_can_handle(opts)
  if not can then return "snacks" end
  return require("router.backends.volt").available() and "volt" or "snacks"
end

M._translate = translate  -- exposed for spec coverage
M._source_root = source_root -- semantic search scope shared with renderer/adapters
M._volt_can_handle = volt_can_handle -- compatibility adapter seam
return M
