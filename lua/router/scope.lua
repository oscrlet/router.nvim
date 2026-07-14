-- Selectable search scopes. Each option carries a uniform `get(on_done)`
-- callback: on_done(dirs, chip) on success, on_done(nil) on cancel. This
-- unifies synchronous scopes (cwd) and interactive ones (pick a dir, pick a
-- project) behind one contract. router stays decoupled from workspace.nvim:
-- the builtins live here; external scopes (tab/session/global projects) are
-- contributed via M.register at the integrator's setup time.
local M = {}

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

-- Prompt for one (multi=false) or several (multi=true) directories, then call
-- on_done(dirs). Empty input finishes.
local function prompt_dirs(multi, on_done)
  local results = {}
  local function step()
    vim.ui.input({
      prompt = multi
          and ("Directory %d (empty to finish): "):format(#results + 1)
          or "Directory: ",
      completion = "dir",
    }, function(dir)
      if not dir or dir == "" then on_done(results); return end
      table.insert(results, vim.fn.expand(dir))
      if multi then step() else on_done(results) end
    end)
  end
  step()
end

-- Builtin options, in menu order.
M.options = {
  { id = "cwd", label = "Current directory",
    get = function(cb) cb({ vim.uv.cwd() }, "cwd") end },
  { id = "buffer_dir", label = "Current buffer's directory",
    get = function(cb) cb({ buffer_dir() }, "buf-dir") end },
  { id = "git_root", label = "Git root",
    get = function(cb) cb({ git_root() }, "git-root") end },
  { id = "pick_dir", label = "Pick directory…",
    get = function(cb)
      prompt_dirs(false, function(d)
        if d and #d > 0 then cb(d, vim.fn.fnamemodify(d[1], ":t")) else cb(nil) end
      end)
    end },
  { id = "pick_dirs", label = "Pick multiple directories…",
    get = function(cb)
      prompt_dirs(true, function(d)
        if d and #d > 0 then cb(d, ("%d dirs"):format(#d)) else cb(nil) end
      end)
    end },
}

-- Externally-contributed scopes (e.g. workspace.nvim tab/session/project).
M._registered = {}

--- Register an additional scope option: { id, label, get = fn(on_done) }.
function M.register(opt)
  table.insert(M._registered, opt)
end

--- All scope options: builtins followed by registered ones.
function M.all()
  local out = {}
  for _, o in ipairs(M.options) do out[#out + 1] = o end
  for _, o in ipairs(M._registered) do out[#out + 1] = o end
  return out
end

return M
