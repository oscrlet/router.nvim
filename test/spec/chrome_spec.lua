-- Asserts router.chrome:
--   * M.apply under premium clears opts.title, chains on_show/on_close,
--     and is idempotent on repeat calls (no double-wrapping hooks).
--   * M.apply under classic is a no-op.
--   * M.apply with opts.force_chrome = false is a no-op regardless of
--     preset.
--   * install_global_hook wraps Snacks.picker.pick; uninstall restores.
--   * The global hook causes pickers opened via Snacks.picker.pick
--     directly (the path workspace.nvim takes) to receive chrome.

_G.Snacks = _G.Snacks or {}
_G.Snacks.picker = _G.Snacks.picker or {}
_G.Snacks.picker.pick = _G.Snacks.picker.pick or function(_) end

local function fresh()
  for k, _ in pairs(package.loaded) do
    if k == "router" or k:sub(1, 7) == "router." then
      package.loaded[k] = nil
    end
  end
  require("router").setup({
    entry_command = "RouterChromeSpec",
    entry_keymap = nil,
  })
  return require("router.chrome")
end

describe("router.chrome.apply", function()
  it("under premium: clears title, chains hooks", function()
    local chrome = fresh()
    require("router.config").setup({ theme = { preset = "premium" } })
    local prev_show, prev_close = false, false
    local opts = {
      title = "Files",
      on_show  = function() prev_show  = true end,
      on_close = function() prev_close = true end,
    }
    chrome.apply(opts)
    assert.equals("", opts.title)
    assert.is_function(opts.on_show)
    assert.is_function(opts.on_close)
    -- Chained prev hooks fire.
    local picker = {
      input = {
        win  = { win = -1, opts = { title = "x" }, meta = {} },
        update = function() end,
      },
      opts = { prompt = ">" },
      update_titles = function() end,
    }
    picker.input.picker = picker
    pcall(opts.on_show, picker)
    pcall(opts.on_close, picker)
    assert.is_true(prev_show)
    assert.is_true(prev_close)
  end)

  it("under premium: patches statuscolumn to bare prompt icon", function()
    local chrome = fresh()
    require("router.config").setup({ theme = { preset = "premium" } })
    local opts = { title = "T" }
    chrome.apply(opts)
    local orig_sc = function() return "orig" end
    local picker = {
      input = {
        win  = { win = -1, opts = {}, meta = {} },
        statuscolumn = orig_sc,
        update = function() end,
      },
      opts = { prompt = ">" },
      update_titles = function() end,
    }
    picker.input.picker = picker
    pcall(opts.on_show, picker)
    assert.is_function(picker.input.statuscolumn)
    assert.is_not.equals(orig_sc, picker.input.statuscolumn)
    local sc = picker.input:statuscolumn()
    assert.is_truthy(sc:find(">", 1, true))
    assert.is_nil(sc:find("SnacksPickerInputSearch", 1, true))
    -- on_close restores prototype.
    pcall(opts.on_close, picker)
    assert.equals(orig_sc, picker.input.statuscolumn)
  end)

  it("is idempotent on repeat apply calls", function()
    local chrome = fresh()
    require("router.config").setup({ theme = { preset = "premium" } })
    local opts = { title = "Files" }
    chrome.apply(opts)
    local first_show  = opts.on_show
    local first_close = opts.on_close
    chrome.apply(opts)
    assert.equals(first_show,  opts.on_show)
    assert.equals(first_close, opts.on_close)
  end)

  it("under classic: returns opts unchanged", function()
    local chrome = fresh()
    require("router.config").setup({ theme = { preset = "classic" } })
    local opts = { title = "Files" }
    chrome.apply(opts)
    assert.equals("Files", opts.title)
    assert.is_nil(opts.on_show)
    assert.is_nil(opts.on_close)
  end)

  it("force_chrome = false: no-op even under premium", function()
    local chrome = fresh()
    require("router.config").setup({ theme = { preset = "premium" } })
    local opts = { title = "Pinned", force_chrome = false }
    chrome.apply(opts)
    assert.equals("Pinned", opts.title)
    assert.is_nil(opts.on_show)
  end)
end)

describe("router.chrome.apply picker_show_delay injection", function()
  it("cfg.picker_show_delay defaults to 50", function()
    fresh()
    local cfg = require("router.config").get()
    assert.equals(50, cfg.picker_show_delay)
  end)

  it("under premium: injects show_delay from cfg when unset", function()
    local chrome = fresh()
    require("router.config").setup({ theme = { preset = "premium" } })
    local opts = { source = "files" }
    chrome.apply(opts)
    assert.equals(50, opts.show_delay)
  end)

  it("does NOT override a caller-provided show_delay", function()
    local chrome = fresh()
    require("router.config").setup({ theme = { preset = "premium" } })
    local opts = { source = "files", show_delay = 123 }
    chrome.apply(opts)
    assert.equals(123, opts.show_delay)
  end)

  it("injects show_delay even under classic preset (perf is preset-independent)",
    function()
      local chrome = fresh()
      require("router.config").setup({ theme = { preset = "classic" } })
      local opts = { source = "files" }
      chrome.apply(opts)
      assert.equals(50, opts.show_delay)
    end)

  it("respects custom cfg.picker_show_delay value", function()
    local chrome = fresh()
    require("router.config").setup({
      theme = { preset = "premium" },
      picker_show_delay = 200,
    })
    local opts = { source = "files" }
    chrome.apply(opts)
    assert.equals(200, opts.show_delay)
  end)
end)

