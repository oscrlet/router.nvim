local M = {}

function M.new()
  return {}
end

function M.snapshot(ctx)
  return vim.deepcopy(ctx or {})
end

function M.merge(base, override)
  return vim.tbl_deep_extend("force", base or {}, override or {})
end

function M.ns(ctx, name)
  ctx[name] = ctx[name] or {}
  return ctx[name]
end

function M.get(ctx, name, key, default)
  local t = ctx[name]
  if t == nil then return default end
  if key == nil then return t end
  local v = t[key]
  if v == nil then return default end
  return v
end

function M.set(ctx, name, key, value)
  ctx[name] = ctx[name] or {}
  ctx[name][key] = value
end

function M.clear(ctx, name)
  ctx[name] = nil
end

return M
