_G.Snacks = _G.Snacks or {}
_G.Snacks.picker = _G.Snacks.picker or setmetatable({}, {
  __index = function(_, _) return function(_) end end,
})
_G.Snacks.picker.pick = _G.Snacks.picker.pick or function(_) end
_G.Snacks.util = _G.Snacks.util or {}
_G.Snacks.util.icon = function(name, cat) return "I", "IconHl_" .. (cat or "?") end

local function fresh_preview()
  for k, _ in pairs(package.loaded) do
    if k == "router" or k:sub(1, 7) == "router." then package.loaded[k] = nil end
  end
  local r = require("router")
  r.setup({ entry_command = "RouterDirsPeekSpec", entry_keymap = nil })
  return require("router.preview")
end

local function tmp_dir_with(entries)
  local d = vim.fn.tempname()
  vim.fn.mkdir(d, "p")
  for _, e in ipairs(entries) do
    vim.fn.writefile({ "x" }, d .. "/" .. e)
  end
  return d
end

describe("dirs_peek (multi-section dir expansion)", function()
  it("renders a header per section + icon extmarks for each section's entries", function()
    local preview = fresh_preview()
    local d1 = tmp_dir_with({ "a.lua" })
    local d2 = tmp_dir_with({ "b.txt", "c.md" })

    local buf = vim.api.nvim_create_buf(false, true)
    local pv = {
      reset = function() vim.api.nvim_buf_set_lines(buf, 0, -1, false, {}) end,
      set_lines = function(_, lines) vim.api.nvim_buf_set_lines(buf, 0, -1, false, lines) end,
      highlight = function() end,
    }

    preview.dirs_peek({ preview = pv, buf = buf },
      { { label = "proj1", path = d1 }, { label = "proj2", path = d2 } })

    local lines = vim.api.nvim_buf_get_lines(buf, 0, -1, false)
    -- markdown section headers
    assert.is_truthy(vim.tbl_contains(lines, "## proj1"))
    assert.is_truthy(vim.tbl_contains(lines, "## proj2"))
    -- 3 entry virt_text extmarks total (1 + 2)
    local marks = vim.api.nvim_buf_get_extmarks(buf, -1, 0, -1, { details = true })
    local virt = 0
    for _, m in ipairs(marks) do if m[4].virt_text then virt = virt + 1 end end
    assert.equals(3, virt)
  end)

  it("prepends opts.header (markdown metadata) and sets opts.ft", function()
    local preview = fresh_preview()
    local d1 = tmp_dir_with({ "a.lua" })
    local buf = vim.api.nvim_create_buf(false, true)
    local ft
    local pv = {
      reset = function() vim.api.nvim_buf_set_lines(buf, 0, -1, false, {}) end,
      set_lines = function(_, lines) vim.api.nvim_buf_set_lines(buf, 0, -1, false, lines) end,
      highlight = function(_, o) ft = o and o.ft end,
    }
    preview.dirs_peek({ preview = pv, buf = buf },
      { { label = "proj1", path = d1 } },
      { header = { "# Session: demo", "**1 project**" }, ft = "markdown" })
    local lines = vim.api.nvim_buf_get_lines(buf, 0, -1, false)
    assert.equals("# Session: demo", lines[1])
    assert.equals("markdown", ft)
  end)

  it("shows (no projects) for empty sections + no header", function()
    local preview = fresh_preview()
    local got
    local pv = { reset = function() end, set_lines = function(_, l) got = l end }
    preview.dirs_peek({ preview = pv }, {})
    assert.same({ "(no projects)" }, got)
  end)
end)
