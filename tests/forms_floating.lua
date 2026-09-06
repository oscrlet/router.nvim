vim.opt.runtimepath = { vim.env.VIMRUNTIME, vim.fn.getcwd(),
  vim.fn.fnamemodify(vim.fn.getcwd(), ':h') .. '/volt-picker.nvim',
  vim.env.SNACKS_RTP or (vim.fn.stdpath('data') .. '/lazy/snacks.nvim'),
  vim.env.VOLT_RTP or (vim.fn.stdpath('data') .. '/lazy/volt') }
vim.o.swapfile = false
local forms = require('router.forms')
local origin = vim.api.nvim_get_current_win()
local selected
local form = forms.floating({
  title = 'Standalone menu', preview = false,
  items = { { text = 'First' }, { text = 'Second' } },
  presentation = { preview_available = false, preview_visible = false, focus = 'list' },
  on_confirm = function(item) selected = item.text end,
})
assert(forms.is_alive(form))
assert(vim.wait(1000, function() return form.current() ~= nil end, 10))
forms.destroy(form, 'test_close')
assert(not forms.is_alive(form))
assert(vim.api.nvim_get_current_win() == origin)
for name in pairs(package.loaded) do
  assert(not name:match('^workbench'), 'floating Router must not load Workbench')
end
print('Router standalone floating form: ok')
