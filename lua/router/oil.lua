-- Thin helper around oil.nvim. Used by the navigator's <CR>-on-dir dispatch
-- when target = "dir" + no pending op. Falls back gracefully when oil is
-- not installed (the caller can then dive into the dir instead).
local M = {}

function M.installed()
  local ok = pcall(require, "oil")
  return ok
end

--- Open `path` in oil. Returns true on success, false if oil is unavailable
--- or the path is empty/nil.
function M.open(path)
  if not path or path == "" then return false end
  if not M.installed() then return false end
  local ok = pcall(vim.cmd, "Oil " .. vim.fn.fnameescape(path))
  return ok
end

return M
