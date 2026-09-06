-- Run with -u NONE; intentionally exclude the user's configuration runtime.
vim.opt.runtimepath = { vim.env.VIMRUNTIME, vim.fn.getcwd() }
vim.o.swapfile = false
local origin = vim.api.nvim_get_current_win()
local selected
local forms = require('router.forms')
local form = forms.open({
  container = origin,
  row = 4,
  items = { { text = 'First' }, { text = 'Second' } },
  density = 'comfortable',
  on_confirm = function(item, handle)
    selected = item.text
    -- Caller can retain outgoing content until its transaction commits.
    assert(vim.api.nvim_win_is_valid(handle.win))
  end,
})
assert(vim.api.nvim_get_current_win() == form.win)
assert(vim.api.nvim_win_get_config(form.win).relative == 'win')
assert(vim.api.nvim_buf_get_lines(form.buf, 1, 2, false)[1] == '  First')
vim.api.nvim_feedkeys('j' .. vim.api.nvim_replace_termcodes('<CR>', true, false, true), 'xt', false)
assert(selected == 'Second', 'real keys select and confirm second target')
assert(vim.api.nvim_win_is_valid(form.win), 'confirmation must not retire outgoing content')
form.close()
assert(not vim.api.nvim_win_is_valid(form.win))
assert(vim.api.nvim_get_current_win() == origin)
local empty = forms.open({ container = origin, items = {} })
vim.api.nvim_feedkeys('jk' .. vim.api.nvim_replace_termcodes('<CR><Esc>', true, false, true), 'xt', false)
assert(not vim.api.nvim_win_is_valid(empty.win), 'empty form must dismiss safely')
local parent = vim.api.nvim_open_win(vim.api.nvim_create_buf(false, true), false,
  { relative = 'editor', row = 1, col = 1, width = 30, height = 10 })
local child = forms.open({ container = parent, items = { { text = 'Child' } } })
vim.api.nvim_win_close(parent, true)
assert(not vim.api.nvim_win_is_valid(child.win), 'parent retirement must retire its form')
assert(vim.api.nvim_get_current_win() == origin)
for name in pairs(package.loaded) do
  assert(not name:match('^workbench'), 'Router must not load Workbench')
end
print('Router standalone embedded form: ok')
