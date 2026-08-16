local ctx_mod = require("router.ctx")

local M = {}

M.frames = {}

---@class RouterFrame
---@field id string
---@field ctx_snapshot table
---@field picker_snapshot table|nil  -- prompt / cursor / selected
---@field label string|nil  -- explicit breadcrumb label (overrides node.title)
---@field source_root string|nil  -- semantic search root; frame/txn owned
---@field open_overrides table|nil  -- temporary node/picker opts needed to reopen this frame

function M.reset()
  M.frames = {}
end

-- 阶段2 Commit 4: deep snapshot of the whole frame list, for transaction
-- rollback (router._nav_txn.pre_snapshot). restore_frames swaps the live
-- frame list back to a captured snapshot.
function M.snapshot_frames()
  return vim.deepcopy(M.frames)
end

function M.restore_frames(frames)
  M.frames = frames or {}
end

function M.depth()
  return #M.frames
end

function M.top()
  return M.frames[#M.frames]
end

function M.push(id, ctx, picker_snapshot, label, open_overrides)
  table.insert(M.frames, {
    id = id,
    ctx_snapshot = ctx_mod.snapshot(ctx),
    picker_snapshot = picker_snapshot,
    label = label,
    open_overrides = open_overrides and vim.deepcopy(open_overrides) or nil,
  })
end

function M.pop()
  return table.remove(M.frames)
end

function M.replace_top(id, ctx, picker_snapshot)
  if #M.frames == 0 then
    M.push(id, ctx, picker_snapshot)
  else
    M.frames[#M.frames] = {
      id = id,
      ctx_snapshot = ctx_mod.snapshot(ctx),
      picker_snapshot = picker_snapshot,
    }
  end
end

function M.update_top_picker_snapshot(snapshot)
  local top = M.top()
  if top then top.picker_snapshot = snapshot end
end

function M.breadcrumb_ids()
  local ids = {}
  for _, f in ipairs(M.frames) do
    table.insert(ids, f.id)
  end
  return ids
end

-- Per-frame { id, label } pairs. label is an explicit breadcrumb override
-- (e.g. the search query for a narrowed layer); nil falls back to node.title.
function M.breadcrumb_frames()
  local out = {}
  for _, f in ipairs(M.frames) do
    table.insert(out, { id = f.id, label = f.label, chip = f.chip })
  end
  return out
end

return M
