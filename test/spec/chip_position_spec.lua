-- Asserts the Tier-3 chip strip dispatch:
--   * Default cfg.chips.position == "top"
--   * "top" leaves opts.layout / opts.win untouched and chains
--     opts.on_show (which calls into router.chips_win at runtime)
--   * legacy "title" → aliases to "top" with a one-time deprecation
--     notify
--   * "footer" still wires opts.win.input.footer (legacy)
--   * "off" produces no chip wiring at all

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
  r.setup({ entry_command = "RouterChipPositionSpec", entry_keymap = nil })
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

describe("chip strip position", function()
  it("defaults cfg.chips.position to 'top' and inherits style from "
     .. "cfg.footer", function()
    local _r, _renderer = fresh()
    local cfg = require("router.config").get()
    assert.equals("top", cfg.chips.position)
    assert.is_nil(cfg.chips.style)
    assert.is_nil(cfg.chips.chip_sep)
    assert.equals("pill", cfg.footer.style)
    assert.equals("  ",   cfg.footer.chip_sep)
  end)

  it("'top' leaves opts.layout / opts.win untouched and chains on_show",
    function()
      local r, renderer = fresh()
      r._internal.tree.register_node("nT", { title = "Search" })
      r._internal.stack.push("nT", r.ctx, nil)
      local node = as_node("nT", {
        title  = "Search",
        source = "files",
        footer = function()
          return { { label = "rg", value = "foo" } }
        end,
      })
      local opts = capture(renderer, node, r.ctx)
      -- Layout untouched: not patched into a chunks-bearing tree.
      -- (Renderer may still set opts.layout for non-source nodes via
      -- the preview branch, but for source-backed nodes like this one
      -- the chip dispatch must not mutate it.)
      assert.is_nil(opts.layout,
        "renderer should not patch opts.layout for top placement")
      -- opts.win should not carry a chips_bar key (we strip it after
      -- reading the override).
      if opts.win then
        assert.is_nil(opts.win.chips_bar)
      end
      -- Footer slot left untouched in top placement.
      assert.is_true(opts.win == nil or opts.win.input == nil
        or opts.win.input.footer == nil)
      -- on_show is set so chips_win.open fires at runtime.
      assert.is_function(opts.on_show)
      -- on_close is set so chips_win.close fires at runtime.
      assert.is_function(opts.on_close)
    end)

  it("'top' chains a previously-set on_show", function()
    local r, renderer = fresh()
    r._internal.tree.register_node("nC", { title = "C" })
    r._internal.stack.push("nC", r.ctx, nil)
    local seen = {}
    local node = as_node("nC", {
      title  = "C",
      source = "files",
      footer = function() return { { label = "rg", value = "foo" } } end,
      picker_opts = {
        on_show = function(_) seen.prev = true end,
      },
    })
    local opts = capture(renderer, node, r.ctx)
    assert.is_function(opts.on_show)
    -- Fire it with a fake picker whose input.win.win is invalid so
    -- chips_win.open returns nil without errors. The prior on_show
    -- must still have run.
    pcall(opts.on_show, { input = { win = { win = -1 } } })
    assert.is_true(seen.prev)
  end)

  it("'top' chains a previously-set on_close", function()
    local r, renderer = fresh()
    r._internal.tree.register_node("nCC", { title = "CC" })
    r._internal.stack.push("nCC", r.ctx, nil)
    local seen = {}
    local node = as_node("nCC", {
      title  = "CC",
      source = "files",
      footer = function() return { { label = "rg", value = "foo" } } end,
      picker_opts = {
        on_close = function(_) seen.prev = true end,
      },
    })
    local opts = capture(renderer, node, r.ctx)
    assert.is_function(opts.on_close)
    pcall(opts.on_close, { input = { win = { win = -1 } } })
    assert.is_true(seen.prev)
  end)

  it("legacy position = 'title' aliases to 'top' with a deprecation "
    .. "notify", function()
      fresh()
      local notified = {}
      local prev_notify = vim.notify
      vim.notify = function(msg, lvl)
        notified[#notified + 1] = { msg = msg, lvl = lvl }
      end
      require("router.config").setup({
        chips = { position = "title" },
      })
      vim.notify = prev_notify
      local cfg = require("router.config").get()
      assert.equals("top", cfg.chips.position)
      local found
      for _, n in ipairs(notified) do
        if type(n.msg) == "string" and n.msg:find("deprecated", 1, true) then
          found = n
          break
        end
      end
      assert.is_table(found,
        "expected a deprecation notify when position = 'title'")
    end)

  it("'footer' still wires opts.win.input.footer", function()
    local r, renderer = fresh()
    require("router.config").setup({ chips = { position = "footer" } })
    local node = as_node("nF", {
      title  = "F",
      source = "files",
      footer = function()
        return { { label = "rg", value = "foo" } }
      end,
    })
    local opts = capture(renderer, node, r.ctx)
    assert.is_truthy(opts.win and opts.win.input)
    assert.is_table(opts.win.input.footer)
    assert.equals("left", opts.win.input.footer_pos)
    local text = ""
    for _, c in ipairs(opts.win.input.footer) do
      if type(c) == "table" then text = text .. (c[1] or "") end
    end
    assert.matches("rg",  text)
    assert.matches("foo", text)
  end)

  it("'off' emits no chip wiring", function()
    local r, renderer = fresh()
    require("router.config").setup({ chips = { position = "off" } })
    -- An on_show set by node spec must still flow through, but the
    -- renderer must not prepend chip wiring on top of it.
    local node = as_node("nO", {
      title  = "O",
      source = "files",
      footer = function() return { { label = "rg", value = "foo" } } end,
    })
    local opts = capture(renderer, node, r.ctx)
    -- No footer chunks injected.
    assert.is_true(opts.win == nil or opts.win.input == nil
      or opts.win.input.footer == nil)
    -- No on_close set by chip dispatch.
    assert.is_nil(opts.on_close)
  end)

  it("'top' picker_opts.win.chips_bar.virt overrides the rendered "
    .. "chunks and is stripped from opts.win", function()
      local r, renderer = fresh()
      r._internal.tree.register_node("nOv", { title = "Ov" })
      r._internal.stack.push("nOv", r.ctx, nil)
      local custom = { { "OVR", "RouterFooterChipLabel" } }
      local node = as_node("nOv", {
        title  = "Ov",
        source = "files",
        footer = function() return { { label = "x", value = "y" } } end,
        picker_opts = {
          win = { chips_bar = { virt = custom } },
        },
      })
      local opts = capture(renderer, node, r.ctx)
      -- chips_bar key removed before snacks sees opts.
      assert.is_true(opts.win == nil or opts.win.chips_bar == nil)
      assert.is_function(opts.on_show)
    end)
end)

describe("router.footer.breadcrumb builder", function()
  it("returns nil for empty / nil input", function()
    local F = require("router.footer")
    assert.is_nil(F.breadcrumb(nil))
    assert.is_nil(F.breadcrumb(""))
  end)

  it("returns a chip with the breadcrumb kind discriminator", function()
    local F = require("router.footer")
    local chip = F.breadcrumb("root > foo")
    assert.is_table(chip)
    assert.equals("breadcrumb", chip._kind)
    assert.equals("root > foo", chip.label)
  end)
end)

describe("premium preset title + cword suppression", function()
  it("premium preset forces opts.title to '' for source-backed nodes",
    function()
      local r, renderer = fresh()
      require("router.config").setup({ theme = { preset = "premium" } })
      r._internal.tree.register_node("nPT", { title = "Files" })
      r._internal.stack.push("nPT", r.ctx, nil)
      local node = as_node("nPT", {
        title  = "Files",
        source = "files",
      })
      local opts = capture(renderer, node, r.ctx)
      assert.equals("", opts.title,
        "premium preset should empty the input title slot")
    end)

  it("premium preset marks opts._router_routed so chrome doesn't "
     .. "double-wire chip bar", function()
      local r, renderer = fresh()
      require("router.config").setup({ theme = { preset = "premium" } })
      r._internal.tree.register_node("nPR", { title = "Files" })
      r._internal.stack.push("nPR", r.ctx, nil)
      local node = as_node("nPR", {
        title  = "Files",
        source = "files",
      })
      local opts = capture(renderer, node, r.ctx)
      assert.is_true(opts._router_routed,
        "renderer must mark opts._router_routed so chrome.apply skips "
          .. "its default chip-bar wiring")
    end)

  it("premium preset still honors node.force_title", function()
    local r, renderer = fresh()
    require("router.config").setup({ theme = { preset = "premium" } })
    r._internal.tree.register_node("nPF", { title = "Files" })
    r._internal.stack.push("nPF", r.ctx, nil)
    local node = as_node("nPF", {
      title       = "Files",
      source      = "files",
      force_title = "Narrowed (3)",
    })
    local opts = capture(renderer, node, r.ctx)
    assert.equals("Narrowed (3)", opts.title,
      "force_title is an explicit caller choice and must win")
  end)

  it("classic preset leaves opts.title as the breadcrumb / node title",
    function()
      local r, renderer = fresh()
      require("router.config").setup({ theme = { preset = "classic" } })
      r._internal.tree.register_node("nCT", { title = "Files" })
      r._internal.stack.push("nCT", r.ctx, nil)
      local node = as_node("nCT", {
        title  = "Files",
        source = "files",
      })
      local opts = capture(renderer, node, r.ctx)
      assert.is_string(opts.title)
      assert.is_true(opts.title ~= "",
        "classic preset preserves a non-empty title")
    end)

  it("router.footer.cword returns nil under premium preset", function()
    fresh()
    require("router.config").setup({ theme = { preset = "premium" } })
    package.loaded["router.footer"] = nil
    local F = require("router.footer")
    local orig_expand = vim.fn.expand
    vim.fn.expand = function(arg)
      if arg == "<cword>" then return "Anything" end
      return orig_expand(arg)
    end
    local chip = F.cword()
    vim.fn.expand = orig_expand
    assert.is_nil(chip,
      "premium preset drops the cword chip regardless of <cword>")
  end)

  it("premium on_show clears input title_tpl and re-renders titles",
    function()
      local r, renderer = fresh()
      require("router.config").setup({ theme = { preset = "premium" } })
      r._internal.tree.register_node("nPC", { title = "Files" })
      r._internal.stack.push("nPC", r.ctx, nil)
      local node = as_node("nPC", {
        title  = "Files",
        source = "files",
      })
      local opts = capture(renderer, node, r.ctx)
      assert.is_function(opts.on_show)
      local called = false
      local picker = {
        input = {
          win = {
            win  = -1,
            opts = { title = "{title} {live} {flags}" },
            meta = {},
          },
          update = function() end,
        },
        opts = { prompt = ">" },
        update_titles = function() called = true end,
      }
      picker.input.picker = picker
      pcall(opts.on_show, picker)
      assert.equals("", picker.input.win.opts.title)
      assert.equals("", picker.input.win.meta.title_tpl)
      assert.is_true(called)
      assert.is_function(picker.input.statuscolumn)
      local sc = picker.input:statuscolumn()
      assert.is_string(sc)
      assert.is_truthy(sc:find(">", 1, true))
      assert.is_nil(sc:find("SnacksPickerInputSearch", 1, true))
    end)

  it("premium on_show does NOT clobber when node.force_title is set",
    function()
      local r, renderer = fresh()
      require("router.config").setup({ theme = { preset = "premium" } })
      r._internal.tree.register_node("nPFT", { title = "Files" })
      r._internal.stack.push("nPFT", r.ctx, nil)
      local node = as_node("nPFT", {
        title       = "Files",
        source      = "files",
        force_title = "Narrowed (3)",
      })
      local opts = capture(renderer, node, r.ctx)
      local orig_sc = function() return "orig-sc" end
      local picker = {
        input = {
          win = {
            win  = -1,
            opts = { title = "{title} {live} {flags}" },
            meta = {},
          },
          statuscolumn = orig_sc,
          update = function() end,
        },
        opts = { prompt = ">" },
        update_titles = function() end,
      }
      pcall(opts.on_show, picker)
      assert.equals("{title} {live} {flags}", picker.input.win.opts.title)
      assert.equals(orig_sc, picker.input.statuscolumn)
    end)

  it("classic on_show does NOT clobber input title or statuscolumn",
    function()
      local r, renderer = fresh()
      require("router.config").setup({ theme = { preset = "classic" } })
      r._internal.tree.register_node("nCC2", { title = "Files" })
      r._internal.stack.push("nCC2", r.ctx, nil)
      local node = as_node("nCC2", {
        title  = "Files",
        source = "files",
      })
      local opts = capture(renderer, node, r.ctx)
      local orig_sc = function() return "orig-sc" end
      local picker = {
        input = {
          win = {
            win  = -1,
            opts = { title = "{title} {live} {flags}" },
            meta = {},
          },
          statuscolumn = orig_sc,
          update = function() end,
        },
        opts = { prompt = ">" },
        update_titles = function() end,
      }
      pcall(opts.on_show, picker)
      assert.equals("{title} {live} {flags}", picker.input.win.opts.title)
      assert.equals(orig_sc, picker.input.statuscolumn)
    end)

  it("router.footer.cword returns a chip under classic preset", function()
    fresh()
    require("router.config").setup({ theme = { preset = "classic" } })
    package.loaded["router.footer"] = nil
    local F = require("router.footer")
    local orig_expand = vim.fn.expand
    vim.fn.expand = function(arg)
      if arg == "<cword>" then return "MyWord" end
      return orig_expand(arg)
    end
    local chip = F.cword()
    vim.fn.expand = orig_expand
    assert.is_table(chip)
    assert.equals("MyWord", chip.value)
    assert.equals("word",   chip.label)
  end)
end)
