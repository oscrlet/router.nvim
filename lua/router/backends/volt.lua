-- Backward-compatibility adapter for setup({ backend = "volt" }).
-- Concrete plugin discovery lives at this boundary, outside router.backend.
local M = { name = "volt" }

function M.picker()
  local ok, picker = pcall(require, "volt-picker")
  return ok and picker or nil
end

function M.abort()
  local picker = M.picker()
  if not picker or type(picker.active_view) ~= "function" then return false end
  local view = picker.active_view()
  if view and type(picker.destroy) == "function" then picker.destroy(view, "abort") end
  return true
end

function M.is_alive()
  local picker = M.picker()
  return picker and type(picker.is_alive) == "function" and picker.is_alive() == true
end

function M.apply_narrow(spec)
  local picker = M.picker()
  if not picker or type(picker.apply) ~= "function" then return nil end
  local id = type(picker.active_view_id) == "function" and picker.active_view_id() or nil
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

function M.open_source(name)
  local picker = M.picker()
  if picker and type(picker.FALLBACK_SOURCES) == "table"
      and picker.FALLBACK_SOURCES[name] then
    local Snacks = _G.Snacks
    assert(Snacks and type(Snacks.picker) == "function",
      "fallback source requires Snacks.picker")
    Snacks.picker(name)
    return true
  end
  -- Not handled here: let Router's normal backend.pick path translate and
  -- dispatch the source (including its established Snacks fallback).
  return nil
end

function M.available()
  local ok, adapter = pcall(require, "volt-picker.router_adapter")
  return ok and adapter and type(adapter._open_from_snacks_opts) == "function"
end

function M.pick(opts)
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
