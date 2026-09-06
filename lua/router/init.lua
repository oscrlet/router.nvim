local config = require("router.config")
local ctx_mod = require("router.ctx")
local stack = require("router.stack")
local tree = require("router.tree")

local M = {}

M.ctx = ctx_mod.new()
M._active_session = nil

local surface_coordinator = nil
local view_owner
local view_generation = 0
local view_previous_coordinator

---Attach presentation policy without repeating Router setup or replacing Nodes.
function M.attach_view(owner, spec)
  assert(type(owner) == 'string' and owner ~= '', 'view owner must be a non-empty string')
  assert(not view_owner or view_owner == owner, 'Router view already owned by ' .. tostring(view_owner))
  assert(type(spec) == 'table', 'view spec must be a table')
  for key in pairs(spec) do
    assert(({options=true,decorate_backend=true,coordinator=true})[key], 'unknown view field: ' .. key)
  end
  for key in pairs(spec.options or {}) do
    assert(({presentation=true,hints=true,keys=true,picker=true})[key], 'not a view option: ' .. key)
  end
  for key in pairs((spec.options or {}).keys or {}) do
    assert(({preview_toggle=true,allocation_cycle=true,preview_focus=true})[key],
      'not a presentation key: ' .. key)
  end
  assert(not spec.decorate_backend or type(spec.decorate_backend) == 'function',
    'decorate_backend must be a function')
  if not view_owner then view_previous_coordinator = surface_coordinator end
  M.set_surface_coordinator(spec.coordinator)
  view_owner = owner
  view_generation = view_generation + 1
  local generation = view_generation
  config.set_view(spec)
  return function()
    if generation ~= view_generation or view_owner ~= owner then return false end
    config.set_view(nil)
    if surface_coordinator == spec.coordinator then M.set_surface_coordinator(view_previous_coordinator) end
    view_owner, view_previous_coordinator = nil, nil
    view_generation = view_generation + 1
    return true
  end
end
local surface_generation = 0
local pending_surface_edges = {}
local surface_owner = nil
local queued_surface_open = nil
local surface_open_target = nil

local function finish_surface_generation(edge)
  if not surface_owner or surface_owner.edge ~= edge then return false end
  surface_owner = nil
  local queued = queued_surface_open
  queued_surface_open = nil
  if queued then
    M.open(queued.id, queued.ctx_init, queued.snapshot, queued.overrides)
  end
  return true
end

--- Install an optional integration coordinator for cross-backend surfaces.
--- The coordinator observes construction and semantic commit; it owns the
--- frontend-ready decision and retires the outgoing surface through the
--- capability carried by the immutable edge.
function M.set_surface_coordinator(coordinator)
  assert(coordinator == nil or type(coordinator) == "table",
    "surface coordinator must be a table or nil")
  if coordinator then
    for _, name in ipairs({ "begin", "semantic_commit", "outgoing_retired" }) do
      assert(type(coordinator[name]) == "function",
        "surface coordinator must provide " .. name .. "(edge)")
    end
  end
  surface_generation = surface_generation + 1
  pending_surface_edges = {}
  surface_owner = nil
  queued_surface_open = nil
  surface_open_target = nil
  surface_coordinator = coordinator
end

-- Backend-adapter seam. Public integrations install a coordinator above;
-- concrete adapters create an edge only after constructing the incoming
-- surface. Returns false when the opt-in coordinator is disabled.
function M._begin_surface_handoff(direction, incoming, outgoing, retire, rollback)
  local coordinator = surface_coordinator
  if not coordinator then return false end

  surface_generation = surface_generation + 1
  local id = surface_generation
  local state = {
    committed = false,
    ready = false,
    retired = false,
    rolled_back = false,
    staged_target = incoming,
  }
  local identity = {
    id = id,
    backend = "volt",
    direction = direction,
    incoming = incoming,
    outgoing = outgoing,
  }
  local edge
  identity.target_ready = function()
    if id ~= surface_generation or state.ready or state.retired
        or state.rolled_back then
      return false
    end
    state.ready = true
    M._active_session = state.staged_target
    state.committed = true
    coordinator.semantic_commit(edge)
    return true
  end
  identity.retire_outgoing = function()
    if id ~= surface_generation or not state.committed or state.retired
        or state.rolled_back then
      return false
    end
    state.retired = true
    retire()
    coordinator.outgoing_retired(edge)
    finish_surface_generation(edge)
    return true
  end
  identity.rollback_incoming = function(reason)
    if id ~= surface_generation or state.retired or state.rolled_back then
      return false
    end
    state.rolled_back = true
    rollback(reason)
    if M._active_session == incoming then M._active_session = outgoing end
    if type(coordinator.incoming_rolled_back) == "function" then
      coordinator.incoming_rolled_back(edge, reason)
    end
    finish_surface_generation(edge)
    return true
  end
  edge = setmetatable({}, {
    __index = identity,
    __newindex = function()
      error("surface edge identity is immutable", 2)
    end,
    __metatable = false,
  })
  surface_owner = {
    edge = edge,
    target = surface_open_target or incoming,
    rollback_requested = false,
  }
  pending_surface_edges[incoming] = {
    id = id,
    edge = edge,
    state = state,
    coordinator = coordinator,
  }
  coordinator.begin(edge)
  return true
end

-- Router owns the backend session handle. Picker implementations may keep an
-- internal registry for their windows, but lifecycle decisions must target
-- the handle returned by the Router render transaction rather than rediscover
-- whichever picker happens to be module-global at the time.
function M._adopt_session(session)
  local pending = pending_surface_edges[session]
  if pending then
    pending_surface_edges[session] = nil
    if pending.id ~= surface_generation then return M._active_session end
    if pending.state.rolled_back then return M._active_session end
    return M._active_session
  end
  M._active_session = session
  return M._active_session
end

function M.active_session()
  return M._active_session
end

local function log(msg, lvl)
  vim.notify("[router] " .. msg, lvl or vim.log.levels.INFO)
