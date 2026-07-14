-- Everything: one flat volt-rendered catalog of the full snacks source list
-- (the merge of the old curated palette + the snacks "all pickers" meta).
-- Selecting a source opens it through router.backend (the configured backend
-- — volt here), not snacks. Clipboard is prepended as a special item because
-- the yank-ring is a custom router node, not a snacks source.
--
-- Fallback sources (window/state-bound, incompatible with volt's headless
-- finder model) are opened directly via Snacks.picker rather than volt.
-- The picker module owns the authoritative FALLBACK_SOURCES set.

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
        -- snacks source: open via the configured backend (volt). Deferred so
        -- it opens after this menu closes; flag the close as a navigation
        -- (reason "replaced") so the stack survives the hand-off (mirrors the
        -- action menu).
        if item.source_name then
          local router = require("router")
          router._begin_nav("replaced")
          local name = item.source_name

          -- Check if this source is in volt's fallback set (window/state-bound
          -- sources that must open the real Snacks.picker, not volt).
          local ok_p, Picker = pcall(require, "volt-picker")
          local is_fallback = ok_p
              and type(Picker.FALLBACK_SOURCES) == "table"
              and Picker.FALLBACK_SOURCES[name] == true

          vim.schedule(function()
            if is_fallback then
              -- Delegate to the real interactive snacks picker.
              if type(_G.Snacks) == "table" and type(_G.Snacks.picker) == "function" then
                _G.Snacks.picker(name)
              else
                vim.notify("router: fallback source '" .. name
                  .. "' requires Snacks.picker (not loaded)", vim.log.levels.WARN)
              end
            else
              require("router.backend").pick({ source = name, title = name })
            end
          end)
        end
        return nil
      end,
    },
  },
}
