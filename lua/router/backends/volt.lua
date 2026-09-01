-- Backward-compatibility adapter for setup({ backend = "volt" }).
-- Concrete plugin discovery lives at this boundary, outside router.backend.
local M = { name = "volt" }

local function is_volt_session(session)
  return type(session) == "table" and session.id ~= nil
    and type(session.teardown) == "function"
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
  -- as an explicit backend handoff: close the Router-owned predecessor with a
  -- replacement reason, then return the concrete Snacks picker as the new
  -- session handle. This keeps the unavoidable container swap out of
  -- volt-picker.update_session's content-level rebuild path.
  if is_fallback then
    if is_volt_session(active_session) and type(picker.destroy) == "function" then
      picker.destroy(active_session, "replaced")
    elseif type(active_session) == "table" and type(active_session.close) == "function" then
      pcall(active_session.close, active_session)
    end
    local Snacks = _G.Snacks
    assert(Snacks and Snacks.picker, "fallback source requires Snacks.picker")
    if type(Snacks.picker) == "function" then
      return Snacks.picker(source, opts)
    end
    assert(type(Snacks.picker.pick) == "function",
      "fallback source requires Snacks.picker.pick")
    return Snacks.picker.pick(source, opts)
  end

  -- Returning from a Snacks-owned fallback to a Volt-rendered node is the
  -- inverse handoff. Dispose that exact session before Volt applies/builds.
  if active_session ~= nil and not is_volt_session(active_session)
      and type(active_session.close) == "function" then
    pcall(active_session.close, active_session)
  end

  local core = require("router.backend")
  local can, reason = core._volt_can_handle(opts)
  if not can then return nil, reason end

  local ok, adapter = pcall(require, "volt-picker.router_adapter")
  if not ok or not adapter or type(adapter._open_from_snacks_opts) ~= "function" then
    return nil, "volt picker not installed"
  end
  return adapter._open_from_snacks_opts(opts, core._translate(opts))
end

return M
