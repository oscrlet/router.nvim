local M = {}

M.defaults = {
  form = "rail",
  modifier = "CTRL",
  states = { "hidden", "compact", "expanded" },
  gap = 2,
  icon_rows = 3,
  cell_aspect = 2,
  body_padding = 1,
  divider = true,
  key_style = "ctrl_suffix",
  label_align = "left",
  expand_direction = "left",
  min_body_width = 24,
}

local function width(value)
  return vim.fn.strdisplaywidth(tostring(value or ""))
end

local function suffix(key, style)
  key = tostring(key or "")
  if style == "literal" then return key end
  local value = key:match "^<C%-(.+)>$"
  if value then return value:upper() end
  return key:gsub("^<", ""):gsub(">$", "")
end

local function component_from(spec)
  spec = type(spec) == "table" and spec or {}
  local component = type(spec.component) == "table" and spec.component or {}
  local out = vim.deepcopy(M.defaults)
  for name, value in pairs(component) do out[name] = vim.deepcopy(value) end
  -- Keep the existing flat Router config source compatible while the
  -- component becomes a reusable presentation contract.
  for _, name in ipairs({
    "form", "modifier", "states", "gap", "icon_rows", "cell_aspect",
    "body_padding", "divider", "key_style", "label_align",
    "expand_direction", "min_body_width",
  }) do
    if spec[name] ~= nil then out[name] = vim.deepcopy(spec[name]) end
  end
  return out
end

function M.normalize(spec)
  spec = type(spec) == "table" and spec or {}
  local component = component_from(spec)
  local out = vim.deepcopy(spec)
  out.component = nil
  for name, value in pairs(component) do out[name] = value end
  out.states = type(out.states) == "table" and vim.deepcopy(out.states)
      or vim.deepcopy(M.defaults.states)
  out.items = {}
  for _, item in ipairs(spec.items or {}) do
    local normalized = vim.deepcopy(item)
    normalized.key = tostring(normalized.key or "")
    normalized.label = tostring(normalized.label or "")
    normalized.suffix = suffix(normalized.key, out.key_style)
    out.items[#out.items + 1] = normalized
  end
  return out
end

function M.layout(spec, state)
  local model = M.normalize(spec)
  local rows = math.max(1, tonumber(model.icon_rows) or M.defaults.icon_rows)
  local body_padding = math.max(0,
    math.floor(tonumber(model.body_padding) or M.defaults.body_padding))
  local outer_cols = math.max(6,
    math.floor(rows * (tonumber(model.cell_aspect) or M.defaults.cell_aspect) + 0.5))
  if (outer_cols - width(model.modifier)) % 2 ~= 0 then outer_cols = outer_cols + 1 end
  local icon_cols = math.max(3, outer_cols - body_padding * 2)
  outer_cols = icon_cols + body_padding * 2
  local label_width, suffix_width = 0, 1
  for _, item in ipairs(model.items) do
    label_width = math.max(label_width, width(item.label))
    suffix_width = math.max(suffix_width, width(item.suffix))
  end
  local expanded = state == "expanded"
  local optical_inset = body_padding + math.ceil((icon_cols - suffix_width) / 2)
  local label_inset = expanded and optical_inset or body_padding
  local content_width = expanded and (label_width + 1 + icon_cols) or icon_cols
  return {
    state = expanded and "expanded" or "compact",
    icon_rows = rows,
    icon_cols = icon_cols,
    body_padding = body_padding,
    label_width = label_width,
    optical_inset = optical_inset,
    label_inset = label_inset,
    key_col = label_inset + (expanded and (label_width + 1) or 0),
    compact_width = outer_cols,
    width = expanded and (label_inset + content_width + body_padding) or outer_cols,
    gap = math.max(0, math.floor(tonumber(model.gap) or M.defaults.gap)),
    min_body_width = math.max(1,
      math.floor(tonumber(model.min_body_width) or M.defaults.min_body_width)),
    expand_direction = model.expand_direction == "right" and "right" or "left",
  }
end

function M.cycle(state, spec)
  local states = M.normalize(spec).states
  local index = 1
  for current, value in ipairs(states) do
    if value == state then index = current break end
  end
  return states[index % #states + 1]
end

return M
