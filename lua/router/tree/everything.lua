-- Everything: one flat volt-rendered catalog of the full snacks source list
-- (the merge of the old curated palette + the snacks "all pickers" meta).
-- Selecting a source opens it through router.backend (the configured backend
-- — volt here), not snacks. Clipboard is prepended as a special item because
-- the yank-ring is a custom router node, not a snacks source.
--
-- Backend-specific source compatibility and container handoff are handled by
-- the configured backend's normal pick path, so Router always receives the
-- resulting session handle.

-- snacks meta sources that enumerate other catalogs — recursive/useless here.
local SKIP = {
  pickers = true, picker_actions = true, picker_format = true,
  picker_layouts = true, picker_preview = true,
}

local function catalog_items()
  local items = {
    -- Custom (non-snacks-source) entries first.
    { id = "clipboard", label = "Clipboard (yank history)",
      text = "clipboard Clipboard (yank history)", target_node = "clipboard" },
  }
  local ok, srcs = pcall(require, "snacks.picker.config.sources")
  if ok and type(srcs) == "table" then
    local names = {}
    for name in pairs(srcs) do
      if not SKIP[name] then names[#names + 1] = name end
    end
    table.sort(names)
    for _, name in ipairs(names) do
      items[#items + 1] = { id = name, label = name, text = name, source_name = name }
    end
  end
  local ok_ext, ext = pcall(require, "router.extensions")
  if ok_ext and type(ext.palette_items) == "function" then
    for _, it in ipairs(ext.palette_items()) do
      items[#items + 1] = it
    end
  end
  return items
end

return {
  parent = "root",
  entry  = { id = "everything", label = "Everything" },
  nodes = {
    everything = {
      title = "Everything",
      items = catalog_items,
      on_confirm = function(item)
        if not item then return nil end
        -- Custom router node (clipboard, …): navigate on the rail.
        if item.target_node then return item.target_node end
        if item.ext_op then
          local ext = require("router.extensions")
          local entry = ext.get(item.ext_op)
          if not entry then return nil end
          require("router")._begin_nav("replaced")
          vim.schedule(function()
            if type(entry.run) == "function" then pcall(entry.run) end
          end)
          return nil
        end
        -- Every catalog source is a normal Router leaf. Returning its node id
        -- uses the same navigation, presentation and backend projection as
        -- curated nodes; calling backend.pick here would bypass that policy.
        if item.source_name then
          local router = require("router")
          local name = item.source_name
          local id = "everything_source_" .. name
          if not require("router.tree").has(id) then
            router.register_node(id, { source = name, title = name })
          end
          return id
        end
        return nil
      end,
    },
  },
}
