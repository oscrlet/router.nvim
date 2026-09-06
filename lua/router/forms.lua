-- Generic embedded target list. Business actions and theme ownership stay with
-- the caller; confirmation deliberately does not imply outgoing retirement.
local M = {}

-- Standalone floating menus use the same Volt engine as Router nodes. The
-- caller supplies targets/presentation, without owning physical window APIs.
function M.floating(opts)
  return require('volt-picker').open('custom', opts)
end

function M.is_alive(handle)
  return require('volt-picker').is_alive(handle)
end

function M.destroy(handle, reason)
  return require('volt-picker').destroy(handle, reason)
end

local function descends(win, parent)
  local seen = {}
  while vim.api.nvim_win_is_valid(win) and not seen[win] do
    if win == parent then return true end
    seen[win] = true
    local config = vim.api.nvim_win_get_config(win)
    if config.relative ~= 'win' or type(config.win) ~= 'number' then return false end
    win = config.win
  end
  return false
end

function M.open(opts)
  local parent = assert(opts.container, 'embedded form requires container')
  assert(vim.api.nvim_win_is_valid(parent), 'invalid form container')
  local origin = vim.api.nvim_get_current_win()
  local items, index = opts.items or {}, 1
  local stride = opts.density == 'comfortable' and 3 or 1
  local function row(i) return (i - 1) * stride + math.ceil(stride / 2) end
  local buf = vim.api.nvim_create_buf(false, true)
  vim.bo[buf].bufhidden = 'wipe'
  vim.bo[buf].buftype = 'nofile'
  vim.bo[buf].swapfile = false
  vim.bo[buf].filetype = opts.filetype or 'router_form'
  local lines = {}
  for i, item in ipairs(items) do
    for r = (i - 1) * stride + 1, i * stride do
      lines[r] = r == row(i) and ('  ' .. (item.text or item.label or '')) or ''
    end
  end
  if #lines == 0 then lines[1] = opts.empty_text or '  No items' end
  vim.api.nvim_buf_set_lines(buf, 0, -1, false, lines)
  vim.bo[buf].modifiable = false
  local zindex = vim.api.nvim_win_get_config(parent).zindex or 1
  for _, candidate in ipairs(vim.api.nvim_list_wins()) do
    if descends(candidate, parent) then
      zindex = math.max(zindex, vim.api.nvim_win_get_config(candidate).zindex or 1)
    end
  end
  local function geometry()
    return { relative = 'win', win = parent, row = opts.row or 0, col = 0,
      width = vim.api.nvim_win_get_width(parent),
      height = math.max(vim.api.nvim_win_get_height(parent) - (opts.row or 0), 1),
      zindex = math.min(zindex + 1, 32000), style = 'minimal', border = 'none' }
  end
  -- Populate and style before entering; never expose an empty transition cover.
  local config = geometry()
  config.noautocmd = true
  local win = vim.api.nvim_open_win(buf, false, config)
  vim.wo[win].signcolumn = 'no'
  vim.wo[win].foldcolumn = '0'
  vim.wo[win].statuscolumn = ''
  vim.wo[win].cursorline = false
  if opts.style then opts.style(win) end
  local ns = vim.api.nvim_create_namespace('router_form_selection')
  local group = vim.api.nvim_create_augroup('RouterForm' .. buf, { clear = true })
  local handle = { win = win, buf = buf }
  local closed = false
  function handle.close()
    if closed then return end
    closed = true
    pcall(vim.api.nvim_del_augroup_by_id, group)
    local focused = vim.api.nvim_get_current_win() == win
    if opts.on_close then opts.on_close(handle) end
    if vim.api.nvim_win_is_valid(win) then vim.api.nvim_win_close(win, true) end
    if focused and vim.api.nvim_win_is_valid(origin) then vim.api.nvim_set_current_win(origin) end
  end
  local function render()
    if closed or #items == 0 then return end
    vim.api.nvim_buf_clear_namespace(buf, ns, 0, -1)
    vim.api.nvim_win_set_cursor(win, { row(index), 1 })
    for r = (index - 1) * stride, index * stride - 1 do
      vim.api.nvim_buf_set_extmark(buf, ns, r, 0, {
        line_hl_group = opts.selection_hl or 'Visual', hl_eol = true,
        virt_text = { { '▌', opts.rail_hl or 'Special' } },
        virt_text_pos = 'overlay', virt_text_win_col = 0,
      })
    end
  end
  local function move(delta)
    if #items == 0 then return end
    index = ((index - 1 + delta) % #items) + 1
    render()
  end
  local function sync_selection()
    if closed or #items == 0 then return end
    index = math.min(#items, math.max(1,
      math.floor((vim.api.nvim_win_get_cursor(win)[1] - 1) / stride) + 1))
    render()
  end
  vim.api.nvim_create_autocmd('CursorMoved', {
    group = group, buffer = buf, callback = sync_selection,
  })
  local nav = opts.navigation or {}
  for key, delta in pairs({ [nav.down or 'j'] = 1, [nav.up or 'k'] = -1,
      ['<Down>'] = 1, ['<Up>'] = -1 }) do
    vim.keymap.set('n', key, function() move(delta) end, { buffer = buf })
  end
  if nav.control_up then
    for key, delta in pairs({ [nav.control_up] = -1, [nav.control_down] = 1,
        ['<C-Up>'] = -1, ['<C-Down>'] = 1 }) do
      vim.keymap.set('n', key, function() move(delta) end, { buffer = buf })
    end
    vim.keymap.set('n', '<Tab>', '<Nop>', { buffer = buf })
    -- A read-only menu has no query editor to enter.
    vim.keymap.set('n', nav.insert, '<Nop>', { buffer = buf })
  end
  vim.keymap.set('n', '<CR>', function()
    sync_selection()
    if items[index] and opts.on_confirm then opts.on_confirm(items[index], handle) end
  end, { buffer = buf })
  for _, key in ipairs({ 'q', '<Esc>' }) do
    vim.keymap.set('n', key, function()
      handle.close()
      if opts.on_dismiss then opts.on_dismiss(handle) end
    end, { buffer = buf })
  end
  vim.api.nvim_create_autocmd('WinClosed', { group = group, callback = function(event)
    if tonumber(event.match) == parent or tonumber(event.match) == win then handle.close() end
  end })
  vim.api.nvim_create_autocmd({ 'WinResized', 'VimResized' }, { group = group, callback = function()
    if not closed and vim.api.nvim_win_is_valid(parent) then
      vim.api.nvim_win_set_config(win, geometry())
    end
  end })
  render()
  if opts.on_mount then opts.on_mount(handle) end
  vim.api.nvim_set_current_win(win)
  return handle
end

return M
