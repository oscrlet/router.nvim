-- source_menu — build a "menu of snacks-source leaves" subtree from a SINGLE
-- declarative item list, so a subtree no longer maintains parallel `items` +
-- `source_for` lists plus a leaf-generation loop.
--
-- The leaf node never re-implements the source or its preview: `source = X`
-- reuses the exact snacks builtin (content + its per-source previewer) that the
-- Everything catalog opens. A leaf only DECORATES it with the current layer's
-- chrome — `footer` chips and node `actions`.
--
-- Each item is one of:
--   { id, label, source = "<snacks source>", footer?, actions? }
--       → routes to an auto-generated leaf node `<prefix><id>` that reuses the
--         snacks builtin source directly (router still wraps it: breadcrumb,
--         <C-h> back, footer chips, action menu). `footer`/`actions` are the
--         per-layer decoration laid over the reused source.
--   { id, label, run = function() ... end }
--       → runs the function on confirm (scheduled); no leaf node. For actions
--         that aren't pickers (e.g. lsp code_action / rename).
--
-- opts:
--   id, label   root entry (the big block shown on `root`).
--   items       the declarative list above.
--   parent      default "root".
--   prefix      leaf-id prefix, default `id .. "_"`.
--   title       menu title, default `label`.
--   footer      default leaf footer; per-item `footer` overrides it.
--   leaf_presentation default Router presentation patch for generated leaves;
--                per-item `presentation` overrides it.
--   leaf_title  function(item) -> string; default `label .. ": " .. id`.
--   nodes       extra hand-written nodes merged into the result (e.g. a custom
--               items-function node like lsp_symbol_info).
local M = {}

function M.build(opts)
  local prefix     = opts.prefix or (opts.id .. "_")
  local leaf_title = opts.leaf_title
      or function(it) return opts.label .. ": " .. it.id end

  local menu_items, run_for, source_for = {}, {}, {}
  for _, it in ipairs(opts.items or {}) do
    menu_items[#menu_items + 1] = { id = it.id, label = it.label }
    if type(it.run) == "function" then
      run_for[it.id] = it.run
    elseif type(it.source) == "string" then
      source_for[it.id] = it
    end
  end

  local nodes = {}
  nodes[opts.id] = {
    title        = opts.title or opts.label,
    child_prefix = prefix,           -- auto-tags items for the node-peek preview
    items        = menu_items,
    on_confirm   = function(item)
      local run = run_for[item.id]
      if run then
        vim.schedule(run)
        return nil
      end
      if source_for[item.id] then return prefix .. item.id end
      return nil
    end,
  }

  for id, it in pairs(source_for) do
    nodes[prefix .. id] = {
      title   = leaf_title(it),
      source  = it.source,           -- reuse the snacks builtin (content + preview)
      footer  = it.footer or opts.footer,
      actions = it.actions,          -- per-layer decoration; preview is the source's
      presentation = vim.deepcopy(it.presentation or opts.leaf_presentation),
    }
  end

  for k, v in pairs(opts.nodes or {}) do nodes[k] = v end

  return {
    parent = opts.parent or "root",
    entry  = { id = opts.id, label = opts.label },
    nodes  = nodes,
  }
end

return M
