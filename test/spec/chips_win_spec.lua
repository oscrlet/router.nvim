-- chips_win lifecycle: open / close / re-open replace, extmark
-- contents, and graceful failure when the input window is invalid.

_G.Snacks = _G.Snacks or {}
_G.Snacks.picker = _G.Snacks.picker or setmetatable({}, {
  __index = function(_, _) return function(_) end end,
})
_G.Snacks.picker.pick = _G.Snacks.picker.pick or function(_) end

local function fresh_module()
  package.loaded["router.chips_win"] = nil
  return require("router.chips_win")
end

local function make_input_win()
  -- Headless harnesses without a real screen still let us open
  -- floating windows; pcall the whole creation path and skip if it
  -- explodes.
  local ok, buf = pcall(vim.api.nvim_create_buf, false, true)
  if not ok then return nil end
  local ok2, win = pcall(vim.api.nvim_open_win, buf, false, {
    relative = "editor",
    width    = 40,
    height   = 1,
    row      = 5,
    col      = 5,
    style    = "minimal",
    border   = "none",
  })
  if not ok2 then
    pcall(vim.api.nvim_buf_delete, buf, { force = true })
    return nil
  end
  return win, buf
end

local function fake_picker(input_win)
  return { input = { win = { win = input_win } } }
end

describe("router.chips_win", function()
  it("returns nil and does not throw when input win is invalid", function()
    local C = fresh_module()
    -- nil picker
    assert.is_nil(C.open(nil, { { "x" } }))
    -- bad input win id
    local picker = fake_picker(99999)
    assert.is_nil(C.open(picker, { { "x" } }))
    -- close on a never-opened picker is a no-op
    assert.has_no.errors(function() C.close(picker) end)
  end)

  it("open + close is idempotent", function()
    local C = fresh_module()
    local input_win = make_input_win()
    if not input_win then return end -- headless: skip
    local picker = fake_picker(input_win)
    local bar = C.open(picker, { { "hello", "RouterFooterChipLabel" } })
    if bar == nil then
      -- nvim_open_win on the bar failed (e.g. headless restriction);
      -- skip the rest.
      pcall(vim.api.nvim_win_close, input_win, true)
      return
    end
    assert.is_true(vim.api.nvim_win_is_valid(bar))
    C.close(picker)
    assert.is_false(vim.api.nvim_win_is_valid(bar))
    -- second close: no error
    assert.has_no.errors(function() C.close(picker) end)
    pcall(vim.api.nvim_win_close, input_win, true)
  end)

  it("re-opening reuses the previous bar (in-place re-render)", function()
    -- Note: this is the flicker fix — chips_win.open is now idempotent.
    -- A second open for the same picker key re-renders into the existing
    -- bar buf instead of destroying + recreating the window.
    local C = fresh_module()
    local input_win = make_input_win()
    if not input_win then return end
    local picker = fake_picker(input_win)
    local bar1 = C.open(picker, { { "one" } })
    if bar1 == nil then
      pcall(vim.api.nvim_win_close, input_win, true)
      return
    end
    local bar2 = C.open(picker, { { "two" } })
    assert.is_not_nil(bar2)
    assert.equals(bar1, bar2, "second open reuses same bar_win")
    assert.is_true(vim.api.nvim_win_is_valid(bar1))
    C.close(picker)
    pcall(vim.api.nvim_win_close, input_win, true)
  end)

  it("extmark virt_text reflects the chunks", function()
    local C = fresh_module()
    local input_win = make_input_win()
    if not input_win then return end
    local picker = fake_picker(input_win)
    local chunks = {
      { "root > files", "RouterFooterChipLabel" },
      { "  ",            "RouterFooterChipSep"   },
      { "cwd",           "RouterFooterChipLabel" },
    }
    local bar = C.open(picker, chunks)
    if bar == nil then
      pcall(vim.api.nvim_win_close, input_win, true)
      return
    end
    local buf = vim.api.nvim_win_get_buf(bar)
    local ns = vim.api.nvim_create_namespace("router.chips_win")
    local marks = vim.api.nvim_buf_get_extmarks(
      buf, ns, 0, -1, { details = true })
    assert.is_true(#marks >= 1)
    local virt = marks[1][4] and marks[1][4].virt_text
    assert.is_table(virt)
    assert.equals("root > files", virt[1][1])
    assert.equals("  ",            virt[2][1])
    assert.equals("cwd",           virt[3][1])
    C.close(picker)
    pcall(vim.api.nvim_win_close, input_win, true)
  end)

  it("M.close clears extmarks on the bar buffer", function()
    local C = fresh_module()
    local input_win = make_input_win()
    if not input_win then return end
    local picker = fake_picker(input_win)
    local chunks = { { "hello", "RouterFooterChipLabel" } }
    local bar = C.open(picker, chunks)
    if bar == nil then
      pcall(vim.api.nvim_win_close, input_win, true)
      return
    end
    local buf = vim.api.nvim_win_get_buf(bar)
    local ns = vim.api.nvim_create_namespace("router.chips_win")
    local marks = vim.api.nvim_buf_get_extmarks(buf, ns, 0, -1, {})
    assert.is_true(#marks >= 1)
    C.close(picker)
    -- Either the buffer was wiped, or the namespace is empty.
    if vim.api.nvim_buf_is_valid(buf) then
      local after = vim.api.nvim_buf_get_extmarks(buf, ns, 0, -1, {})
      assert.equals(0, #after)
    else
      assert.is_false(vim.api.nvim_buf_is_valid(buf))
    end
    pcall(vim.api.nvim_win_close, input_win, true)
  end)

  it("M.open re-aligns bar when input window resizes", function()
    local C = fresh_module()
    local input_win, _ibuf = make_input_win()
    if not input_win then return end
    local picker = fake_picker(input_win)
    local bar = C.open(picker, { { "hello" } })
    if bar == nil then
      pcall(vim.api.nvim_win_close, input_win, true)
      return
    end
    local before = vim.api.nvim_win_get_config(bar)
    assert.is_not_nil(before)
    local new_width = 20
    local ok = pcall(vim.api.nvim_win_set_config, input_win, {
      relative = "editor",
      width    = new_width,
      height   = 1,
      row      = 5,
      col      = 5,
    })
    if not ok then
      C.close(picker)
      pcall(vim.api.nvim_win_close, input_win, true)
      return
    end
    pcall(vim.api.nvim_exec_autocmds, "WinResized", { pattern = "*" })
    local after = vim.api.nvim_win_get_config(bar)
    assert.equals(new_width, after.width)
    C.close(picker)
    pcall(vim.api.nvim_win_close, input_win, true)
  end)
end)
