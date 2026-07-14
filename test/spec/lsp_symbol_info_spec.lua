-- lsp_symbol_info node: definitions + references merged into one
-- kind-labelled list, shaped as file+pos items for the picker preview.
-- The cursor can't be read from inside the picker float, so the node
-- reads position params off ctx (threaded by the caller at keypress).

_G.Snacks = _G.Snacks or {}
_G.Snacks.picker = _G.Snacks.picker or setmetatable({}, {
  __index = function(_, _) return function(_) end end,
})
_G.Snacks.picker.pick = _G.Snacks.picker.pick or function(_) end

local function fresh()
  for k, _ in pairs(package.loaded) do
    if k == "router" or k:sub(1, 7) == "router." then
      package.loaded[k] = nil
    end
  end
  local r = require("router")
  r.setup({ entry_command = "RouterLspSymbolInfoSpec", entry_keymap = nil })
  require("router.subtrees").register_all()
  return r, require("router.tree")
end

describe("lsp_symbol_info node", function()
  it("is registered with cache disabled", function()
    local _, tree = fresh()
    local node = tree.get("lsp_symbol_info")
    assert.is_table(node)
    assert.equals(false, node.cache)
    assert.is_function(node.items)
  end)

  it("returns no rows when ctx carries no params", function()
    local _, tree = fresh()
    local node = tree.get("lsp_symbol_info")
    assert.same({}, node.items({}))
    assert.same({}, node.items(nil))
  end)

  it("merges definition + reference locations into kind-labelled rows", function()
    local _, tree = fresh()
    local node = tree.get("lsp_symbol_info")

    local saved_sync = vim.lsp.buf_request_sync
    local saved_l2i  = vim.lsp.util.locations_to_items
    vim.lsp.buf_request_sync = function(_, method, _, _)
      if method == "textDocument/definition" then
        return { { result = { uri = "file:///a.lua", range = {} } } }
      else
        return { { result = { { uri = "file:///b.lua", range = {} } } } }
      end
    end
    vim.lsp.util.locations_to_items = function(locs, _)
      local out = {}
      for i = 1, #locs do
        out[i] = { filename = "/x.lua", lnum = 10, col = 5, text = "  some code" }
      end
      return out
    end

    local rows = node.items({ lsp_params = { position = {} }, lsp_bufnr = 0 })

    vim.lsp.buf_request_sync = saved_sync
    vim.lsp.util.locations_to_items = saved_l2i

    assert.equals(2, #rows)
    assert.equals("Definition", rows[1].kind)
    assert.equals("Reference", rows[2].kind)
    assert.equals("/x.lua", rows[1].file)
    assert.same({ 10, 4 }, rows[1].pos) -- col-1, 0-based
    assert.is_truthy(rows[1].text:match("^%[Definition%] some code"))
  end)
end)
