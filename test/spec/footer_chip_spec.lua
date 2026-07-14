-- Asserts the chip-based footer pipeline:
--   * theme.footer.render passes string footers through unchanged
--   * `plain` produces a single concatenated string
--   * `bracket` produces a chunks list painted with the Comment hi
--   * `pill` produces chunks bearing the RouterFooterChip* groups
--   * empty / partial chips collapse to a smaller chunk set
--   * router.footer builders return well-formed chip records
--   * resolve_footer routes chip[] through theme.footer.render so
--     opts.win.input.footer is the rendered shape.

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
  r.setup({ entry_command = "RouterChipFooter", entry_keymap = nil })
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

local function chunk_groups(chunks)
  local seen = {}
  if type(chunks) ~= "table" then return seen end
  for _, c in ipairs(chunks) do
    if type(c) == "table" and type(c[2]) == "string" then
      seen[c[2]] = true
    end
  end
  return seen
end

describe("router.theme.footer.render", function()
  local theme_footer
  before_each(function()
    package.loaded["router.theme.footer"] = nil
    theme_footer = require("router.theme.footer")
  end)

  it("string footer is passed through unchanged", function()
    assert.equals("hello", theme_footer.render("hello", "pill"))
    assert.equals("hello", theme_footer.render("hello", "bracket"))
    assert.equals("hello", theme_footer.render("hello", "plain"))
  end)

  it("nil / empty inputs collapse to nil", function()
    assert.is_nil(theme_footer.render(nil, "pill"))
    assert.is_nil(theme_footer.render("", "pill"))
    assert.is_nil(theme_footer.render({}, "pill"))
  end)

  it("plain style yields a single string with bullet separators",
    function()
      local chips = {
        { icon = "i", label = "rg",  value = "foo" },
        { label = "cwd", value = "~" },
      }
      local out = theme_footer.render(chips, "plain")
      assert.is_string(out)
      assert.matches("rg: foo",  out)
      assert.matches("cwd: ~",   out)
      -- default sep when chip_sep is the default "  ":
      assert.matches(" · ",      out)
    end)

  it("bracket style yields chunks with Comment hi", function()
    local chips = {
      { label = "rg",  value = "foo" },
      { label = "cwd", value = "~"   },
    }
    local out = theme_footer.render(chips, "bracket")
    assert.is_table(out)
    local groups = chunk_groups(out)
    assert.is_true(groups["Comment"] == true)
    local text = chunks_text(out)
    assert.matches("%[ rg: foo %]",  text)
    assert.matches("%[ cwd: ~ %]",   text)
  end)

  it("pill style yields chunks bearing RouterFooterChip* groups",
    function()
      local chips = {
        { icon = "i", label = "rg",  value = "foo" },
        { label = "cwd", value = "~"   },
      }
      local out = theme_footer.render(chips, "pill")
      assert.is_table(out)
      local groups = chunk_groups(out)
      assert.is_true(groups["RouterFooterChipLeft"]  == true)
      assert.is_true(groups["RouterFooterChipLabel"] == true)
      assert.is_true(groups["RouterFooterChipValue"] == true)
      assert.is_true(groups["RouterFooterChipRight"] == true)
      assert.is_true(groups["RouterFooterChipSep"]   == true,
        "two chips → at least one Sep chunk between them")
      local text = chunks_text(out)
      assert.matches("rg",  text)
      assert.matches("foo", text)
      assert.matches("cwd", text)
      assert.matches("~",   text)
    end)

  it("pill style omits label/value/sep chunks when chips lack fields",
    function()
      -- Single label-only chip: no separator, no value group.
      local out = theme_footer.render(
        { { label = "modeOnly" } }, "pill")
      assert.is_table(out)
      local groups = chunk_groups(out)
      assert.is_true(groups["RouterFooterChipLabel"] == true)
      assert.is_nil(groups["RouterFooterChipValue"])
      assert.is_nil(groups["RouterFooterChipSep"])

      -- Single value-only chip.
      local out2 = theme_footer.render(
        { { value = "v" } }, "pill")
      local groups2 = chunk_groups(out2)
      assert.is_true(groups2["RouterFooterChipValue"] == true)
      assert.is_nil(groups2["RouterFooterChipLabel"])
    end)

  it("pre-rendered chunks list passes through", function()
    local chunks = { { "x", "Comment" }, { "y", "Comment" } }
    assert.same(chunks, theme_footer.render(chunks, "pill"))
  end)
end)

