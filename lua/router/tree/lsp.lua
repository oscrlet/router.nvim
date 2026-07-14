local source_menu = require("router.tree.source_menu")

local function word_lsp_footer()
  local F = require("router.footer")
  local chips = {}
  local cw = F.cword(); if cw then chips[#chips + 1] = cw end
  chips[#chips + 1] = F.mode("lsp")
  return chips
end

local function mode_footer(label)
  return function() return { require("router.footer").mode(label) } end
end

-- Symbol info under cursor: definitions + references merged into one
-- kind-labelled list. The cursor position can't be resolved from inside the
-- picker float, so the caller captures it at keypress and threads it through
-- ctx:
--   router.open("lsp_symbol_info",
--     { lsp_params = make_position_params(...), lsp_bufnr = 0 })
-- `cache = false` so a second invocation re-queries at the new cursor rather
-- than serving the previous symbol's list.
local function locations_to_rows(result, kind, encoding, out)
  if not result then return end
  -- `textDocument/definition` may return a single Location; references a
  -- list. Normalise to a list before converting.
  if result.uri or result.targetUri or result.range then
    result = { result }
  end
  local ok, items = pcall(vim.lsp.util.locations_to_items, result, encoding)
  if not ok then return end
  for _, it in ipairs(items) do
    out[#out + 1] = {
      text = string.format("[%s] %s", kind, (it.text or ""):gsub("^%s*", "")),
      file = it.filename,
      pos  = { it.lnum, math.max((it.col or 1) - 1, 0) },
      kind = kind,
    }
  end
end

local lsp_symbol_info = {
  title  = "LSP: symbol info",
  footer = word_lsp_footer,
  cache  = false,
  items  = function(ctx)
    local params = ctx and ctx.lsp_params
    if not params then return {} end
    local bufnr    = (ctx and ctx.lsp_bufnr) or 0
    local encoding = (ctx and ctx.lsp_encoding) or "utf-8"
    local out = {}

    local def = vim.lsp.buf_request_sync(bufnr, "textDocument/definition", params, 1000)
    if def then
      for _, r in pairs(def) do locations_to_rows(r.result, "Definition", encoding, out) end
    end

    local ref_params = vim.tbl_extend("force", {}, params,
      { context = { includeDeclaration = false } })
    local ref = vim.lsp.buf_request_sync(bufnr, "textDocument/references", ref_params, 1000)
    if ref then
      for _, r in pairs(ref) do locations_to_rows(r.result, "Reference", encoding, out) end
    end

    return out
  end,
}

-- Source items reuse the snacks lsp builtins directly as router leaves; the
-- two action items run vim.lsp.buf functions (no picker). Single source of
-- truth — no parallel source_for map / generation loop.
return source_menu.build({
  id     = "lsp",
  label  = "LSP",
  footer = word_lsp_footer,                 -- default for cword-scoped sources
  items  = {
    { id = "definitions",      label = "Go to definition",  source = "lsp_definitions" },
    { id = "references",       label = "Find references",   source = "lsp_references" },
    { id = "implementations",  label = "Implementations",   source = "lsp_implementations" },
    { id = "type_definitions", label = "Type definitions",  source = "lsp_type_definitions" },
    { id = "doc_symbols",      label = "Document symbols",  source = "lsp_symbols",
      footer = mode_footer("doc-symbols") },
    { id = "ws_symbols",       label = "Workspace symbols", source = "lsp_workspace_symbols",
      footer = mode_footer("ws-symbols") },
    { id = "diagnostics",      label = "Diagnostics",       source = "diagnostics",
      footer = mode_footer("diagnostics") },
    { id = "code_action",      label = "Code action",
      run = function() vim.lsp.buf.code_action() end },
    { id = "rename",           label = "Rename symbol",
      run = function() vim.lsp.buf.rename() end },
  },
  nodes = { lsp_symbol_info = lsp_symbol_info },
})