describe("router.chrome chip-bar default wiring", function()
  local function stub_chips_win()
    local captured = { open_calls = 0, close_calls = 0 }
    package.loaded["router.chips_win"] = {
      open = function(_, chunks)
        captured.open_calls = captured.open_calls + 1
        captured.chunks     = chunks
      end,
      close = function(_)
        captured.close_calls = captured.close_calls + 1
      end,
    }
    return captured
  end

  local function fake_picker()
    return {
      input = {
        win = { win = 1, opts = {}, meta = {} },
        update = function() end,
      },
      opts = { prompt = ">" },
      update_titles = function() end,
    }
  end

  local function chunks_text(chunks)
    if type(chunks) ~= "table" then return "" end
    local out = {}
    for _, c in ipairs(chunks) do
      if type(c) == "table" and type(c[1]) == "string" then
        out[#out + 1] = c[1]
      end
    end
    return table.concat(out, "")
  end

  it("premium + non-routed: chips_win.open fires with header + cwd chips",
    function()
      local chrome = fresh()
      require("router.config").setup({ theme = { preset = "premium" } })
      local cap = stub_chips_win()
      local opts = { source = "files" }
      chrome.apply(opts)
      assert.is_function(opts.on_show)
      -- Patch win-valid check away by using nvim's own real window? No:
      -- chips_win.open is stubbed, so we just need on_show to invoke it.
      pcall(opts.on_show, fake_picker())
      assert.equals(1, cap.open_calls)
      local txt = chunks_text(cap.chunks)
      assert.is_truthy(txt:find("Files", 1, true))
      assert.is_truthy(txt:find("cwd", 1, true))
      pcall(opts.on_close, fake_picker())
      assert.equals(1, cap.close_calls)
    end)

  it("opts._router_routed = true: chips_win.open NOT called", function()
    local chrome = fresh()
    require("router.config").setup({ theme = { preset = "premium" } })
    local cap = stub_chips_win()
    local opts = { source = "files", _router_routed = true }
    chrome.apply(opts)
    if opts.on_show then pcall(opts.on_show, fake_picker()) end
    assert.equals(0, cap.open_calls)
  end)

  it("classic preset: chips_win.open NOT called", function()
    local chrome = fresh()
    require("router.config").setup({ theme = { preset = "classic" } })
    local cap = stub_chips_win()
    local opts = { source = "files" }
    chrome.apply(opts)
    if opts.on_show then pcall(opts.on_show, fake_picker()) end
    assert.equals(0, cap.open_calls)
  end)

  it("premium + chips.position = 'footer': chips_win.open NOT called",
    function()
      local chrome = fresh()
      require("router.config").setup({
        theme = { preset = "premium" },
        chips = { position = "footer" },
      })
      local cap = stub_chips_win()
      local opts = { source = "files" }
      chrome.apply(opts)
      if opts.on_show then pcall(opts.on_show, fake_picker()) end
      assert.equals(0, cap.open_calls)
    end)

  it("humanize_source maps known + unknown sources to expected labels",
    function()
      local chrome = fresh()
      local H = chrome._internal.humanize_source
      assert.equals("Files",           H("files"))
      assert.equals("Grep",            H("grep"))
      assert.equals("Grep Word",       H("grep_word"))
      assert.equals("LSP Definitions", H("lsp_definitions"))
      assert.equals("Git Status",      H("git_status"))
      assert.equals("Unknown Source Name", H("unknown_source_name"))
    end)
end)

describe("router.chrome global hook", function()
  it("install replaces Snacks.picker.pick; uninstall restores", function()
    local chrome = fresh()
    require("router.config").setup({ theme = { preset = "premium" } })
    chrome.uninstall_global_hook()
    local orig = function(_) end
    _G.Snacks.picker.pick = orig
    chrome.install_global_hook()
    assert.is_not.equals(orig, _G.Snacks.picker.pick)
    assert.equals(orig, _G.Snacks.picker._router_chrome_orig)
    -- Idempotent.
    local wrapped = _G.Snacks.picker.pick
    chrome.install_global_hook()
    assert.equals(wrapped, _G.Snacks.picker.pick)
    chrome.uninstall_global_hook()
    assert.equals(orig, _G.Snacks.picker.pick)
    assert.is_nil(_G.Snacks.picker._router_chrome_orig)
  end)

  it("hook applies chrome to opts before forwarding to original pick",
    function()
      local chrome = fresh()
      require("router.config").setup({ theme = { preset = "premium" } })
      chrome.uninstall_global_hook()
      local seen
      _G.Snacks.picker.pick = function(opts) seen = opts end
      chrome.install_global_hook()
      -- Simulate workspace.nvim flow: bare opts table, no router hooks.
      _G.Snacks.picker.pick({ source = "files", title = "Files" })
      chrome.uninstall_global_hook()
      assert.is_table(seen)
      assert.equals("", seen.title)
      assert.is_function(seen.on_show)
      assert.is_function(seen.on_close)
    end)

  it("hook is a no-op for non-table opts", function()
    local chrome = fresh()
    require("router.config").setup({ theme = { preset = "premium" } })
    chrome.uninstall_global_hook()
    local got
    _G.Snacks.picker.pick = function(opts) got = opts end
    chrome.install_global_hook()
    pcall(_G.Snacks.picker.pick, nil)
    chrome.uninstall_global_hook()
    assert.is_nil(got)
  end)
end)
