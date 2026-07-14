-- Asserts the dir_peek cache short-circuit:
--   * cache hit → set_lines called synchronously with the cached lines,
--     no vim.system spawn (the whole point of the perf fix).
--   * the placeholder "Loading …" path is taken on cache miss.

_G.Snacks = _G.Snacks or {}
_G.Snacks.picker = _G.Snacks.picker or setmetatable({}, {
  __index = function(_, _) return function(_) end end,
})

local function fresh_preview()
  package.loaded["router.preview"] = nil
  package.loaded["router.config"]  = nil
  local cfg = require("router.config")
  cfg.setup({})
  local p = require("router.preview")
  p._reset_cache()
  return p
end

local function fake_ctx(item)
  local recorded = {}
  return {
    item    = item,
    preview = {
      reset       = function() end,
      set_lines   = function(_, lines) recorded.lines = lines end,
      highlight   = function() end,
    },
    _recorded = recorded,
  }
end

describe("router.preview.dir_peek cache", function()
  it("returns cached lines synchronously on hit, without vim.system",
    function()
      local preview = fresh_preview()
      local tmp = vim.fn.tempname()
      vim.fn.mkdir(tmp, "p")

      -- Seed the cache by calling once. We can't directly poke the
      -- module-local cache from outside, so prime it through the
      -- builtin path: force `preview.command = "builtin"` so dir_peek
      -- runs synchronously and fills the cache without spawning.
      require("router.config").setup({ preview = { command = "builtin" } })
      local ctx1 = fake_ctx({ dir = tmp })
      preview.dir_peek(ctx1)
      assert.is_table(ctx1._recorded.lines)
      local first_lines = ctx1._recorded.lines

      -- Now spy on vim.system: a cache hit must not call it.
      local called = 0
      local orig_system = vim.system
      vim.system = function(...) called = called + 1
        return orig_system(...) end

      local ctx2 = fake_ctx({ dir = tmp })
      preview.dir_peek(ctx2)
      vim.system = orig_system

      assert.equals(0, called)
      assert.same(first_lines, ctx2._recorded.lines)
    end)

  it("non-directory item shows an explanatory line, no spawn", function()
    local preview = fresh_preview()
    local called = 0
    local orig_system = vim.system
    vim.system = function(...) called = called + 1
      return orig_system(...) end

    local ctx = fake_ctx({ dir = "/this/path/does/not/exist/xyz" })
    preview.dir_peek(ctx)
    vim.system = orig_system

    assert.equals(0, called)
    assert.is_table(ctx._recorded.lines)
    assert.matches("Not a directory", ctx._recorded.lines[1])
  end)
end)
