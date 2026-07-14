_G.Snacks = _G.Snacks or {}
_G.Snacks.picker = _G.Snacks.picker or setmetatable({}, {
  __index = function(_, _) return function(_) end end,
})
_G.Snacks.picker.pick = _G.Snacks.picker.pick or function(_) end
-- public devicon API used by dir_peek's icon rendering
_G.Snacks.util = _G.Snacks.util or {}
_G.Snacks.util.icon = function(name, cat) return "I", "IconHl_" .. (cat or "?") end

local function fresh_preview()
  for k, _ in pairs(package.loaded) do
    if k == "router" or k:sub(1, 7) == "router." then package.loaded[k] = nil end
  end
  local r = require("router")
  r.setup({ entry_command = "RouterDirPeekSpec", entry_keymap = nil,
            preview = { command = "builtin" } })
  return require("router.preview")
end

local function tmp_dir_with(entries)
  local d = vim.fn.tempname()
  vim.fn.mkdir(d, "p")
  for _, e in ipairs(entries) do
    if e:sub(-1) == "/" then
      vim.fn.mkdir(d .. "/" .. e:sub(1, -2), "p")
    else
      vim.fn.writefile({ "x" }, d .. "/" .. e)
    end
  end
  return d
end

describe("dir_peek icon rendering (option A)", function()
  it("paints devicon virt_text extmarks per entry on ctx.buf", function()
    local preview = fresh_preview()
    local dir = tmp_dir_with({ "sub/", "a.lua", "b.txt" })

    local buf = vim.api.nvim_create_buf(false, true)
    local set
    local pv = {
      reset = function() vim.api.nvim_buf_set_lines(buf, 0, -1, false, {}) end,
      set_lines = function(_, lines)
        set = lines
        vim.api.nvim_buf_set_lines(buf, 0, -1, false, lines)
      end,
      highlight = function() end,
    }

    preview.dir_peek({ item = { dir = dir }, preview = pv, buf = buf })

    -- one (empty) line per entry
    assert.equals(3, #set)
    -- extmarks with virt_text carrying icon + name
    local marks = vim.api.nvim_buf_get_extmarks(buf, -1, 0, -1, { details = true })
    assert.equals(3, #marks)
    -- dirs sorted first → row 0 is "sub" with Directory hl
    local first = marks[1][4].virt_text
    assert.equals("I ", first[1][1])
    assert.equals("sub", first[2][1])
    assert.equals("Directory", first[2][2])
  end)

  it("falls back to plain text when ctx.buf is absent", function()
    local preview = fresh_preview()
    local dir = tmp_dir_with({ "a.lua" })
    local lines
    local pv = {
      reset = function() end,
      set_lines = function(_, l) lines = l end,
      highlight = function() end,
    }
    preview.dir_peek({ item = { dir = dir }, preview = pv })  -- no buf
    assert.is_table(lines)
    assert.equals(dir, lines[1])   -- builtin_tree header = path
  end)
end)