end

local function get_renderer()
  local ok, renderer = pcall(require, "router.renderer")
  if ok and type(renderer) == "table" and type(renderer.show) == "function" then
    return renderer.show
  end
  return function(node, run_ctx, snapshot)
    log(("show node=%s depth=%d ctx=%s snap=%s"):format(
      node._id or "?",
      stack.depth(),
      vim.inspect(run_ctx),
      snapshot and "yes" or "no"
    ))
  end
end

local function resolve_frame_presentation(id, snapshot, presentation_override)
  if snapshot == nil then snapshot = { prompt = "" } end
  snapshot = vim.deepcopy(snapshot)
  local declared_node = tree.get(id)
  local presentation = require("router.presentation").resolve(
    config.get().presentation,
    declared_node and declared_node.presentation,
    presentation_override,
    snapshot.presentation)
  snapshot.presentation = vim.deepcopy(presentation)
  return snapshot, presentation
end

-- Open node `id`. Optional args:
--   ctx_init  table merged into M.ctx before render
--   snapshot  picker snapshot (prompt / cursor / multi) restored on show
--   overrides table merged onto the node spec for this open only
--             — used by "pick from current" to override items, by
--             callers that want to inject a temporary title, etc.
function M.open(id, ctx_init, snapshot, overrides)
  if not tree.has(id) then
    log(("unknown node: %s"):format(id), vim.log.levels.ERROR)
    return
  end
  if surface_owner then
    if surface_owner.target == id then return end
    queued_surface_open = {
      id = id,
      ctx_init = ctx_init,
      snapshot = snapshot,
      overrides = overrides,
    }
    if not surface_owner.rollback_requested then
      surface_owner.rollback_requested = true
      surface_owner.edge.rollback_incoming("superseded")
    end
    return
  end
  -- Crossing a layer boundary invalidates the current query: moving forward
  -- into a new node (or refreshing one) means the text you typed for the
  -- previous list no longer applies, so start the next layer with a cleared
  -- search box. Callers that explicitly want to restore input (go_back,
  -- dive, narrow) pass their own snapshot; only the default nil case clears.
  local presentation
  snapshot, presentation = resolve_frame_presentation(
    id, snapshot, overrides and overrides.presentation)
  -- 阶段1 origin (method A): sample the origin window ONCE, on the first
  -- open of a navigation (stack empty). Captured before the picker steals
  -- focus so a stack-bottom abort (go_back/ctrl-o) can return the user
  -- here. Subsequent (deeper) opens must NOT overwrite it. Cleared by the
  -- stack-bottom abort branch in M.go_back. The picker still self-samples
  -- its own immutable origin {win,buf,cwd,cword,roots}; full cross-repo
  -- unification of origin lands in 阶段2.
  if stack.depth() == 0 then
    M._origin_win = vim.api.nvim_get_current_win()
  end
  if ctx_init then
    M.ctx = ctx_mod.merge(M.ctx, ctx_init)
  end
  -- overrides.breadcrumb_label *replaces* this frame's breadcrumb segment
  -- (e.g. the search query for a narrowed layer); breadcrumb_chip *appends*
  -- an extra segment after the node title (e.g. the cword for grep-word, so
  -- the title chip still explains the operation). Both fall back to nil.
  local frame_label = overrides and overrides.breadcrumb_label or nil
  local frame_chip  = overrides and overrides.breadcrumb_chip or nil
  -- Temporary open overrides are part of the frame's restore contract. Keep
  -- a detached copy before the render-only merge below so Back can reopen the
  -- same semantic source (cwd/dirs/items/etc.) instead of falling back to the
  -- registered node defaults.
  stack.push(id, M.ctx, snapshot, frame_label, overrides)
  do
    local top = stack.top()
    if top then top.chip = frame_chip end
  end
  local node = vim.tbl_extend("force", { _id = id }, tree.get(id))
  if overrides then
    -- vim.NIL acts as an explicit "remove this key" marker so callers
    -- can drop fields that were inherited from the spec (notably
    -- node.source when narrowing into items-mode).
    --
    -- picker_opts is special: most call sites want to *patch* a few
    -- knobs (cwd, pattern, …) rather than wipe out the node-level
    -- defaults the leaf author set up. Deep-merge it so call sites
    -- only declare what they're changing. Either side may be a table
    -- or a function returning a table (functions are evaluated lazily
    -- with the live ctx, matching the renderer's own contract). To
    -- replace the node's picker_opts wholesale, pass vim.NIL.
    local po_override = overrides.picker_opts
    if po_override ~= nil and po_override ~= vim.NIL and node.picker_opts then
      local base = node.picker_opts
      node.picker_opts = function(ctx)
        local b = type(base) == "function" and base(ctx) or base
        local o = type(po_override) == "function" and po_override(ctx)
                                                    or po_override
        return vim.tbl_deep_extend("force", b or {}, o or {})
      end
      overrides = vim.tbl_extend("force", {}, overrides)
      overrides.picker_opts = nil
    end
    for k, v in pairs(overrides) do
      if v == vim.NIL then node[k] = nil else node[k] = v end
    end
  end
  node.presentation = presentation
  -- 阶段2 Commit 4: the picker_apply stage goes through the injectable
  -- applier seam (default = renderer). navigate wraps this in a transaction;
  -- direct M.open callers get the same render with the default applier.
  local previous_target = surface_open_target
  surface_open_target = id
  local ok, err = pcall(
    M._picker_applier, node, M.ctx, snapshot, M._last_frame_ctx)
  surface_open_target = previous_target
  if not ok then error(err, 0) end
end

function M.replace(id, snapshot)
  if not tree.has(id) then
    log(("unknown node: %s"):format(id), vim.log.levels.ERROR)
    return
  end
  local presentation
  snapshot, presentation = resolve_frame_presentation(id, snapshot, nil)
  stack.replace_top(id, M.ctx, snapshot)
  local node = vim.tbl_extend("force", { _id = id }, tree.get(id))
  node.presentation = presentation
  M._picker_applier(node, M.ctx, snapshot, M._last_frame_ctx)
end

-- 阶段2 Commit 4: the default picker_apply implementation — bridges the
-- resolved node to the renderer (which calls the configured backend). Swap
-- router._picker_applier to inject a stub (tests) or a failing applier
-- (PC-1 rollback proof).
function M._default_picker_applier(node, run_ctx, snapshot, _frame_ctx)
  get_renderer()(node, run_ctx, snapshot)
end
M._picker_applier = M._default_picker_applier

-- 阶段2 Commit 4: chrome refresh stage (breadcrumb / status). Currently the
-- renderer applies chrome inline; this is a named stage seam so the
-- three-stage order is observable and later commits can hoist chrome here.
function M._chrome_refresh() end

-- 阶段2 Commit 1: the genuine-exit teardown chain, extracted from the 阶段1
-- go_back stack-bottom branch so both go_back and _dispatch_close("abort")
-- share one implementation. Order is load-bearing:
--   teardown View → reset stack + ctx → refocus origin → clear origin.
-- The picker is lazily required inside the fn (NOT at module top) to avoid a
-- load cycle router → picker → router; if picker is unreachable we degrade to
-- a plain reset + refocus rather than blowing up.
local function teardown_to_origin()
  local origin_win = M._origin_win
  local session = M._active_session
  -- Clear ownership before asking the backend to close. Backend teardown may
  -- synchronously or asynchronously report `abort` back into Router; making
  -- this step idempotent prevents that callback from closing a newer session.
  M._active_session = nil
  pcall(require("router.backend").capability, "abort", session)
  stack.reset()
  M.ctx = ctx_mod.new()
  if origin_win and vim.api.nvim_win_is_valid(origin_win) then
    pcall(vim.api.nvim_set_current_win, origin_win)
  end
  M._origin_win = nil
end

-- 阶段2 Commit 1: single close-reason dispatch (pure addition this commit;
-- backend on_close routes here in Commit 2). reason ∈ {abort, replaced,
-- dismissed_overlay} (frozen contract §5) — router decides abort vs keep:
--   * abort             → genuine exit: teardown_to_origin().
--   * replaced          → top swapped in place; keep the stack.
--   * dismissed_overlay → an overlay closed; parent frame stays.
-- Every dispatch records M._last_close_reason — the persistent,
-- transaction-OUTSIDE symbol R5 asserts on (§8.5/§8.8). Unknown reasons are
-- recorded but otherwise no-op (defensive; never raise).
function M._dispatch_close(reason)
  M._last_close_reason = reason
  if reason == "abort" then
    teardown_to_origin()
  end
  -- replaced / dismissed_overlay / unknown: keep the stack as-is.
end

-- 阶段2 Commit 2: navigation-transaction guard. Replaces the retired
-- sequence-counter + deferred-abort + skip-counter side channels. A
-- navigation that closes the main view only to immediately re-open another
-- frame (dive / menu open / scope chooser / source hand-off) flags the *next*
-- close with the reason it expects, so on_close suppresses the abort and keeps
-- the stack. The counter preserves the old multi-handoff semantics (several
-- closes can chain in one synchronous block; queue one expected reason per
-- setter).
--
-- M._nav_txn is forward-declared here; Commit 4 fleshes it out with
-- pre_snapshot / stage for the full three-stage transaction. The
-- expected_close_reason field is the transaction-INSIDE symbol (§8.8).
M._nav_txn = nil

-- Arm the transaction guard: a navigation that re-opens flags the *next*
-- close with the reason it expects (§8.8 transaction-INSIDE symbol
-- expected_close_reason is the reason STRING). `.pending` is the suppress
-- counter — several closes can chain in one synchronous block, so queue one
-- per setter; each on_close consumes one.
function M._begin_nav(reason)
  M._nav_txn = M._nav_txn or {}
  M._nav_txn.expected_close_reason = reason or "replaced"
  M._nav_txn.pending = (M._nav_txn.pending or 0) + 1
end

-- Consume one pending expected-close reason if the transaction guard has any.
-- Returns the reason string to dispatch (suppressing abort), or nil when no
-- transaction is pending (the caller then treats it as abort).
function M._consume_expected_close()
  local txn = M._nav_txn
  if not txn then return nil end
  local p = txn.pending
  if type(p) == "number" and p > 0 then
    txn.pending = (p > 1) and (p - 1) or nil
    return txn.expected_close_reason or "replaced"
  end
  return nil
end

-- 阶段2 Commit 3: is the picker view currently alive? Used to decide the
-- container hint for `open` (fresh when nothing is up, reuse otherwise).
-- Lazy + pcall (load-cycle / picker-absent safe); defaults to false.
local function view_is_alive()
  local ok, alive = pcall(
    require("router.backend").capability, "is_alive", M._active_session)
  return ok and alive == true
end

-- 阶段2 Commit 4: three-stage navigation transaction.
--   mutate_stack → picker_apply → chrome_refresh
-- body() performs the first two stages (it mutates the stack and calls the
-- injectable M._picker_applier for the apply). Before running, the live frame
-- list is deep-snapshotted into M._nav_txn.pre_snapshot; if body() raises, the
-- stack is rolled back and the transaction cleared (PC-1, failure injectable).
-- On success the chrome_refresh stage runs and the transaction clears.
-- expected_reason is the §8.8 transaction-INSIDE symbol, observable while the
-- transaction is in flight.
function M._run_txn(expected_reason, body)
  local pre = stack.snapshot_frames()
  -- 加固 (RC): a navigation handoff may have armed a close-suppression guard
  -- (_begin_nav → .pending / .expected_close_reason) BEFORE this transaction.
  -- Do not clobber it — carry the prior guard fields into the txn table and
  -- restore them when the transaction clears, so the pending survives.
  local prior = M._nav_txn or {}
  M._nav_txn = {
    pre_snapshot = pre,
    expected_close_reason = expected_reason or prior.expected_close_reason,
    pending = prior.pending,
    stage = "mutate_stack",
  }
  local ok, err = pcall(function()
    -- mutate_stack + picker_apply happen inside body (open/replace push then
    -- apply via the injectable applier).
    body()
    M._nav_txn.stage = "chrome_refresh"
    M._chrome_refresh()
  end)
  if not ok then
    -- rollback to the pre-transaction frame list.
    stack.restore_frames(pre)
    log("navigate txn rolled back: " .. tostring(err), vim.log.levels.ERROR)
  end
  -- Clear the transaction-scoped fields but preserve any pending close guard
  -- (it outlives the transaction — the close happens after navigate returns).
  if M._nav_txn and M._nav_txn.pending then
    M._nav_txn = {
      pending = M._nav_txn.pending,
      expected_close_reason = M._nav_txn.expected_close_reason,
    }
  else
    M._nav_txn = nil
  end
  return ok
end

-- 阶段2 Commit 3/4: M.navigate{kind,...} — the single navigation declaration.
-- Computes the container hint (frame_ctx.container ∈ fresh|reuse|subpicker,
-- frozen §1) + the expected close reason per §8.6, and runs stack-mutating
-- kinds inside the three-stage transaction. M._last_frame_ctx exposes the
-- computed hint for tests / chrome. kind ∈ open/narrow/back/abort/menu/dive/
-- replace.
--
--   kind   | container          | expected on_close
--   -------|--------------------|------------------
--   open   | fresh|reuse(alive) | —
--   back>1 | reuse              | — (zero on_close)
--   back==1| (teardown)         | abort
--   narrow | reuse              | —
--   menu   | subpicker          | dismissed_overlay
--   dive   | reuse              | replaced
--   replace| reuse              | replaced
--   abort  | (teardown)         | abort
function M.navigate(nav)
  nav = nav or {}
  local kind = nav.kind
  local fc = { kind = kind }

  if kind == "open" then
    fc.container = view_is_alive() and "reuse" or "fresh"
    M._last_frame_ctx = fc
    M._run_txn(nil, function()
      M.open(nav.to_id, nav.ctx_init, nav.snapshot, nav.overrides)
    end)
    return
  elseif kind == "back" then
    if stack.depth() > 1 then
      fc.container = "reuse"
    end
    M._last_frame_ctx = fc
    -- go_back's stack-bottom branch is a teardown/abort (not a re-apply); its
    -- depth>1 path mutates + re-applies. Either way it is its own atomic unit.
    M.go_back()
    return
  elseif kind == "abort" then
    M._last_frame_ctx = fc
    M.abort()
    return
  elseif kind == "narrow" then
    fc.container = "reuse"
    fc.from_id = nav.from_id
    fc.expected_close_reason = "replaced"
    M._last_frame_ctx = fc
    -- 内容级二态(source vs items)归 picker(契约4)。router 只把 subset
    -- 透传给 applier;实装在 Commit 6。这里仅落 frame_ctx + 事务。
    M._run_txn("replaced", function() M._apply_narrow(nav) end)
    return
  elseif kind == "menu" then
    fc.container = "subpicker"
    fc.expected_close_reason = "dismissed_overlay"
    M._last_frame_ctx = fc
    -- overlay 生命周期在 Commit 5 接 picker.new_subpicker;这里仅落 frame_ctx。
    M._open_menu(nav)
    return
  elseif kind == "dive" then
    fc.container = "reuse"
    fc.expected_close_reason = "replaced"
    M._last_frame_ctx = fc
    M._run_txn("replaced", function() M._apply_dive(nav) end)
    return
  elseif kind == "replace" then
    fc.container = "reuse"
    fc.expected_close_reason = "replaced"
    M._last_frame_ctx = fc
    M._run_txn("replaced", function() M.replace(nav.to_id, nav.snapshot) end)
    return
  else
    log(("navigate: unknown kind %s"):format(tostring(kind)), vim.log.levels.ERROR)
    M._last_frame_ctx = fc
    return
  end
end

-- 阶段2 Commit 3 seams (filled in by later commits):
--   _apply_narrow → Commit 6 (subset/from_id to picker)
--   _open_menu    → Commit 5 (picker.new_subpicker overlay)
--   _apply_dive   → Commit 7 (dive as first-class navigate)
-- For now they delegate to the existing in-place paths so behavior is
-- unchanged; the kind dispatch + frame_ctx is what this commit adds.
-- 阶段2 Commit 6: narrow dispatch (裁决1 + 契约4). Push a narrowed breadcrumb
-- frame (label = query) onto the parent's node, then apply the captured subset
-- in place via picker.apply. Router carries ONLY {subset, from_id} — the
-- source-backed vs custom-item two-state decision (how to feed the subset to
-- the matcher) lives entirely in the picker. Router never touches source /
-- vim.NIL / finder overrides for narrowing anymore.
-- nav fields: subset (materialized items, self-contained), from_id (parent
-- frame id), query (breadcrumb label / prompt reset).
-- Render a materialized narrow subset onto the live picker view IN PLACE.
-- Shared by _apply_narrow (first narrow into a layer) and _restore_narrow
-- (go-back peeling one narrow layer at a time). The target narrow frame MUST
-- already be the stack top so the recomposed breadcrumb includes its query.
function M._render_narrow_subset(subset, from_id)
  -- Recompose the breadcrumb status pill from the current stack. narrow is an
  -- IN-PLACE picker update (no re-open through backend / adapter, which is what
  -- normally composes opts.status from the breadcrumb), so without this the
  -- picker keeps showing the parent breadcrumb. Mirror the adapter shape
  -- EXACTLY (backend.lua): each left segment becomes an { icon, label } chip
  -- (icon via footer.crumb_icon — identity by shape) and right is the cwd chip.
  local footer = require("router.footer")
  local left = {}
  for i, seg in ipairs(M.breadcrumb_segments()) do
    left[i] = { icon = footer.crumb_icon(seg), label = seg, kind = footer.crumb_kind(seg) }
  end
  local status = {
    left  = left,
    right = { icon = vim.fn.nr2char(0xF07C),
              label = vim.fn.fnamemodify(
                M.current_source_root() or vim.fn.getcwd(), ":~"),
              kind = "nav" },
  }

  -- picker_apply: hand the subset to the picker; it owns content-level
  -- two-state. source intentionally nil — the subset is already materialized.
  local applied = require("router.backend").capability("apply_narrow", {
    subset = subset, from_id = from_id, status = status,
    source_root = M.current_source_root(),
    snapshot = { prompt = "" }, frame_ctx = M._last_frame_ctx,
  }, M._active_session)
  if applied == nil then
    log("narrow: picker.apply unavailable", vim.log.levels.ERROR)
  end
end

function M._apply_narrow(nav)
  local from_id = nav.from_id or M.current()
  if not from_id then
    log("narrow: no from_id and no current frame", vim.log.levels.ERROR)
    return
  end
  -- mutate_stack: push the narrowed layer (same node id, query as breadcrumb).
  -- Search scope belongs to the frame, so nested narrows and transaction
  -- rollback carry it through stack.snapshot_frames() with no global side
  -- channel that could outlive a failed apply.
  local parent = stack.top()
  local source_root = M.current_source_root() or vim.fs.normalize(vim.fn.getcwd())
  local narrow_snapshot = { prompt = "" }
  if parent and parent.picker_snapshot
      and parent.picker_snapshot.presentation ~= nil then
    narrow_snapshot.presentation = vim.deepcopy(
      parent.picker_snapshot.presentation)
  end
  stack.push(from_id, M.ctx, narrow_snapshot, nav.query)
  -- Record the subset on the frame so go-back can RESTORE this exact narrowed
  -- layer. Without it, <C-o> re-opens the source node (e.g. live grep top) and
  -- every intermediate narrow layer collapses at once — the user-reported
  -- "narrow a → narrow b → <C-o> jumps straight back to blank live grep
  -- instead of the a-results layer".
  local top = stack.top()
  if top then
    top.source_root = source_root
    top.narrow = { subset = nav.subset, from_id = from_id, query = nav.query }
  end
  M._render_narrow_subset(nav.subset, from_id)
end

-- Restore a narrow layer in place on go-back. The frame is already the stack
-- top (go_back popped only the layer we left); re-render its captured subset.
function M._restore_narrow(frame)
  if not (frame and frame.narrow) then return end
  M._render_narrow_subset(frame.narrow.subset, frame.narrow.from_id or frame.id)
end

-- 阶段2 Commit 5: open a menu as an overlay via picker.new_subpicker. The
-- overlay does NOT enter the router stack (it is "used and discarded"); the
-- parent frame stays. overlay_spec follows the frozen contract §3:
--   { items, format(item)->str, keys(map), on_choice(fn), on_dismiss(fn) }
-- on_dismiss (Esc) routes _dispatch_close("dismissed_overlay") so the parent
-- survives (RB-06/07/10). router owns the menu view id for lifecycle.
-- nav fields: to_id (parent), items, format, keys, on_choice.
function M._open_menu(nav)
  -- 用户决策 2026-06-01: action/scope 菜单渲染回退为完整 styled volt picker
  -- (matcher 模糊 + 主样式) — 优先 picker.new_menu;picker 侧未更新时回退
  -- new_subpicker 轻量浮层。两者同契约(items/format/title/keys/on_choice/
  -- on_dismiss),菜单仍不进栈、不 clobber 父 view。
  -- overlay_spec follows the finalized contract (charter §8.7.1, SHA 92738d3):
  -- items/format/on_choice required; title/keys/on_dismiss optional. The
  -- picker guarantees "destroy overlay float THEN call on_choice" and owns
  -- parent focus return — router does no manual refocus. on_dismiss carries a
  -- reason ∈ chosen|dismissed_overlay; only a genuine dismiss routes the
  -- dismissed_overlay close (chosen is already handled by on_choice).
  local overlay_spec = {
    title  = nav.title or " Menu ",
    items  = nav.items or {},
    format = nav.format or function(it)
      return (it and (it.text or it.desc)) or tostring(it)
    end,
    keys   = nav.keys or {},
    on_choice = function(item)
      M._menu_view_id = nil
      if type(nav.on_choice) == "function" then
        pcall(nav.on_choice, item)
      end
    end,
    on_dismiss = function(reason)
      M._menu_view_id = nil
      M._dispatch_close(reason or "dismissed_overlay")
    end,
  }
  M._menu_view_id = require("router.backend").capability(
    "open_menu", nav.to_id, overlay_spec)
  if M._menu_view_id == nil then
    log("menu: backend open_menu unavailable", vim.log.levels.ERROR)
  end
end

-- 阶段2 Commit 7 (Q5): dive is a first-class navigate kind. The navigation
-- action lives here; the target resolution (item → dir + breadcrumb chips)
-- stays in explore.dive_segments via the renderer's _dive — router does NOT
-- move that domain knowledge. dive is reuse/in-place (same View, swapped
-- content), so it runs inside the transaction for atomic rollback.
function M._apply_dive(nav)
  get_renderer()  -- ensure the renderer module is resolvable
  local ok, renderer = pcall(require, "router.renderer")
  if ok and renderer and type(renderer._dive) == "function" then
    renderer._dive(nav.item or {}, M)
  else
    log("dive: renderer._dive unavailable", vim.log.levels.ERROR)
  end
end

function M.go_back()
  -- 阶段1 (裁决3): stack-bottom back/ctrl-o == abort. Decided in router,
  -- not backend — backend no longer knows about depth. With at most one
  -- frame on the stack there is no previous frame to re-open, so this is a
  -- genuine exit: tear down the active picker View immediately (NOT via the
  -- 30ms on_close defer, so no float lingers), reset the stack + ctx, then
  -- return focus to the origin window.
  if stack.depth() <= 1 then
    -- stack-bottom = abort: teardown, no re-apply, nothing to roll back. This
    -- path stays OUTSIDE the transaction (RB-04, 阶段1).
    teardown_to_origin()
    return
  end
  -- RC-2.1: depth>1 back mutates the stack (pop+pop) and re-applies the parent
  -- frame. Wrap it in the three-stage transaction so a failing re-apply rolls
  -- the stack back to the pre-back snapshot (PC-1 now covers back, not just
  -- open/narrow/dive/replace). All go_back callers (navigate, handle_after,
  -- backend) get rollback uniformly because the wrap lives in go_back itself.
  M._run_txn(nil, function()
    stack.pop()
    local prev = stack.top()
    if not prev then return end
    -- Returning INTO a narrowed layer: restore its captured subset in place and
    -- KEEP it on the stack, so <C-o> peels narrow layers one at a time (b → a →
    -- … ). Only when the frame we land on is the source node's own frame
    -- (no .narrow) do we fall through to a full re-open (e.g. the blank live
    -- grep top).
    if prev.narrow then
      M.ctx = vim.deepcopy(prev.ctx_snapshot)
      M._restore_narrow(prev)
      return
    end
    stack.pop()
    M.ctx = vim.deepcopy(prev.ctx_snapshot)
    local node = tree.get(prev.id)
    if node and type(node.on_back) == "function" then
      local ok, err = pcall(node.on_back, M.ctx)
      if not ok then log("on_back error: " .. tostring(err), vim.log.levels.ERROR) end
    end
    -- Preserve the previous frame's explicit breadcrumb label/chip (e.g. a
    -- narrowed layer's query, or a grep-word cword) so going back doesn't
    -- drop them.
    local overrides = prev.open_overrides and vim.deepcopy(prev.open_overrides) or nil
    if prev.label or prev.chip then
      overrides = overrides or {}
      overrides.breadcrumb_label = prev.label
      overrides.breadcrumb_chip = prev.chip
    end
    -- Clear the prompt on back. The previous frame's snapshot.prompt is the
    -- query the user typed before they dove forward; restoring it would
    -- re-apply that filter at the upper level, which feels like the layer
    -- "didn't reset" — counter to the user's mental model of <C-o> as a
    -- fresh return to that layer. Cursor / selected indices in the
    -- snapshot are still useful for highlighting where the user came from,
    -- so keep them and only drop the prompt.
    local snap_for_back = prev.picker_snapshot
    if type(snap_for_back) == "table" then
      snap_for_back = vim.tbl_extend("force", {}, snap_for_back, { prompt = "" })
    else
      snap_for_back = { prompt = "" }
    end
    M.open(prev.id, nil, snap_for_back, overrides)
  end)
end

function M.abort()
  teardown_to_origin()
end

function M.current()
  local top = stack.top()
  return top and top.id or nil
end

function M.depth()
  return stack.depth()
end

--- Id of the node currently on top of the router stack (nil if none).
function M.current_node_id()
  local top = stack.top()
  return top and top.id or nil
end

--- Open the file navigator revealing the current buffer (flat, scoped to its
--- directory, file preselected). See router.explore.reveal_args.
--- NOTE: preselect (cursor placement on the file row) is best-effort only.
--- No new snapshot/row-matching machinery is added; the file simply appears
--- in the list among its siblings if row-by-name preselection is unsupported.
function M.reveal()
  local args = require("router.explore").reveal_args(vim.api.nvim_buf_get_name(0))
  M.abort()
  M.open("files_explore_flat", args.ctx_init,
    args.preselect and { prompt = "" } or nil,
    args.chip and { breadcrumb_chip = args.chip } or nil)
end

--- Open the file navigator. Single entry that resolves to one of the four
--- twin nodes based on (target, mode); ctx.nav.scope is seeded from
--- opts.scope or cwd so dive chips render relative to that root. In-picker
--- <M-t> / <C-r> swap target/mode after open.
---
--- opts:
---   target = "file" | "dir"          (default "file")
---   mode   = "recursive" | "flat"    (default "recursive")
---   scope  = { dir, ... }            (default { cwd })
---   chip   = string                  (optional breadcrumb chip override)
---   node   = string                  (escape hatch: use this node id directly)
function M.explore(opts)
  opts = opts or {}
  local target = opts.target or "file"
  local mode   = opts.mode   or "recursive"
  local node = opts.node
  if not node then
    if target == "dir" then
      node = (mode == "flat") and "dirs_explore_flat" or "dirs_explore"
    else
      node = (mode == "flat") and "files_explore_flat" or "files_explore"
    end
  end
  if not tree.has(node) then
    log(("router.explore: unknown node: %s"):format(tostring(node)), vim.log.levels.ERROR)
    return
  end
  M.abort()
  local nav = {
    scope  = opts.scope or { vim.uv.cwd() },
    mode   = mode,
    target = target,
  }
  M.open(node, { nav = nav }, nil,
    opts.chip and { breadcrumb_chip = opts.chip } or nil)
end

-- Per-frame title list. Used by backends that want to render the
-- breadcrumb as separate pills / chips instead of one joined string.
function M.breadcrumb_segments()
  local frames = stack.breadcrumb_frames()
  local parts = {}
  for _, f in ipairs(frames) do
    -- Explicit per-frame label replaces the node title (e.g. a narrowed
    -- layer's query); otherwise use the node title.
    if f.label and f.label ~= "" then
      parts[#parts + 1] = f.label
    else
      local node = tree.get(f.id)
      local title = node and node.title or f.id
      if type(title) == "function" then
        local ok, t = pcall(title, M.ctx)
        title = ok and t or f.id
      end
      parts[#parts + 1] = title
    end
    -- An additive chip (e.g. the grep-word cword) appends after the title.
    if f.chip and f.chip ~= "" then
      parts[#parts + 1] = f.chip
    end
  end
  return parts
end

function M.breadcrumb()
  local cfg = config.get()
  local s = table.concat(M.breadcrumb_segments(), " > ")
  if #s > cfg.breadcrumb_max_len then
    s = s:sub(1, math.floor(cfg.breadcrumb_max_len / 2)) .. "…" ..
        s:sub(-math.floor(cfg.breadcrumb_max_len / 2))
  end
  return s
end

function M.register_node(id, spec)
  tree.register_node(id, spec)
end

function M.register_subtree(name, spec)
  tree.register_subtree(name, spec)
end

--- Register a named picker backend for use with setup({ backend = name }).
--- The backend must provide pick(opts), where opts is Router's public
--- snacks-shaped picker specification.
function M.register_backend(name, backend)
  return require("router.backend").register(name, backend)
end

function M.register_source(spec)
  return require("router.extensions").register(spec)
end

function M.update_picker_snapshot(snapshot)
  local top = stack.top()
  if not top then return end
  local next_snapshot = vim.deepcopy(snapshot or {})
  -- Picker implementations commonly report only prompt/cursor/selection.
  -- Presentation is Router-owned and must survive those incremental reports.
  if next_snapshot.presentation == nil
      and top.picker_snapshot
      and top.picker_snapshot.presentation ~= nil then
    next_snapshot.presentation = vim.deepcopy(top.picker_snapshot.presentation)
  end
  stack.update_top_picker_snapshot(next_snapshot)
end

--- Commit the resolved search root to the active navigation frame. The field
--- is intentionally outside picker_snapshot: query/selection refreshes may
--- replace that snapshot, while source scope changes only with navigation.
function M.update_source_root(root)
  local top = stack.top()
  if not top then return nil end
  top.source_root = root and vim.fs.normalize(vim.fn.expand(root)) or nil
  return top.source_root
end

--- Return the active frame's semantic search root.
function M.current_source_root()
  local top = stack.top()
  return top and top.source_root or nil
end

--- Merge a runtime presentation update into the active frame without losing
--- its prompt/cursor/selection snapshot. Picker adapters call this after a
--- successful presentation action; the returned state is fully normalized.
function M.update_presentation(patch)
  local top = stack.top()
  if not top then return nil end
  local picker_snapshot = vim.deepcopy(top.picker_snapshot or {})
  picker_snapshot.presentation = require("router.presentation").resolve(
    picker_snapshot.presentation, patch)
  stack.update_top_picker_snapshot(picker_snapshot)
  return vim.deepcopy(picker_snapshot.presentation)
end

--- Return the active frame's normalized presentation without exposing the
--- navigation frame/storage shape to backend adapters.
function M.current_presentation()
  local top = stack.top()
  local state = top and top.picker_snapshot
    and top.picker_snapshot.presentation or nil
  return state and vim.deepcopy(state) or nil
end

--- Interpret Esc against Router-owned semantic state. Backends report their
--- live view snapshot and execute only the returned local projection effect;
--- navigation/close decisions remain inside Router.
function M.dismiss(context)
  context = context or {}
  if type(context.snapshot) == "table" then
    M.update_picker_snapshot(context.snapshot)
  end
  local presentation = M.current_presentation()
  if presentation and presentation.focus == "preview" then
    local next_state = M.update_presentation({ focus = "list" })
    return { kind = "presentation", presentation = next_state }
  end
  local query = context.query
  if query == nil and type(context.snapshot) == "table" then
    query = type(context.snapshot.query) == "table"
        and context.snapshot.query.pattern
      or context.snapshot.prompt or context.snapshot.pattern
  end
  if query ~= nil and tostring(query) ~= "" then
    local top = stack.top()
    local cleared = vim.deepcopy(top and top.picker_snapshot or context.snapshot or {})
    cleared.prompt = ""
    cleared.pattern = ""
    if type(cleared.query) == "table" then
      cleared.query.pattern = ""
    end
    M.update_picker_snapshot(cleared)
    return { kind = "clear_query", query = "" }
  end
  if stack.depth() > 1 then
    M.go_back()
    return { kind = "back" }
  end
  M.go_back()
  return { kind = "close" }
end

--- Apply one semantic presentation action to the active frame. This is the
--- only runtime reducer used by picker adapters; rendering backends report
--- layout context but never mutate Router state themselves.
function M.reduce_presentation(action, context)
  local top = stack.top()
  if not top then return nil end
  local picker_snapshot = vim.deepcopy(top.picker_snapshot or {})
  picker_snapshot.presentation = require("router.presentation").reduce(
    picker_snapshot.presentation, action, context)
  stack.update_top_picker_snapshot(picker_snapshot)
  return vim.deepcopy(picker_snapshot.presentation)
end

--- Resolve concrete preview capability and commit the normalized state to the
--- active frame. Renderers report capability; Router remains the state owner.
function M.finalize_presentation(state, actual_available)
  local normalized = require("router.presentation").finalize(
    state, actual_available)
  local top = stack.top()
  if top then
    local picker_snapshot = vim.deepcopy(top.picker_snapshot or {})
    picker_snapshot.presentation = vim.deepcopy(normalized)
    stack.update_top_picker_snapshot(picker_snapshot)
  end
  return normalized
end

--- Return an immutable-by-copy view of the Router navigation frames.
function M.stack_snapshot()
  return stack.snapshot_frames()
end

-- 阶段2 Commit 8: workspace-facing seams (Q6 temporary freeze; R2 confirms /
-- tweaks when workspace收口).
--
-- refresh_active() — re-apply the active frame's node in place (no new frame).
-- Used by workspace when project/scope state changes and the live picker
-- should reflect it without a fresh navigation. No-op when nothing is active.
function M.refresh_active()
  local top = stack.top()
  if not top then return end
  local node = vim.tbl_extend("force", { _id = top.id }, tree.get(top.id) or {})
  node.presentation = require("router.presentation").resolve(
    config.get().presentation,
    node.presentation,
    top.picker_snapshot and top.picker_snapshot.presentation)
  -- RC-2.2: refresh is an in-place re-apply of the SAME frame — not a
  -- navigation. Pass a dedicated frame_ctx instead of the stale
  -- M._last_frame_ctx (which may be a prior dive/open hint and could mislead
  -- an injected applier's container decision). No close reason: refresh fires
  -- no on_close.
  M._picker_applier(node, M.ctx, top.picker_snapshot,
    { kind = "refresh", container = "reuse" })
end

-- invalidate_items() — full clear of the renderer's items cache so the next
-- apply re-resolves node.items (e.g. after workspace adds/removes a project).
function M.invalidate_items()
  local ok, renderer = pcall(require, "router.renderer")
  if ok and renderer and type(renderer.invalidate_items_cache) == "function" then
    renderer.invalidate_items_cache(nil)  -- nil = clear all
  end
end

---@param after string|function|nil
---@param current_node_id string
---@param picker any|nil
function M.handle_after(after, current_node_id, picker)
  if after == nil or after == "stay" then
    return
  elseif after == "refresh" then
    -- Stay in the picker but re-run the finder so the action's mutation
    -- (e.g. clipboard delete) is reflected immediately instead of
    -- waiting until the user closes and reopens the picker.
    if picker and picker.find then
      pcall(picker.find, picker, { refresh = true })
    end
  elseif after == "close" then
    if picker and picker.close then pcall(picker.close, picker) end
    M.abort()
  elseif after == "back" then
    if picker and picker.close then pcall(picker.close, picker) end
    M.go_back()
  elseif type(after) == "string" then
    if picker and picker.close then pcall(picker.close, picker) end
    M.open(after)
  elseif type(after) == "function" then
    local ok, err = pcall(after, M.ctx, picker, current_node_id)
    if not ok then
      log("after fn error: " .. tostring(err), vim.log.levels.ERROR)
    end
  end
end

M._registered_command = nil
M._registered_keymap = nil
M._registered_explore_command = nil

local function unregister_entry()
  if M._registered_command then
    pcall(vim.api.nvim_del_user_command, M._registered_command)
    M._registered_command = nil
  end
  if M._registered_keymap then
    pcall(vim.keymap.del, "n", M._registered_keymap)
    M._registered_keymap = nil
  end
  if M._registered_explore_command then
    pcall(vim.api.nvim_del_user_command, M._registered_explore_command)
    M._registered_explore_command = nil
  end
end

local EXPLORE_MODES = {
  file     = { target = "file", mode = "recursive" },
  flat     = { target = "file", mode = "flat"      },
  dir      = { target = "dir",  mode = "recursive" },
  dir_flat = { target = "dir",  mode = "flat"      },
}

local function register_entry(cfg)
  if cfg.entry_command and cfg.entry_command ~= "" then
    vim.api.nvim_create_user_command(cfg.entry_command, function(opts)
      -- Trim surrounding whitespace so user keymaps like
      -- "<cmd> Router foo <CR>" (with stray spaces) still resolve.
      local id = (opts.args or ""):gsub("^%s+", ""):gsub("%s+$", "")
      if id == "" then id = "root" end
      if not tree.has(id) then
        log(("unknown node: %s"):format(id), vim.log.levels.ERROR)
        return
      end
      M.abort()
      M.open(id)
    end, {
      nargs = "?",
      complete = function(arglead)
        local out = {}
        for _, id in ipairs(tree.list_ids()) do
          if id:find(arglead, 1, true) == 1 then table.insert(out, id) end
        end
        table.sort(out)
        return out
      end,
      desc = "Router: open node (default 'root')",
    })
    M._registered_command = cfg.entry_command
  end

  if cfg.entry_keymap and cfg.entry_keymap ~= "" then
    vim.keymap.set("n", cfg.entry_keymap, function()
      M.abort()
      M.open("root")
    end, { desc = "Router: open root", silent = true })
    M._registered_keymap = cfg.entry_keymap
  end

  if cfg.explore_command and cfg.explore_command ~= "" then
    vim.api.nvim_create_user_command(cfg.explore_command, function(opts)
      local arg = (opts.args or ""):gsub("^%s+", ""):gsub("%s+$", "")
      if arg == "" then arg = "file" end
      local cfg_mode = EXPLORE_MODES[arg]
      if not cfg_mode then
        log(("%s: unknown mode '%s' (use: file|flat|dir|dir_flat)"):format(
          cfg.explore_command, arg), vim.log.levels.ERROR)
        return
      end
      M.explore(cfg_mode)
    end, {
      nargs = "?",
      complete = function() return { "file", "flat", "dir", "dir_flat" } end,
      desc = "Open file navigator (mode: file|flat|dir|dir_flat)",
    })
    M._registered_explore_command = cfg.explore_command
  end
end

function M.setup(user)
  local cfg = config.setup(user)
  require("router.backend").resolve(cfg.backend)
  unregister_entry()
  register_entry(cfg)
  -- Global premium-chrome hook on Snacks.picker.pick so pickers
  -- opened outside router (workspace.nvim's :TabFind / :TabGrep,
  -- direct Snacks.picker.* calls, …) get the same chrome cleanup
  -- the router renderer applies.
  --
  -- Unconditional uninstall before conditional reinstall — so a
  -- runtime re-setup that flips `theme.preset` from "premium" back to
  -- "classic" actually drops the hook (otherwise the previous
  -- install would persist and keep applying chrome under classic).
  local chrome = require("router.chrome")
  chrome.uninstall_global_hook()
  if cfg.theme and cfg.theme.preset == "premium" then
    chrome.install_global_hook()
    if not (_G.Snacks and _G.Snacks.picker) then
      -- snacks not loaded yet — retry once on the next tick.
      vim.schedule(function() chrome.install_global_hook() end)
    end
  end
  return M
end

M._internal = {
  config = config,
  ctx = ctx_mod,
  stack = stack,
  tree = tree,
}

return M
