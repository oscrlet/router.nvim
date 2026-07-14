-- Helpers for the file-navigator nodes (router/tree/explore.lua).
-- Kept separate so the directory-listing + dive-target logic is unit
-- testable without the renderer/picker stack.
local M = {}

local SKIP_NAMES = { [".git"] = true, [".hg"] = true, [".svn"] = true }

local function scandir_dirs_rec(root, max_depth, out)
  local function walk(p, depth)
    if depth > max_depth then return end
    local h = vim.uv.fs_scandir(p)
    if not h then return end
    while true do
      local name, t = vim.uv.fs_scandir_next(h)
      if not name then break end
      if t == "directory" and not SKIP_NAMES[name] and name:sub(1, 1) ~= "." then
        local full = vim.fs.joinpath(p, name)
        out[#out + 1] = { label = name, dir = full, text = full }
        walk(full, depth + 1)
      end
    end
  end
  walk(root, 1)
  return out
end

-- Recursive directories under each root. fd preferred (fast, respects .gitignore);
-- fallback to a depth-limited scandir walk.
function M.dirs_recursive(roots)
  local out = {}
  local use_fd = vim.fn.executable("fd") == 1
  for _, root in ipairs(roots or {}) do
    if use_fd then
      local result = vim.fn.systemlist({
        "fd", "--type", "d",
        "--exclude", ".git", "--exclude", ".hg", "--exclude", ".svn",
        "--color=never", ".", root,
      })
      for _, p in ipairs(result) do
        if p ~= "" then
          p = p:gsub("/$", "")
          out[#out + 1] = { label = vim.fs.basename(p), dir = p, text = p }
        end
      end
    else
      scandir_dirs_rec(root, 8, out)
    end
  end
  return out
end

-- Scandir ONE level into each root and return router-item-shaped rows:
--   directories  → { label, dir = <abs path>, text }   (no .file → dive target)
--   files        → { label, file = <abs path>, text }
-- Directories sort before files; within a kind, by name. Merges roots in
-- order. `text` is always set (the matcher indexes it; nil crashes it).
-- Optional `target` filters output: "dir" = dirs only, "file" = files only,
-- nil/"any" = both (back-compat with P1 callers).
function M.flat_items(dirs, target)
  local want_dirs  = (target == nil or target == "any" or target == "dir")
  local want_files = (target == nil or target == "any" or target == "file")
  local dir_rows, file_rows = {}, {}
  for _, root in ipairs(dirs or {}) do
    local h = vim.uv.fs_scandir(root)
    if h then
      while true do
        local name, t = vim.uv.fs_scandir_next(h)
        if not name then break end
        local abs = vim.fs.joinpath(root, name)
        if t == "directory" and want_dirs then
          dir_rows[#dir_rows + 1] = { label = name, dir = abs, text = name }
        elseif t ~= "directory" and want_files then
          file_rows[#file_rows + 1] = { label = name, file = abs, text = name }
        end
      end
    end
  end
  local by_name = function(a, b) return a.label < b.label end
  table.sort(dir_rows, by_name)
  table.sort(file_rows, by_name)
  local out = {}
  for _, r in ipairs(dir_rows) do out[#out + 1] = r end
  for _, r in ipairs(file_rows) do out[#out + 1] = r end
  return out
end

-- Given a selected item, resolve the directory to dive into and the chip
-- (one breadcrumb segment) to show for it. A file item → its parent dir; a
-- directory item → itself. Returns nil when the item is neither.
function M.dive_target(item)
  if not item then return nil end
  local dir
  if type(item.dir) == "string" then
    dir = item.dir
  elseif type(item.file) == "string" then
    dir = vim.fs.dirname(item.file)
  end
  if not dir then return nil end
  return { dir = dir, chip = vim.fn.fnamemodify(dir, ":t") }
end

-- Resolve the dive target as a directory + a list of breadcrumb segments
-- (one per descended level from the current scope root). When the dive target
-- IS the scope root itself, the chips fall back to the scope basename so the
-- breadcrumb still shows SOMETHING for the descent.
function M.dive_segments(item, scope_root)
  if not item then return nil end
  local dir
  if type(item.dir) == "string" then dir = item.dir
  elseif type(item.file) == "string" then dir = vim.fs.dirname(item.file)
  end
  if not dir then return nil end
  scope_root = scope_root or "/"
  local rel = dir
  -- Strip scope_root prefix (with trailing slash) so we get a clean relative path.
  if scope_root ~= "/"
     and #dir > #scope_root
     and dir:sub(1, #scope_root + 1) == scope_root .. "/" then
    rel = dir:sub(#scope_root + 2)  -- skip the trailing "/"
  elseif dir == scope_root then
    rel = ""
  end
  local segs = {}
  if rel and rel ~= "" then
    for s in rel:gmatch("[^/]+") do segs[#segs + 1] = s end
  end
  if #segs == 0 then segs = { vim.fs.basename(scope_root) } end
  return { dir = dir, chips = segs }
end

-- Build the router.open args to "reveal" a buffer: open the FLAT navigator
-- scoped to the buffer's directory, with the file preselected by basename.
-- An empty/unnamed buffer falls back to cwd (no preselect).
function M.reveal_args(bufname)
  if not bufname or bufname == "" then
    return {
      ctx_init = { nav = { scope = { vim.uv.cwd() }, mode = "flat" } },
    }
  end
  local dir = vim.fs.dirname(bufname)
  return {
    ctx_init  = { nav = { scope = { dir }, mode = "flat" } },
    preselect = vim.fn.fnamemodify(bufname, ":t"),
    chip      = vim.fn.fnamemodify(dir, ":t"),
  }
end

return M