describe("router.footer builders", function()
  local F
  before_each(function()
    package.loaded["router.footer"] = nil
    F = require("router.footer")
    F._reset_cache()
  end)

  it("cwd returns icon+label+value chip", function()
    local chip = F.cwd()
    assert.is_table(chip)
    assert.is_string(chip.value)
    assert.equals("cwd", chip.label)
  end)

  it("cword omits when cursor is on no word", function()
    require("router.config").setup({ theme = { preset = "classic" } })
    local orig_expand = vim.fn.expand
    vim.fn.expand = function(arg)
      if arg == "<cword>" then return "" end
      return orig_expand(arg)
    end
    local chip = F.cword()
    vim.fn.expand = orig_expand
    assert.is_nil(chip)
  end)

  it("cword returns a chip with the cursor word", function()
    require("router.config").setup({ theme = { preset = "classic" } })
    local orig_expand = vim.fn.expand
    vim.fn.expand = function(arg)
      if arg == "<cword>" then return "Hello" end
      return orig_expand(arg)
    end
    local chip = F.cword()
    vim.fn.expand = orig_expand
    assert.is_table(chip)
    assert.equals("Hello", chip.value)
    assert.equals("word",  chip.label)
  end)

  it("cword returns nil under premium preset regardless of <cword>",
    function()
      require("router.config").setup({ theme = { preset = "premium" } })
      local orig_expand = vim.fn.expand
      vim.fn.expand = function(arg)
        if arg == "<cword>" then return "Hello" end
        return orig_expand(arg)
      end
      local chip = F.cword()
      vim.fn.expand = orig_expand
      assert.is_nil(chip)
    end)

  it("count and mode helpers shape correctly", function()
    local c = F.count("entries", 7)
    assert.equals("entries", c.label)
    assert.equals("7",       c.value)

    local m = F.mode("foo")
    assert.equals("foo", m.label)
    assert.is_nil(m.value)
  end)

  it("scope is sourced from ctx.search.scope", function()
    assert.is_nil(F.scope({}))
    assert.is_nil(F.scope({ search = {} }))
    local s = F.scope({ search = { scope = "git_root" } })
    assert.is_table(s)
    assert.equals("git_root", s.value)
  end)
end)

describe("renderer wires chip footers through theme.footer", function()
  -- The default chip position is "title"; these tests assert the
  -- legacy footer-position behaviour, so each force-pins
  -- cfg.chips.position = "footer" up front.
  local function pin_footer()
    require("router.config").setup({
      chips = { position = "footer" },
    })
  end

  it("chip-list footer ends up as opts.win.input.footer chunks list",
    function()
      local r, renderer = fresh()
      pin_footer()
      local node = as_node("nC1", {
        title  = "T",
        source = "files",
        footer = function()
          return {
            { label = "rg",  value = "foo" },
            { label = "cwd", value = "~"   },
          }
        end,
      })
      local opts = capture(renderer, node, r.ctx)
      assert.is_truthy(opts and opts.win and opts.win.input)
      local f = opts.win.input.footer
      assert.is_table(f)
      local text = chunks_text(f)
      assert.matches("rg",  text)
      assert.matches("cwd", text)
      assert.equals("left", opts.win.input.footer_pos)
    end)

  it("string footer still goes through and stays a string", function()
    local r, renderer = fresh()
    pin_footer()
    local node = as_node("nC2", {
      title  = "T",
      source = "files",
      footer = "plain string",
    })
    local opts = capture(renderer, node, r.ctx)
    assert.equals("plain string", opts.win.input.footer)
    assert.equals("left",         opts.win.input.footer_pos)
  end)

  it("style config switch swaps the rendered shape", function()
    local r, renderer = fresh()
    require("router.config").setup({
      chips = { position = "footer", style = "bracket" },
    })
    local node = as_node("nC3", {
      title  = "T",
      source = "files",
      footer = function()
        return { { label = "rg", value = "foo" } }
      end,
    })
    local opts = capture(renderer, node, r.ctx)
    local f = opts.win.input.footer
    assert.is_table(f)
    local text = chunks_text(f)
    assert.matches("%[ rg: foo %]", text)
  end)

  it("plain style produces a string", function()
    local r, renderer = fresh()
    require("router.config").setup({
      chips = { position = "footer", style = "plain" },
    })
    local node = as_node("nC4", {
      title  = "T",
      source = "files",
      footer = function()
        return { { label = "rg", value = "foo" } }
      end,
    })
    local opts = capture(renderer, node, r.ctx)
    assert.is_string(opts.win.input.footer)
    assert.matches("rg: foo", opts.win.input.footer)
  end)

  it("legacy cfg.footer.style is honored when cfg.chips.style unset",
    function()
      local r, renderer = fresh()
      require("router.config").setup({
        chips  = { position = "footer" },
        footer = { style    = "bracket" },
      })
      local node = as_node("nC5", {
        title  = "T",
        source = "files",
        footer = function() return { { label = "rg", value = "foo" } } end,
      })
      local opts = capture(renderer, node, r.ctx)
      local text = chunks_text(opts.win.input.footer)
      assert.matches("%[ rg: foo %]", text)
    end)
end)
