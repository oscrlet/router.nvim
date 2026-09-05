-- Backward-compatibility adapter for setup({ backend = "volt" }).
-- Concrete plugin discovery lives at this boundary, outside router.backend.
local M = { name = "volt" }

local function is_volt_session(session)
  return type(session) == "table" and session.id ~= nil
    and type(session.teardown) == "function"
end

local function handoff_call(handoff, phase, incoming, outgoing, release)
  if type(handoff) == "function" then
    if phase == "prepare" then return handoff(incoming, outgoing, release) end
    return
  end
  local callback = type(handoff) == "table" and handoff[phase] or nil
  if type(callback) == "function" then
    return callback(incoming, outgoing, release)
  end
end

local function release_session(picker, session, reason)
  if is_volt_session(session) and type(picker.destroy) == "function" then
    picker.destroy(session, reason)
  elseif type(session) == "table" and type(session.close) == "function" then
    pcall(session.close, session, reason)
  end
end

local function release_outgoing(picker, active_session)
  release_session(picker, active_session, "replaced")
end

local function perform_handoff(picker, spec, incoming, outgoing)
  local released = false
  local function release()
    if released then return end
    released = true
    release_outgoing(picker, outgoing)
    handoff_call(spec, "commit", incoming, outgoing)
  end
  -- Returning false transfers the release token to an asynchronous readiness
  -- boundary. Any other return keeps the ordinary synchronous handoff.
  if handoff_call(spec, "prepare", incoming, outgoing, release) ~= false then
    release()
  end
end

local function begin_surface_handoff(direction, incoming, outgoing, retire,
    rollback)
  local ok, router = pcall(require, "router")
  if not ok or type(router._begin_surface_handoff) ~= "function" then
    return false
  end
  return router._begin_surface_handoff(
    direction, incoming, outgoing, retire, rollback)
end

function M.picker()
  local ok, picker = pcall(require, "volt-picker")
  return ok and picker or nil
end

function M.abort(session)
  local picker = M.picker()
  if type(session) == "table" and not is_volt_session(session)
      and type(session.close) == "function" then
    pcall(session.close, session)
    return true
  end
  if not picker or type(picker.destroy) ~= "function" then return false end
  local view = session
  if view == nil and type(picker.active_view) == "function" then
    view = picker.active_view()
  end
  if view then picker.destroy(view, "abort") end
  return true
end

function M.is_alive(session)
  if type(session) == "table" and not is_volt_session(session)
      and type(session.close) == "function" then
    return session.closed ~= true
  end
  local picker = M.picker()
  return picker and type(picker.is_alive) == "function"
    and picker.is_alive(session) == true
end

function M.apply_narrow(spec, session)
  if session ~= nil and not is_volt_session(session) then return nil end
  local picker = M.picker()
  if not picker or type(picker.apply) ~= "function" then return nil end
  local id = type(session) == "table" and session.id or nil
  if id == nil and type(picker.active_view_id) == "function" then
    id = picker.active_view_id()
  end
  picker.apply(id, nil, { subset = spec.subset, from_id = spec.from_id,
    status = spec.status, source_root = spec.source_root },
    spec.snapshot, spec.frame_ctx)
  return true
end

function M.open_menu(parent_id, spec)
  local picker = M.picker()
  if not picker then return nil end
  local open = type(picker.new_menu) == "function" and picker.new_menu
    or type(picker.new_subpicker) == "function" and picker.new_subpicker
  return open and open(parent_id, spec) or nil
end

function M.available()
  local ok, adapter = pcall(require, "volt-picker.router_adapter")
  return ok and adapter and type(adapter._open_from_snacks_opts) == "function"
end

function M.pick(opts, active_session)
  local picker = M.picker()
  local source = type(opts) == "table" and opts.source or nil
  local is_fallback = picker and type(picker.FALLBACK_SOURCES) == "table"
    and picker.FALLBACK_SOURCES[source] == true

  -- A window-bound Snacks source cannot reuse Volt's floats. Treat the edge
  -- as an explicit backend handoff. Build the concrete replacement before
  -- releasing the Router-owned predecessor: multigrid clients can otherwise
  -- display the old generation being dismantled while the new grid is still
  -- materializing. Applications may use the private readiness hook to flush
  -- and promote the complete incoming generation before the outgoing close.
  if is_fallback then
    -- Snacks normalizes the option table in place, so retain the application
    -- handoff seam before construction rather than reading a possibly stripped
    -- private field afterwards.
    local handoff = type(opts) == "table" and opts._router_handoff or nil
    local Snacks = _G.Snacks
    assert(Snacks and Snacks.picker, "fallback source requires Snacks.picker")
    local incoming
    if type(Snacks.picker) == "function" then
      incoming = Snacks.picker(source, opts)
    else
      assert(type(Snacks.picker.pick) == "function",
        "fallback source requires Snacks.picker.pick")
      incoming = Snacks.picker.pick(source, opts)
    end
    if not begin_surface_handoff("volt_to_native", incoming, active_session,
        function() release_outgoing(picker, active_session) end,
        function(reason) release_session(picker, incoming, reason) end) then
      perform_handoff(picker, handoff, incoming, active_session)
    end
    return incoming
  end

  local core = require("router.backend")
  local can, reason = core._volt_can_handle(opts)
  if not can then return nil, reason end

  local ok, adapter = pcall(require, "volt-picker.router_adapter")
  if not ok or not adapter or type(adapter._open_from_snacks_opts) ~= "function" then
    return nil, "volt picker not installed"
  end
  local handoff = type(opts) == "table" and opts._router_handoff or nil
  local incoming = adapter._open_from_snacks_opts(opts, core._translate(opts))
  -- Returning from a Snacks-owned fallback to a Volt-rendered node is the
  -- inverse handoff. Dispose the exact predecessor only after the complete
  -- Volt generation has been built (and, when supplied, promoted by hook).
  if active_session ~= nil and not is_volt_session(active_session) then
    if not begin_surface_handoff("native_to_volt", incoming, active_session,
        function() release_outgoing(picker, active_session) end,
        function(reason) release_session(picker, incoming, reason) end) then
      perform_handoff(picker, handoff, incoming, active_session)
    end
  else
    handoff_call(handoff, "prepare", incoming, active_session)
    handoff_call(handoff, "commit", incoming, active_session)
  end
  return incoming
end

return M
