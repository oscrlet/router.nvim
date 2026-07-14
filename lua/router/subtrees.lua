local M = {}

M.subtrees = {
  "root",
  "files",
  "explore",
  "search",
  "grep",
  "lsp",
  "git",
  "everything",
  "buffers",
  "diagnostics",
  "clipboard",
  "utility",
  "help",
}

local function safe_require(name)
  local ok, mod = pcall(require, "router.tree." .. name)
  if not ok then return nil end
  return mod
end

M._loaded = {}

local function load_subtree(name)
  if M._loaded[name] then return end
  local spec = safe_require(name)
  if not spec then return end
  require("router").register_subtree(name, spec)
  M._loaded[name] = true
end

function M.register_all(opts)
  opts = opts or {}
  local cfg_ok, cfg = pcall(require, "router.config")
  local lazy = opts.lazy
  if lazy == nil and cfg_ok then lazy = cfg.get().lazy_subtrees end
  local enabled = opts.enabled  -- optional set of names; nil = all

  local names = {}
  for _, name in ipairs(M.subtrees) do
    if enabled == nil or vim.tbl_contains(enabled, name) then
      table.insert(names, name)
    end
  end

  if not lazy then
    for _, name in ipairs(names) do load_subtree(name) end
    return
  end

  -- Lazy: load on first user-facing entry. We hook the entry command and
  -- keymap by wrapping router.open, so the first call materializes the
  -- full tree before the picker is shown. Root is loaded eagerly so the
  -- root menu has entries, but root.lua only declares an empty items
  -- table — the entries are populated by each subtree as it loads.
  load_subtree("root")
  local router = require("router")
  local original_open = router.open
  local materialized = false
  router.open = function(...)
    if not materialized then
      materialized = true
      for _, name in ipairs(names) do load_subtree(name) end
    end
    return original_open(...)
  end
end

return M
