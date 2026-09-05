local function f() return require("router.footer") end

local function grep_word_chips()
  local F = f()
  local chips = {}
  local cw = F.cword(); if cw then chips[#chips + 1] = cw end
  chips[#chips + 1] = F.cwd()
  return chips
end

local function zoxide_chips()
  return { f().cwd() }
end

local function mode_chips(label)
  return function() return { f().mode(label) } end
end

return {
  parent = "root",
  entry  = nil,  -- folded into the Everything palette; leaves reachable by id
  nodes = {
    utility = {
      title = "Utility",
      child_prefix = "utility_",
      items = {
        { id = "zoxide",        label = "Zoxide cd" },
        { id = "notifications", label = "Notifications history" },
        { id = "pickers",       label = "All snacks pickers" },
        { id = "lines",         label = "Lines (current buffer)" },
        { id = "marks",         label = "Marks" },
        { id = "highlights",    label = "Highlight groups" },
        { id = "grep_word",     label = "Grep word under cursor" },
      },
      on_confirm = function(item)
        if item.id == "zoxide"        then return "utility_zoxide" end
        if item.id == "notifications" then return "utility_notifications" end
        if item.id == "pickers"       then return "utility_pickers" end
        if item.id == "lines"         then return "utility_lines" end
        if item.id == "marks"         then return "utility_marks" end
        if item.id == "highlights"    then return "utility_highlights" end
        if item.id == "grep_word"     then return "utility_grep_word" end
        return nil
      end,
    },

    utility_zoxide = {
      title  = "Zoxide",
      -- snacks's zoxide source (files_zoxide finder + file format) renders
      -- dir rows nicely; keep our tcd confirm instead of its load_session.
      source = "zoxide",
      on_confirm = function(item)
        local dir = item and (item.file or item.text)
        if dir and dir ~= "" then
          vim.schedule(function() vim.cmd.tcd({ args = { dir } }) end)
        end
        return nil
      end,
      -- zoxide items are directories. snacks's files_zoxide sets
      -- item.file = the dir path AND item.dir = true (a boolean flag), so the
      -- default file preview readfile()s the dir → "[unreadable]" and dir_peek
      -- (which reads item.dir as the path) sees `true` → "Not a directory".
      -- Override the boolean flag with the real path, then delegate to
      -- dir_peek for the directory listing.
      preview = function(ctx)
        local it = ctx and ctx.item
        if it and type(it.dir) ~= "string" then
          it.dir = it.file or it.text
        end
        return require("router.preview").dir_peek(ctx)
      end,
      footer = zoxide_chips,
    },

    utility_notifications = {
      title  = "Notifications",
      source = "notifications",
      footer = mode_chips("notifications"),
    },

    -- Compatibility entry: reuse the canonical catalog, including its
    -- Router-node navigation, rather than Snacks' nested picker launcher.
    utility_pickers = vim.deepcopy(require("router.tree.everything").nodes.everything),

    utility_lines = {
      title  = "Lines (current buffer)",
      source = "lines",
      footer = mode_chips("buffer-lines"),
    },

    utility_marks = {
      title  = "Marks",
      source = "marks",
      footer = mode_chips("marks"),
    },

    utility_highlights = {
      title  = "Highlight Groups",
      source = "highlights",
      footer = mode_chips("highlights"),
    },

    utility_grep_word = {
      title  = "Grep Word Under Cursor",
      source = "grep_word",
      -- show_delay is now applied globally by `router.chrome` from
      -- `cfg.picker_show_delay` (default 50ms) so every picker that
      -- flows through `Snacks.picker.pick` — router-driven or not —
      -- gets instant-UI behavior.
      footer = grep_word_chips,
    },
  },
}
