-- Single-file operations for the navigator nodes (router/tree/explore.lua):
-- rename / move / delete / create. Rename + move delegate to snacks.rename
-- (fs rename + open-buffer fixup + LSP willRename/didRename). Delete + create
-- are small fs ops. Each is a router action `run(item, ctx)`; the nodes wire
-- them with after = "refresh".
local M = {}

local function notify(msg, lvl)
  vim.notify("[explore] " .. msg, lvl or vim.log.levels.INFO)
end

-- Confirm helper — single-keypress y/n via getchar (the most primitive,
-- modal-friendly read). Only 'y'/'Y' returns true; ANY other key (Esc,
-- arrows, n, Enter) returns false. No floating input, no button widget,
-- no key-leak back into the picker. Tests stub via
-- M._confirm = function(msg) return true|false end.
local function default_confirm(msg)
  vim.api.nvim_echo({ { msg .. " [y/N]: ", "Question" } }, false, {})
  local ok, c = pcall(vim.fn.getchar)
  vim.cmd("redraw | echo ''")  -- clear the prompt line
  if not ok then return false end
  local ch = type(c) == "number" and vim.fn.nr2char(c) or ""
  return ch == "y" or ch == "Y"
end
M._confirm = nil  -- nil → use default; tests override

-- Delete a single item (file or directory). File deletes also wipe the buffer.
local function delete_one(it)
  local path = it.file or it.dir
  if not path then return end
  if it.dir ~= nil and it.file == nil then
    vim.fn.delete(path, "rf")
  else
    vim.fn.delete(path)
    local buf = vim.fn.bufnr(path)
    if buf >= 0 then pcall(vim.api.nvim_buf_delete, buf, { force = true }) end
  end
end

-- Rename in place. Prompts for a NEW BASENAME (default = current basename, so
-- the user only edits the name, not a long relative path). Computes `to`
-- ourselves and passes it explicitly to snacks.rename — this skips snacks'
-- internal prompt (which uses the relative path and silently no-ops when the
-- typed value equals the default) and avoids that "input shown but nothing
-- happened" failure mode. snacks still does the fs rename + open-buffer
-- fixup + LSP willRename/didRename.
function M.rename(item)
  if not (item and item.file) then return end
  local from = item.file
  local basename = vim.fs.basename(from)
  vim.ui.input({
    prompt     = "Rename to: ",
    default    = basename,
    completion = "file",
  }, function(new)
    if not new or new == "" or new == basename then return end
    local to = vim.fs.joinpath(vim.fs.dirname(from), new)
    require("snacks.rename").rename_file({
      from = from,
      to   = to,
      on_rename = function(_, _, ok) if ok then notify("renamed: " .. to) end end,
    })
  end)
end

-- Move: prompt for a destination directory, then rename the file into it.
-- Uses snacks.rename so LSP + open buffers follow the move.
function M.move(item)
  local from = item and item.file
  if not from then return end
  vim.ui.input({
    prompt = "Move to directory: ",
    default = vim.fs.dirname(from),
    completion = "dir",
  }, function(dir)
    if not dir or dir == "" then return end
    local to = vim.fs.joinpath(vim.fn.expand(dir), vim.fs.basename(from))
    require("snacks.rename").rename_file({ from = from, to = to })
  end)
end

-- Delete a file (with buffer wipe) or a directory (recursive), after a
-- single-keypress Yes/No confirm (vim.fn.confirm — modal dialog, not a text
-- input prompt).
function M.delete(item)
  local path = item and (item.file or item.dir)
  if not path then return end
  local confirm = M._confirm or default_confirm
  if not confirm(("Delete %s?"):format(vim.fs.basename(path))) then return end
  delete_one(item)
  notify("deleted: " .. path)
end

-- Create a file (or directory if the name ends with "/") inside the current
-- navigator scope (ctx.nav.scope[1], falling back to cwd).
function M.create(ctx)
  local dir = (ctx and ctx.nav and ctx.nav.scope and ctx.nav.scope[1]) or vim.uv.cwd()
  vim.ui.input({
    prompt = "Create (end with / for dir): ",
    completion = "file",
  }, function(name)
    if not name or name == "" then return end
    local path = vim.fs.joinpath(dir, name)
    if name:sub(-1) == "/" then
      vim.fn.mkdir(path, "p")
    else
      vim.fn.mkdir(vim.fs.dirname(path), "p")
      if vim.fn.filereadable(path) == 0 then vim.fn.writefile({}, path) end
    end
    notify("created: " .. path)
  end)
end

-- Bulk delete a list of items (files and/or dirs) after a single y/N confirm
-- showing the count. Stale marks (paths that no longer exist) are filtered out
-- before counting/prompting so the prompt and notify reflect live items only.
-- Files get their buffers wiped.
function M.bulk_delete(items)
  local live = {}
  for _, it in ipairs(items or {}) do
    local p = it.file or it.dir
    if p and (vim.fn.filereadable(p) == 1 or vim.fn.isdirectory(p) == 1) then
      live[#live + 1] = it
    end
  end
  if #live == 0 then return end
  local confirm = M._confirm or default_confirm
  if not confirm(("Delete %d item(s)?"):format(#live)) then return end
  for _, it in ipairs(live) do delete_one(it) end
  notify(("deleted %d item(s)"):format(#live))
end

-- Bulk move file items into a destination directory (one prompt), LSP-aware
-- via snacks.rename per file. Directory items are skipped (dirs can't be moved
-- through snacks.rename); a notify is emitted if any were present in the list.
function M.bulk_move(items)
  local files = {}
  for _, it in ipairs(items or {}) do
    if it.file then files[#files + 1] = it end
  end
  if #files == 0 then return end
  local skipped = #(items or {}) - #files
  vim.ui.input({
    prompt = ("Move %d file(s) to directory: "):format(#files),
    completion = "dir",
  }, function(dir)
    if not dir or dir == "" then return end
    local target = vim.fn.expand(dir)
    for _, it in ipairs(files) do
      require("snacks.rename").rename_file({
        from = it.file,
        to = vim.fs.joinpath(target, vim.fs.basename(it.file)),
      })
    end
    if skipped > 0 then notify(("skipped %d non-file item(s)"):format(skipped)) end
  end)
end

return M
