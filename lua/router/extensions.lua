-- router.extensions — declarative quick-registration layer on top of
-- register_node. See docs/superpowers/specs/2026-06-03-router-register-source-design.md
local M = {}

-- id → { kind, label, run?, palette }
M._registry = {}

function M.reset()
  M._registry = {}
end

function M.get(id)
  return M._registry[id]
end

local function warn(msg)
  vim.notify("[router.register_source] " .. msg, vim.log.levels.WARN)
end

local function bind_keys(spec, kind)
  if not spec.key then return end
  local keys = type(spec.key) == "table" and spec.key or { spec.key }
  local fn
  if kind == "operation" then
    fn = function() pcall(spec.run) end
  else
    local id = spec.id
    fn = function() require("router").open(id) end
  end
  for _, k in ipairs(keys) do
    if type(k) == "string" and k ~= "" then
      pcall(vim.keymap.set, "n", k, fn, { desc = spec.label })
    end
  end
end

-- kind inference: run → operation; items/builtin → search; both run+items → error.
local function infer_kind(spec)
  if spec.kind then return spec.kind end
  local has_run   = spec.run ~= nil
  local has_items = spec.items ~= nil or spec.builtin ~= nil
  if has_run and has_items then return nil, "ambiguous kind: give explicit kind" end
  if has_run then return "operation" end
  if has_items then return "search" end
  return nil, "cannot infer kind: provide run (operation) or items/builtin (search)"
end

-- ── default confirm helpers (custom-item nodes have no source confirm) ──
local function item_path(item)
  if type(item) == "table" then return item.file or item.dir end
  if type(item) == "string" then return item end
  return nil
end

local function edit(item)
  local path = item_path(item)
  if type(path) == "string" then vim.cmd.edit(vim.fn.fnameescape(path)) end
end

local function jump(item)
  if type(item) ~= "table" then return end
  if type(item.file) == "string" then vim.cmd.edit(vim.fn.fnameescape(item.file)) end
  local pos = item.pos
  if type(pos) == "table" and type(pos[1]) == "number" then
    pcall(vim.api.nvim_win_set_cursor, 0, { pos[1], math.max(0, (pos[2] or 1) - 1) })
  end
end

local function cd(item)
  local path = item_path(item)
  if type(path) == "string" then vim.cmd.cd(vim.fn.fnameescape(path)) end
end

-- ── builtin presentation catalog ──
-- snacks_format: snacks source whose row formatter renders author items.
-- preview: volt preview hint ("preview" = file/line preview from item.file/pos).
-- on_select: default confirm; nil means caller must supply one.
local BUILTINS = {
  files       = { snacks_format = "files",                 preview = "preview", on_select = edit },
  grep        = { snacks_format = "grep",                  preview = "preview", on_select = jump },
  dirs        = { snacks_format = "zoxide",                preview = "preview", on_select = cd },
  lines       = { snacks_format = "lines",                 preview = "preview", on_select = jump },
  diagnostics = { snacks_format = "diagnostics",           preview = "preview", on_select = jump },
  symbols     = { snacks_format = "lsp_workspace_symbols", preview = "preview", on_select = jump },
  marks       = { snacks_format = "marks",                 preview = "preview", on_select = jump },
  item        = { snacks_format = nil,                     preview = nil,       on_select = nil  },
}

function M.register(spec)
  if type(spec) ~= "table" then warn("spec must be a table"); return nil end
  if type(spec.id) ~= "string" or spec.id == "" then warn("missing id"); return nil end
  if type(spec.label) ~= "string" or spec.label == "" then warn("missing label"); return nil end

  local kind, err = infer_kind(spec)
  if not kind then warn(err); return nil end

  if kind == "operation" then
    if type(spec.run) ~= "function" then warn("operation needs run"); return nil end
    local tree = require("router.tree")
    if tree.has(spec.id) then
      warn("id collides with an existing node: " .. spec.id); return nil
    end
    M._registry[spec.id] = {
      kind = "operation",
      label = spec.label,
      run = spec.run,
      palette = spec.palette ~= false,
    }
    bind_keys(spec, "operation")
    return spec.id
  end

  return M._register_search(spec)
end

function M._register_search(spec)
  if spec.items == nil then
    warn("search needs items"); return nil
  end
  local bi_name = spec.builtin or "item"
  local bi = BUILTINS[bi_name]
  if not bi then warn("unknown builtin: " .. tostring(bi_name)); return nil end

  local on_select = spec.on_select or bi.on_select
  if type(on_select) ~= "function" then
    warn("on_select required (builtin '" .. bi_name .. "' has no default confirm)")
    return nil
  end

  local tree = require("router.tree")
  if tree.has(spec.id) then
    warn("id collides with an existing node: " .. spec.id); return nil
  end

  local node = {
    title         = spec.title or spec.label,
    items         = spec.items or {},
    snacks_format = bi.snacks_format,
    preview       = spec.preview == nil and bi.preview or spec.preview,
    multi_select  = spec.multi_select,
    actions       = spec.actions,
    on_confirm    = function(sel, ctx) on_select(sel, ctx); return nil end,
  }

  local ok = pcall(tree.register_node, spec.id, node)
  if not ok then warn("register_node failed for " .. spec.id); return nil end

  M._registry[spec.id] = {
    kind = "search", label = spec.label, palette = spec.palette ~= false,
  }
  bind_keys(spec, "search")
  return spec.id
end

-- Items for the Everything catalog: one per palette=true registration.
-- operation → ext_op (run on confirm); search → target_node (dive into node).
function M.palette_items()
  local out = {}
  for id, entry in pairs(M._registry) do
    if entry.palette then
      local item = { id = id, label = entry.label, text = id .. " " .. entry.label }
      if entry.kind == "operation" then
        item.ext_op = id
      else
        item.target_node = id
      end
      out[#out + 1] = item
    end
  end
  table.sort(out, function(a, b) return a.id < b.id end)
  return out
end

return M
