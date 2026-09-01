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
        -- Snacks source: open through the same Router-owned backend session
        -- transaction as registered nodes. Deferred so it opens after this
        -- menu closes; flag the close as a navigation (reason "replaced") so
        -- the stack survives the hand-off (mirrors the action menu).
        if item.source_name then
          local router = require("router")
          router._begin_nav("replaced")
          local name = item.source_name

          vim.schedule(function()
            local backend = require("router.backend")
            router._adopt_session(backend.pick(
              { source = name, title = name }, router.active_session()))
          end)
        end
        return nil
      end,
    },
  },
}
