-- Router-owned picker presentation state.
--
-- Backends receive a complete value and render it; they do not infer Router's
-- preview visibility, allocation, list density, or focus intent themselves.
local M = {}

M.defaults = {
  form = "overlay",
  preview = { available = true, visible = true },
  allocation = "balanced",
  list_render = "normal",
  list_density = "comfortable",
  focus = "list",
}

local ENUMS = {
  form = { overlay = true, drawer = true },
  allocation = { list = true, balanced = true, preview = true },
  list_render = { normal = true, compact = true },
  list_density = { comfortable = true, compact = true },
  focus = { list = true, preview = true },
}

local ENUM_LABELS = {
  form = "overlay|drawer",
  allocation = "list|balanced|preview",
  list_render = "normal|compact",
  list_density = "comfortable|compact",
  focus = "list|preview",
}

local ACTIONS = {
  toggle_preview = true,
  cycle_allocation = true,
  toggle_focus = true,
}

local ALLOCATION_NEXT = {
  balanced = "preview",
  preview = "list",
  list = "balanced",
}

local function invalid(path, expected, value)
  local actual = (expected == "boolean" or expected == "table")
    and type(value)
    or tostring(value)
  error(("router presentation.%s: expected %s, got %s")
    :format(path, expected, actual), 0)
end

local function validate_layer(layer)
  if type(layer) ~= "table" then
    invalid("state", "table", layer)
  end
  for key, value in pairs(layer) do
    if key == "preview" then
      if type(value) ~= "table" then invalid("preview", "table", value) end
      for preview_key, preview_value in pairs(value) do
        if preview_key ~= "available" and preview_key ~= "visible" then
          error("router presentation.preview." .. tostring(preview_key)
            .. ": unknown field", 0)
        end
        if type(preview_value) ~= "boolean" then
          invalid("preview." .. preview_key, "boolean", preview_value)
        end
      end
    elseif ENUMS[key] then
      if not ENUMS[key][value] then
        invalid(key, ENUM_LABELS[key], value)
      end
    else
      error("router presentation." .. tostring(key) .. ": unknown field", 0)
    end
  end
end

function M.resolve(...)
  local out = vim.deepcopy(M.defaults)
  for i = 1, select("#", ...) do
    local layer = select(i, ...)
    if layer ~= nil then
      validate_layer(layer)
      out = vim.tbl_deep_extend("force", out, layer)
    end
  end
  validate_layer(out)
  return out
end

--- Intersect desired state with the resolved node/backend preview capability.
--- Allocation and list density remain preferences; only visibility/focus are
--- impossible when no preview can be rendered.
function M.finalize(state, actual_available)
  local out = M.resolve(state)
  out.preview.available = out.preview.available and actual_available == true
  if not out.preview.available then
    out.preview.visible = false
    out.focus = "list"
  elseif not out.preview.visible and out.focus == "preview" then
    out.focus = "list"
  end
  return out
end

local function normalize_context(context)
  context = context or {}
  local mode = context.mode or (context.dual == false and "single" or "dual")
  local dual = context.dual
  if dual == nil then dual = mode == "dual" else dual = dual == true end
  return {
    mode = mode,
    dual = dual,
    focusable = context.focusable ~= false,
  }
end

--- Pure semantic transition. Backends report only the user action and their
--- current layout capability; Router decides what that action means.
function M.reduce(state, action, context)
  if not ACTIONS[action] then
    error("router presentation action: unknown action " .. tostring(action), 0)
  end
  local out = M.resolve(state)
  local runtime = normalize_context(context)
  if not out.preview.available then return out end

  if action == "toggle_preview" then
    if runtime.dual then
      out.preview.visible = not out.preview.visible
      if not out.preview.visible then out.focus = "list" end
    elseif not out.preview.visible then
      out.preview.visible = true
      out.focus = "preview"
    elseif out.focus == "list" then
      -- A constrained layout has one body page. The first press moves from
      -- List to Preview without changing the user's visibility preference.
      out.focus = "preview"
    else
      -- Pressing P on the Preview page dismisses it and returns to List.
      out.preview.visible = false
      out.focus = "list"
    end
  elseif action == "cycle_allocation" then
    if runtime.dual and out.preview.visible then
      out.allocation = ALLOCATION_NEXT[out.allocation]
      -- Density is part of the allocation policy, not a renderer heuristic:
      -- preview-heavy mode preserves preview width by narrowing list rows.
      out.list_render = out.allocation == "preview" and "compact" or "normal"
    end
  elseif action == "toggle_focus" then
    if runtime.focusable and out.preview.visible then
      out.focus = out.focus == "preview" and "list" or "preview"
    end
  end

  return M.finalize(out, out.preview.available)
end

--- Project Router's nested semantic state into the flat backend protocol.
function M.to_backend(state)
  if state == nil then return nil end
  local resolved = M.resolve(state)
  return {
    form = resolved.form,
    preview_available = resolved.preview.available,
    preview_visible = resolved.preview.visible,
    allocation = resolved.allocation,
    list_render = resolved.list_render == "normal" and "full" or "compact",
    list_density = resolved.list_density,
    focus = resolved.focus,
  }
end

--- Decode the flat backend protocol back into Router's semantic state.
function M.from_backend(state)
  if type(state) ~= "table" then
    invalid("backend_state", "table", state)
  end
  local allowed = {
    form = true,
    preview_available = true,
    preview_visible = true,
    allocation = true,
    list_render = true,
    list_density = true,
    focus = true,
  }
  for key in pairs(state) do
    if not allowed[key] then
      error("router presentation.backend_state." .. tostring(key)
        .. ": unknown field", 0)
    end
  end
  if type(state.preview_available) ~= "boolean" then
    invalid("backend_state.preview_available", "boolean", state.preview_available)
  end
  if type(state.preview_visible) ~= "boolean" then
    invalid("backend_state.preview_visible", "boolean", state.preview_visible)
  end
  local list_render
  if state.list_render == "full" then
    list_render = "normal"
  elseif state.list_render == "compact" then
    list_render = "compact"
  else
    invalid("backend_state.list_render", "full|compact", state.list_render)
  end
  local decoded = M.resolve({
    form = state.form,
    preview = {
      available = state.preview_available,
      visible = state.preview_visible,
    },
    allocation = state.allocation,
    list_render = list_render,
    list_density = state.list_density,
    focus = state.focus,
  })
  return M.finalize(decoded, decoded.preview.available)
end

return M
