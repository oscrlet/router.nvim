local M = {}

M.nodes = {}
M.subtrees = {}

---@class RouterNode
---@field title string|fun(ctx:table):string
---@field items? table|fun(ctx:table):table
---@field source? string
---@field snacks_format? string  -- render author-supplied items with this snacks source's row formatter (custom-item nodes only)
---@field picker_opts? table
---@field presentation? table -- Router-owned form/content/density preference
---@field preview? fun(item:table, ctx:table):any
---@field on_confirm? fun(item:table, ctx:table):string|nil
---@field actions? table[]
---@field layout? string
---@field multi_select? boolean
---@field on_back? fun(ctx:table)

function M.register_node(id, spec)
  if M.nodes[id] then
    vim.notify(("router: node %q already registered, overwriting"):format(id),
      vim.log.levels.WARN)
  end
  M.nodes[id] = spec
end

function M.register_subtree(name, spec)
  if M.subtrees[name] then
    vim.notify(("router: subtree %q already registered, overwriting"):format(name),
      vim.log.levels.WARN)
  end
  M.subtrees[name] = spec

  for nid, node in pairs(spec.nodes or {}) do
    M.register_node(nid, node)
  end

  if spec.entry and spec.parent then
    local parent = M.nodes[spec.parent]
    if parent then
      parent.items = parent.items or {}
      if type(parent.items) == "table" then
        local entry = vim.deepcopy(spec.entry)
        -- Auto-annotate the navigation target so router.preview can
        -- show a peek of the destination subtree without each subtree
        -- author wiring it manually.
        if entry.target_node == nil then
          entry.target_node = entry.id
        end
        -- Snacks picker matcher indexes item.text for every keystroke;
        -- nil → matcher.lua:524 crashes. Synthesize from label/id when
        -- subtree authors omit it.
        if entry.text == nil then
          entry.text = (entry.label and (entry.id .. " " .. entry.label))
            or entry.id
            or ""
        end
        table.insert(parent.items, entry)
      end
    end
  end
end

function M.get(id)
  return M.nodes[id]
end

function M.has(id)
  return M.nodes[id] ~= nil
end

function M.list_ids()
  return vim.tbl_keys(M.nodes)
end

function M.reset()
  M.nodes = {}
  M.subtrees = {}
end

return M
