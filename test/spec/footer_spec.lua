-- Asserts the Tier 1 footer slot:
--   * node.footer (string | function -> string) → opts.win.input.footer
--     + footer_pos = "left" by default.
--   * Falsy / empty footer leaves opts.win.input untouched.
--   * picker_opts-pinned footer is not clobbered.
--   * utility_grep_word's footer renders the cursor word and a cwd hint.

_G.Snacks = _G.Snacks or {}
_G.Snacks.picker = _G.Snacks.picker or setmetatable({}, {
  __index = function(_, _) return function(_) end end,
})
_G.Snacks.picker.pick = _G.Snacks.picker.pick or function(_) end

-- Force a fresh router so this spec stands alone regardless of ordering.
local function fresh()
  for k, _ in pairs(package.loaded) do
    if k == "router" or k:sub(1, 7) == "router." then
      package.loaded[k] = nil
    end
  end
  local r = require("router")
  r.setup({ entry_command = "RouterFooterSpec", entry_keymap = nil })
  return r, require("router.renderer")
end

local function capture(renderer, node, ctx)
  local got
  local prev = _G.Snacks.picker.pick
  _G.Snacks.picker.pick = function(opts) got = opts end
  pcall(renderer.show, node, ctx, nil)
  _G.Snacks.picker.pick = prev
  return got
end

local function as_node(id, spec)
  return vim.tbl_extend("force", { _id = id }, spec)
end

--- Pin chip strip to the legacy footer position (the default is now
--- "title" — see chip_position_spec for the new path). Also pin the
--- "classic" theme preset so `router.footer.cword()` keeps returning a
--- chip — under the default "premium" preset it now returns nil and the
--- utility_grep_word case below would lose its cword token.
local function pin_footer()
  require("router.config").setup({
    chips = { position = "footer" },
    theme = { preset = "classic" },
  })
end

describe("router.renderer footer slot", function()
  it("string footer lands on opts.win.input.footer with footer_pos='left'",
    function()
      local r, renderer = fresh()
      pin_footer()
      local node = as_node("n1", {
        title  = "T",
        source = "files",
        footer = "Hello world",
      })
      local opts = capture(renderer, node, r.ctx)
      assert.is_table(opts)
      assert.is_table(opts.win)
      assert.is_table(opts.win.input)
      assert.equals("Hello world", opts.win.input.footer)
      assert.equals("left", opts.win.input.footer_pos)
    end)

  it("function footer is evaluated with ctx and the result placed",
    function()
      local r, renderer = fresh()
      pin_footer()
      r.ctx.foo = "bar"
      local node = as_node("n2", {
        title  = "T",
        source = "files",
        footer = function(ctx)
          assert.is_table(ctx)
          return "ctx.foo=" .. tostring(ctx.foo)
        end,
      })
      local opts = capture(renderer, node, r.ctx)
      assert.equals("ctx.foo=bar", opts.win.input.footer)
      assert.equals("left", opts.win.input.footer_pos)
    end)

  it("nil / empty footer leaves opts.win.input alone", function()
    local r, renderer = fresh()
    pin_footer()
    -- No footer field at all.
    local node1 = as_node("n3a", { title = "T", source = "files" })
    local opts1 = capture(renderer, node1, r.ctx)
    assert.is_truthy(opts1)
    assert.is_truthy(opts1.win and opts1.win.input)
    assert.is_nil(opts1.win.input.footer)
    assert.is_nil(opts1.win.input.footer_pos)

    -- Empty string footer.
    local node2 = as_node("n3b",
      { title = "T", source = "files", footer = "" })
    local opts2 = capture(renderer, node2, r.ctx)
    assert.is_nil(opts2.win.input.footer)

    -- Function returning empty string.
    local node3 = as_node("n3c",
      { title = "T", source = "files", footer = function() return "" end })
    local opts3 = capture(renderer, node3, r.ctx)
    assert.is_nil(opts3.win.input.footer)

    -- Function that errors.
    local node4 = as_node("n3d",
      { title = "T", source = "files", footer = function() error("boom") end })
    local opts4 = capture(renderer, node4, r.ctx)
    assert.is_nil(opts4.win.input.footer)
  end)

  it("picker_opts-pinned footer is preserved (not clobbered by node.footer)",
    function()
      local r, renderer = fresh()
      pin_footer()
      local node = as_node("n4", {
        title       = "T",
        source      = "files",
        footer      = "fallback footer",
        picker_opts = {
          win = { input = { footer = "user-pinned", footer_pos = "right" } },
        },
      })
      local opts = capture(renderer, node, r.ctx)
      assert.equals("user-pinned", opts.win.input.footer)
      assert.equals("right",       opts.win.input.footer_pos)
    end)

  it("custom-item nodes also support footer", function()
    local r, renderer = fresh()
    pin_footer()
    local node = as_node("n5", {
      title  = "T",
      items  = { { id = "a", label = "A" } },
      footer = "custom",
    })
    local opts = capture(renderer, node, r.ctx)
    assert.equals("custom", opts.win.input.footer)
  end)
end)

--- Concatenate every text segment of a chunks list (for assertion
--- on the visible characters, regardless of per-segment hi).
local function chunks_text(chunks)
  if type(chunks) == "string" then return chunks end
  if type(chunks) ~= "table" then return "" end
  local parts = {}
  for _, c in ipairs(chunks) do
    if type(c) == "table" and type(c[1]) == "string" then
      parts[#parts + 1] = c[1]
    end
  end
  return table.concat(parts, "")
end

describe("utility_grep_word footer (legacy footer position)", function()
  it("renders cword + cwd as chips through the pill style", function()
    -- Stub vim.fn.expand("<cword>") to a known value without touching
    -- the live editor cursor. Restore on teardown.
    local orig_expand = vim.fn.expand
    vim.fn.expand = function(arg)
      if arg == "<cword>" then return "MyTestIdentifier" end
      return orig_expand(arg)
    end

    local r, renderer = fresh()
    pin_footer()
    require("router.subtrees").register_all()
    local raw = r._internal.tree.get("utility_grep_word")
    assert.is_table(raw, "utility_grep_word should be registered")
    local node = as_node("utility_grep_word", raw)

    local opts = capture(renderer, node, r.ctx)
    vim.fn.expand = orig_expand

    assert.is_truthy(opts and opts.win and opts.win.input,
      "renderer should produce opts.win.input")
    local rendered = opts.win.input.footer
    -- Footer may be a string OR a chunks list depending on style;
    -- chunks_text handles both. Assert only on tokens that appear
    -- regardless of the chip / string shape so the spec doesn't
    -- couple to the rendered form.
    local text = chunks_text(rendered)
    assert.matches("MyTestIdentifier", text)
    assert.matches("cwd",              text)
  end)
end)
