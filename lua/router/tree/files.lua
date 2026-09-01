local function set_directory_scope(ctx, dirs)
  ctx.search = {
    scope = "pick_dir",
    dirs = dirs,
  }
end

local function set_file_scope(ctx, items)
  if items and items.file then items = { items } end
  local files, seen = {}, {}
  for _, item in ipairs(type(items) == "table" and items or {}) do
    local file = item and item.file
    if type(file) == "string" and file ~= "" then
      file = vim.fs.normalize(vim.fn.expand(file))
      if not seen[file] then
        seen[file] = true
        files[#files + 1] = file
      end
    end
  end
  if #files == 0 then return end
  ctx.search = {
    scope = "pick_files",
    files = files,
  }
end

local std_actions = {
  {
    key = "<C-v>", desc = "Open in vsplit",
    run = function(item)
      if item and item.file then vim.cmd.vsplit(item.file) end
    end,
    after = "close",
  },
  {
    key = "<C-x>", desc = "Open in split",
    run = function(item)
      if item and item.file then vim.cmd.split(item.file) end
    end,
    after = "close",
  },
  {
    key = "<C-t>", desc = "Open in new tab",
    run = function(item)
      if item and item.file then vim.cmd.tabedit(item.file) end
    end,
    after = "close",
  },
  {
    key = "<C-g>", desc = "Grep in selected files",
    run = function(items, ctx)
      set_file_scope(ctx, items)
    end,
    bulk = true,
    after = "search_grep",
  },
  {
    key = "<C-y>", desc = "Yank file path",
    run = function(item)
      if not (item and item.file) then return end
      vim.fn.setreg("+", item.file)
      vim.notify("yanked: " .. item.file)
    end,
    after = "stay",
  },
}

local function prompt_find_in_dir(ctx)
  vim.schedule(function()
    vim.ui.input({ prompt = "Directory: ", completion = "dir" }, function(dir)
      if not dir or dir == "" then return end
      set_directory_scope(ctx, { vim.fn.expand(dir) })
      require("router").open "search_find"
    end)
  end)
end

return {
  parent = "root",
  entry  = { id = "files", label = "Files" },
  nodes = {
    files = {
      title = "Files",
      child_prefix = "files_",
      items = {
        { id = "find_files",  label = "Find files (cwd)" },
        { id = "oldfiles",    label = "Recent files" },
        { id = "buffers",     label = "Open buffers" },
        { id = "find_in_dir", label = "Find files in directory…",
          target_node = "search_find" },
      },
      on_confirm = function(item, ctx)
        if item.id == "find_in_dir" then
          prompt_find_in_dir(ctx)
          return nil
        end
        return "files_" .. item.id
      end,
    },
    files_find_files = {
      title     = "Find Files",
      source    = "files",
      scopeable = true,
      actions   = std_actions,
      footer  = function() return { require("router.footer").cwd() } end,
    },
    files_oldfiles = {
      title   = "Recent Files",
      source  = "recent",
      actions = std_actions,
      footer  = function() return { require("router.footer").mode("recent") } end,
    },
    files_buffers = {
      title   = "Buffers",
      source  = "buffers",
      actions = std_actions,
      footer  = function() return { require("router.footer").mode("buffers") } end,
    },
  },
}
