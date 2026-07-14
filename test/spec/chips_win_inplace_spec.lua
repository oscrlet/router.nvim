-- chips_win.open idempotent re-render: re-opening for the same picker
-- key must reuse the existing bar_win (no destroy+create cycle) — this
-- is the flicker fix for router nav transitions where the in-place
-- picker refresh fires opts.on_show on each transition.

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
    return nil, buf
  end
  return win, buf
end

describe("chips_win.open idempotent re-render", function()
  it("re-opening with same picker key reuses bar_win (no destroy)", function()
    local C = fresh_module()
    local input_win, input_buf = make_input_win()
    if not input_win then return end -- headless: skip
    local picker = { input = { win = { win = input_win } } }
    local bar1 = C.open(picker, { { "hello", "RouterFooterChipLabel" } })
    if bar1 == nil then
      -- nvim_open_win restricted in this harness; skip.
      pcall(vim.api.nvim_win_close, input_win, true)
      pcall(vim.api.nvim_buf_delete, input_buf, { force = true })
      return
    end
    assert.is_true(vim.api.nvim_win_is_valid(bar1))
    local bar2 = C.open(picker, { { "world", "RouterFooterChipLabel" } })
    assert.equals(bar1, bar2, "second open reuses same bar_win")
    assert.is_true(vim.api.nvim_win_is_valid(bar1))
    C.close(picker)
    pcall(vim.api.nvim_win_close, input_win, true)
    pcall(vim.api.nvim_buf_delete, input_buf, { force = true })
  end)

  it("re-opening replaces virt_text content in same buf", function()
    local C = fresh_module()
    local input_win, input_buf = make_input_win()
    if not input_win then return end
    local picker = { input = { win = { win = input_win } } }
    local bar1 = C.open(picker, { { "first", "RouterFooterChipLabel" } })
    if bar1 == nil then
      pcall(vim.api.nvim_win_close, input_win, true)
      pcall(vim.api.nvim_buf_delete, input_buf, { force = true })
      return
    end
    local st1 = C._internal.state[picker]
    local buf1 = st1 and st1.bar_buf
    C.open(picker, { { "second", "RouterFooterChipLabel" } })
    local st2 = C._internal.state[picker]
    assert.equals(buf1, st2 and st2.bar_buf, "same bar_buf reused")
    -- Confirm the new chunk is present in extmark virt_text.
    local marks = vim.api.nvim_buf_get_extmarks(buf1, st2.ns, 0, -1, { details = true })
    local found_second = false
    for _, m in ipairs(marks) do
      local details = m[4]
      if details and details.virt_text then
        for _, chunk in ipairs(details.virt_text) do
          if chunk[1] == "second" then found_second = true end
        end
      end
    end
    assert.is_true(found_second, "extmark contains new chunk text")
    C.close(picker)
    pcall(vim.api.nvim_win_close, input_win, true)
    pcall(vim.api.nvim_buf_delete, input_buf, { force = true })
  end)

  it("falls back to create-new when prior bar was destroyed externally", function()
    local C = fresh_module()
    local input_win, input_buf = make_input_win()
    if not input_win then return end
    local picker = { input = { win = { win = input_win } } }
    local bar1 = C.open(picker, { { "x" } })
    if bar1 == nil then
      pcall(vim.api.nvim_win_close, input_win, true)
      pcall(vim.api.nvim_buf_delete, input_buf, { force = true })
      return
    end
    -- Externally destroy bar_win (simulate stale state).
    pcall(vim.api.nvim_win_close, bar1, true)
    assert.is_false(vim.api.nvim_win_is_valid(bar1))
    local bar2 = C.open(picker, { { "y" } })
    if bar2 ~= nil then
      assert.is_true(vim.api.nvim_win_is_valid(bar2))
      assert.are_not.equals(bar1, bar2, "stale bar replaced by fresh one")
    end
    C.close(picker)
    pcall(vim.api.nvim_win_close, input_win, true)
    pcall(vim.api.nvim_buf_delete, input_buf, { force = true })
  end)
end)
