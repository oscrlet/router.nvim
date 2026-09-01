local function git_root()
  local cwd = vim.uv.cwd()
  local found = vim.fs.find(".git", { upward = true, path = cwd, stop = vim.env.HOME })[1]
  if found then return vim.fs.dirname(found) end
  return cwd
end

local function buffer_dir()
  local f = vim.api.nvim_buf_get_name(0)
  if f == nil or f == "" then return vim.uv.cwd() end
  return vim.fs.dirname(f)
end

local function resolve_scope(ctx)
  local s = ctx.search and ctx.search.scope
  if s == "cwd" then return { vim.uv.cwd() } end
  if s == "buffer_dir" then return { buffer_dir() } end
  if s == "git_root" then return { git_root() } end
  if s == "pick_dir" or s == "pick_dirs" then
    return ctx.search and ctx.search.dirs or { vim.uv.cwd() }
  end
  return { vim.uv.cwd() }
end

local function prompt_dirs(multi, on_done)
  local results = {}
  local function step()
    vim.ui.input({
      prompt = multi
          and ("Directory %d (empty to finish): "):format(#results + 1)
          or "Directory: ",
      completion = "dir",
    }, function(dir)
      if not dir or dir == "" then
        on_done(results)
        return
      end
      table.insert(results, vim.fn.expand(dir))
      if multi then step() else on_done(results) end
    end)
  end
  step()
end

local function directory_picker_opts(ctx)
  local dirs = ctx.search and ctx.search.dirs
  if type(dirs) == "table" and #dirs > 0 then
    return { dirs = dirs }
  end
  -- An absent Router scope is intentionally different from an explicit cwd
  -- scope. Leave both fields unset so an invocation-level picker_opts.cwd
  -- remains the single source of truth after Router merges the two layers.
  return {}
end

local function grep_picker_opts(ctx)
  local files = ctx.search and ctx.search.files
  if type(files) == "table" and #files > 0 then
    return { files = files }
  end
  return directory_picker_opts(ctx)
end

return {
  parent = "root",
  -- No root entry: "Live grep" now lives under the unified `grep` menu
  -- (tree/grep.lua). These nodes (search_grep / search_find / search_symbol +
  -- the scope→kind choosers) stay registered for the grep menu and the
  -- <leader>f* keymaps to open directly.
  entry  = nil,
  nodes = {
    search = {
      title = "Search Scope",
      -- Every scope item navigates to search_kind (or, for pick_dir(s),
      -- prompts for dirs first then opens search_kind asynchronously).
      -- target_node = "search_kind" on each so router.preview.node_peek
      -- can show a peek of the kind menu.
      items = {
        { id = "cwd",        label = "Current directory",
          target_node = "search_kind" },
        { id = "buffer_dir", label = "Current buffer's directory",
          target_node = "search_kind" },
        { id = "git_root",   label = "Git root",
          target_node = "search_kind" },
        { id = "pick_dir",   label = "Pick directory…",
          target_node = "search_kind" },
        { id = "pick_dirs",  label = "Pick multiple directories…",
          target_node = "search_kind" },
      },
      on_confirm = function(item, ctx)
        ctx.search = ctx.search or {}
        ctx.search.scope = item.id
        if item.id == "pick_dir" or item.id == "pick_dirs" then
          local multi = item.id == "pick_dirs"
          vim.schedule(function()
            prompt_dirs(multi, function(dirs)
              if not dirs or #dirs == 0 then return end
              ctx.search.dirs = dirs
              require("router").open("search_kind")
            end)
          end)
          return nil
        end
        ctx.search.dirs = resolve_scope(ctx)
        return "search_kind"
      end,
    },

    search_kind = {
      title = function(ctx)
        local s = ctx.search and ctx.search.scope or "?"
        return ("Search Kind (scope=%s)"):format(s)
      end,
      child_prefix = "search_",
      items = {
        { id = "grep",   label = "Live grep" },
        { id = "find",   label = "Find files" },
        { id = "symbol", label = "Workspace symbols (LSP)" },
      },
      on_confirm = function(item)
        if item.id == "grep"   then return "search_grep"   end
        if item.id == "find"   then return "search_find"   end
        if item.id == "symbol" then return "search_symbol" end
        return nil
      end,
    },

    search_grep = {
      title       = "Search: grep",
      source      = "grep",
      scopeable   = true,
      picker_opts = grep_picker_opts,
      footer = function(ctx)
        local F = require("router.footer")
        local chips = {}
        local sc = F.scope(ctx); if sc then chips[#chips + 1] = sc end
        chips[#chips + 1] = F.cwd()
        return chips
      end,
    },
    search_find = {
      title       = "Search: find",
      source      = "files",
      scopeable   = true,
      picker_opts = directory_picker_opts,
      footer = function(ctx)
        local F = require("router.footer")
        local chips = {}
        local sc = F.scope(ctx); if sc then chips[#chips + 1] = sc end
        chips[#chips + 1] = F.cwd()
        return chips
      end,
    },
    search_symbol = {
      title  = "Search: symbol",
      source = "lsp_workspace_symbols",
      footer = function()
        local F = require("router.footer")
        local chips = { F.mode("lsp-ws") }
        local cw = F.cword(); if cw then table.insert(chips, 1, cw) end
        return chips
      end,
    },
  },
}
