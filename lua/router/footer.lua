-- Reusable chip builders for `node.footer`.
--
-- Each builder returns a single `{ icon?, label?, value? }` record (or
-- nil to omit). Tree authors compose chip lists by calling these and
-- filtering out the nils:
--
--   footer = function(ctx)
--     local f = require("router.footer")
--     local out = {}
--     local cw = f.cword(); if cw then table.insert(out, cw) end
--     table.insert(out, f.cwd())
--     return out
--   end

local M = {}

-- Chip glyphs are built from Nerd-Font codepoints (FontAwesome PUA, present
-- in every Nerd Font) rather than literal chars, so the source stays
-- 7-bit-clean and immune to PUA stripping in tooling.
local U = vim.fn.nr2char

-- Breadcrumb / status-chip identity (shared by the volt backend's status
-- bar and the narrow path). Each entry is { keyword, glyph, kind }:
--   glyph → identity by SHAPE (which source family this crumb is).
--   kind  → identity by COLOUR; the volt status bar maps the kind token to a
--           muted semantic hue on the icon (search/git/lsp/diagnostic/nav/alt).
-- Keyword-matched on the lower-cased crumb label; order matters (first hit
-- wins → specific before generic).
local CRUMB_ICONS = {
  { "grep",        U(0xF002), "search" }, { "live",   U(0xF002), "search" }, { "search", U(0xF002), "search" }, { "ripgrep", U(0xF002), "search" },
  { "buffer",      U(0xF0C5), "nav" },
  { "branch",      U(0xF126), "git" }, { "commit", U(0xF126), "git" }, { "stash",  U(0xF126), "git" }, { "git",     U(0xF126), "git" },
  { "diagnostic",  U(0xF071), "diagnostic" },
  { "symbol",      U(0xF1B2), "lsp" }, { "definition", U(0xF1B2), "lsp" }, { "reference", U(0xF1B2), "lsp" }, { "lsp", U(0xF1B2), "lsp" },
  { "explore",     U(0xF07B), "nav" }, { "director",   U(0xF07B), "nav" }, { "browse",    U(0xF07B), "nav" },
  { "recent",      U(0xF1DA), "alt" }, { "oldfile",    U(0xF1DA), "alt" }, { "history",   U(0xF1DA), "alt" },
  { "mark",        U(0xF02E), "alt" }, { "jump",       U(0xF02E), "alt" },
  { "keymap",      U(0xF11C), "alt" }, { "command",    U(0xF11C), "alt" },
  { "help",        U(0xF059), "alt" },
  { "find",        U(0xF15B), "nav" }, { "file",       U(0xF15B), "nav" },
}
local CRUMB_FALLBACK = U(0xF105)   -- chevron-right, generic breadcrumb glyph

local function crumb_match(label)
  local s = tostring(label or ""):lower()
  for _, e in ipairs(CRUMB_ICONS) do
    if s:find(e[1], 1, true) then return e end
  end
  return nil
end

--- Map a breadcrumb label to its identity glyph (first keyword hit wins).
function M.crumb_icon(label)
  local e = crumb_match(label)
  return e and e[2] or CRUMB_FALLBACK
end

--- Map a breadcrumb label to its source-family kind token (for the volt
--- status bar's semantic icon hue). Unknown → "nav".
function M.crumb_kind(label)
  local e = crumb_match(label)
  return e and e[3] or "nav"
end

local function shorten(path)
  if not path or path == "" then return path end
  local home = vim.fn.expand("$HOME")
  if home and home ~= "" then
    local p = path:gsub("^" .. vim.pesc(home), "~")
    return p
  end
  return path
end

--- The current working directory, with $HOME shortened to "~".
function M.cwd()
  return { icon = U(0xF07C), label = "cwd", value = shorten(vim.fn.getcwd()) }
end

--- The cursor word, omitted when empty.
---
--- Under `cfg.theme.preset = "premium"` this returns nil unconditionally
--- — every leaf that goes through `f.cword()` (utility grep_word, search
--- symbol, lsp definitions / references / implementations / type
--- definitions, …) silently drops the chip without each subtree needing
--- to gate on the preset itself.
function M.cword()
  local cfg = require("router.config").get()
  local preset = cfg.theme and cfg.theme.preset
  if preset == "premium" then return nil end
  local w = vim.fn.expand("<cword>")
  if not w or w == "" then return nil end
  return { icon = U(0xF031), label = "word", value = w }
end

--- Generic count chip.
function M.count(label, value)
  return { label = label, value = tostring(value) }
end

--- Mode-marker chip (icon + label, no value).
function M.mode(label, icon)
  return { icon = icon or U(0xF105), label = label }
end

--- Pull the search subtree's resolved scope, when present.
function M.scope(ctx)
  local s = ctx and ctx.search and ctx.search.scope
  if not s then return nil end
  return { icon = U(0xF0B0), label = "scope", value = s }
end

--- Breadcrumb chip — the path string the router builds for the current
--- stack ("root > foo > bar"). Rendered as a regular icon+label chip in
--- the same `RouterFooterChip*` blue family as the per-node state chips
--- so the title strip reads as a single visual row. The `_kind` field
--- is retained for back-compat with callers that filter on it.
function M.breadcrumb(crumb)
  if not crumb or crumb == "" then return nil end
  return { icon = U(0xF105), label = crumb, _kind = "breadcrumb" }
end

-- ─── Git helpers ───────────────────────────────────────────────────
-- Cache lookups per cwd for a short window so per-keypress redraws
-- never spawn `git` synchronously (5s is short enough that branch
-- switching feels live, long enough to amortise across a picker
-- session). nil entries in the cache mean "no repo here".

local _branch_cache = {}
local _repo_cache   = {}
local TTL_MS        = 5000

local function git_oneline(args)
  local out = vim.fn.systemlist(args)
  if vim.v.shell_error ~= 0 then return nil end
  if not out or not out[1] or out[1] == "" then return nil end
  return out[1]
end

--- Current git branch (omitted outside a repo or while detached).
function M.branch()
  local cwd = vim.fn.getcwd()
  local now = vim.uv.now()
  local hit = _branch_cache[cwd]
  if hit and (now - hit.t) < TTL_MS then
    return hit.chip
  end
  local b = git_oneline({ "git", "-C", cwd, "symbolic-ref", "--short", "HEAD" })
  local chip = b and { icon = U(0xF126), label = "branch", value = b } or nil
  _branch_cache[cwd] = { t = now, chip = chip }
  return chip
end

--- Repo basename (top-level dir name), omitted outside a repo.
function M.repo()
  local cwd = vim.fn.getcwd()
  local now = vim.uv.now()
  local hit = _repo_cache[cwd]
  if hit and (now - hit.t) < TTL_MS then
    return hit.chip
  end
  local top = git_oneline({ "git", "-C", cwd, "rev-parse", "--show-toplevel" })
  local chip = top and { icon = U(0xF1D3), label = "repo",
    value = vim.fn.fnamemodify(top, ":t") } or nil
  _repo_cache[cwd] = { t = now, chip = chip }
  return chip
end

-- Exposed for tests.
M._reset_cache = function()
  _branch_cache = {}
  _repo_cache   = {}
end

return M
