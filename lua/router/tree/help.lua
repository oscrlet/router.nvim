local source_for = {
  keymaps   = "keymaps",
  commands  = "commands",
  help_tags = "help",
}

local nodes = {
  help = {
    title = "Help",
    child_prefix = "help_",
    items = {
      { id = "keymaps",   label = "Keymaps" },
      { id = "commands",  label = "Commands" },
      { id = "help_tags", label = "Help tags" },
    },
    on_confirm = function(item)
      if source_for[item.id] then return "help_" .. item.id end
      return nil
    end,
  },
}

local mode_label = {
  keymaps   = "keymaps",
  commands  = "commands",
  help_tags = "help-tags",
}

for id, src in pairs(source_for) do
  local lbl = mode_label[id] or id
  nodes["help_" .. id] = {
    title  = "Help: " .. id,
    source = src,
    footer = function() return { require("router.footer").mode(lbl) } end,
  }
end

return {
  parent = "root",
  entry  = nil,  -- folded into the Everything palette; leaves reachable by id
  nodes  = nodes,
}
