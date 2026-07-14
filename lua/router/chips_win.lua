-- Independent floating chip-bar window pinned above the picker's input
-- window. Owns its own buffer, namespace, and resize autocmds. Renders
-- chip chunks via extmark virt_text on column 0 of a single-line scratch
-- buffer.
--
-- See `docs/chip-strip-tier3.md` for the design.

local M = {}

-- Per-picker state. Keyed by picker table identity. Values:
--   { bar_win, bar_buf, ns, augroup }
local state = setmetatable({}, { __mode = "k" })

local function valid_win(win)
  return type(win) == "number"
    and vim.api.nvim_win_is_valid(win)
end

--- Border thickness contributed by an `nvim_open_win` border spec.
--- Returns the per-edge cell count (always symmetric for the borders
--- nvim ships: "single" / "double" / "rounded" / "solid" / "shadow").
local function border_thickness(border)
  if border == nil or border == "none" or border == "" then return 0 end
  if border == "shadow" then return 0 end       -- shadow is drop-shadow
  if type(border) == "string" then return 1 end -- single / double / rounded / solid
  if type(border) == "table"  then return 1 end -- custom char table
  return 0
end

local function place_config(input_win)
  -- Anchor in EDITOR coordinates rather than `relative = "win"`.
  -- Negative rows on relative="win" appear to be silently clamped
  -- (or interpreted to mean "row 0 of inner area"), so a bar that
  -- should sit one row above the input ends up at the same row as
  -- the input's first client row — visually overlapping it.
  --
  -- Two border-related corrections vs. a naive `width = input_cfg.width`:
  --
  --   1. `nvim_win_get_config().width` returns the INNER (client)
  --      width, excluding the input's border. To span the input
  --      window's OUTER footprint (so the bar lines up with the
  --      input's right edge / picker frame) we add `2 * thickness`.
  --
  --   2. `nvim_win_get_position()` returns the OUTER top-left in
  --      screen coords (the row/col where the border is drawn). We
  --      align `col` to that outer-left column directly so the bar
  --      starts at the same column as the input's left border.
  --
  -- Net effect: bar width and column match the picker frame's outer
  -- extent on the input row, so the chip strip is flush with both
  -- left and right edges.
  local input_cfg = vim.api.nvim_win_get_config(input_win)
  local pos       = vim.api.nvim_win_get_position(input_win)
  local pad       = border_thickness(input_cfg.border) * 2
  return {
    relative  = "editor",
    row       = math.max(pos[1] - 1, 0),
    col       = pos[2],
    width     = (input_cfg.width or 1) + pad,
    height    = 1,
    style     = "minimal",
    border    = "none",
    focusable = false,
    zindex    = (input_cfg.zindex or 50) + 1,
    noautocmd = true,
  }
end

local function render_chunks(buf, ns, chunks)
  pcall(vim.api.nvim_buf_clear_namespace, buf, ns, 0, -1)
  if type(chunks) ~= "table" or #chunks == 0 then return end
  pcall(vim.api.nvim_buf_set_extmark, buf, ns, 0, 0, {
    virt_text     = chunks,
    virt_text_pos = "overlay",
    hl_mode       = "combine",
  })
end

--- Open a 1-row floating window pinned above `picker.input.win.win` and
--- paint `chunks` via extmark virt_text. Idempotent: an existing bar
--- for this picker is closed first.
---@param picker table
---@param chunks table  snacks chunks list
---@return number? bar_win
function M.open(picker, chunks)
  if type(picker) ~= "table" then return nil end
  local input_win = picker
    and picker.input
    and picker.input.win
    and picker.input.win.win
  if not valid_win(input_win) then return nil end

  -- In-place fast path: existing bar for this picker → just re-render
  -- chunks into the existing buf + re-align to current input geometry.
  -- Avoids the close+reopen flicker on router nav transitions.
  local existing = state[picker]
  if existing and valid_win(existing.bar_win)
     and vim.api.nvim_buf_is_valid(existing.bar_buf)
  then
    pcall(vim.api.nvim_win_set_config, existing.bar_win, place_config(input_win))
    render_chunks(existing.bar_buf, existing.ns, chunks)
    return existing.bar_win
  end

  -- Fall-through: no existing or stale handles → close any stale state
  -- and create fresh.
  if existing then M.close(picker) end

  local buf = vim.api.nvim_create_buf(false, true)
  vim.api.nvim_buf_set_lines(buf, 0, -1, false, { "" })
  vim.bo[buf].bufhidden = "wipe"

  local ok_open, bar_win = pcall(vim.api.nvim_open_win, buf,
    false, place_config(input_win))
  if not ok_open or not valid_win(bar_win) then
    pcall(vim.api.nvim_buf_delete, buf, { force = true })
    return nil
  end

  -- Tie the bar's window-local highlights so:
  --
  --   1. `Normal` / `EndOfBuffer` paint the bar's own backdrop
  --      (RouterChipBar) — without the EndOfBuffer remap, neovim
  --      draws `~` markers on the empty buffer line past the
  --      virt_text.
  --
  --   2. The chunk producer in `router.theme.footer` always tags
  --      cap / sep chunks with `RouterFooterChip{Left,Right,Sep}`
  --      (legacy names anchored to the input border bg). On the bar
  --      we want those bgs to match the BAR backdrop, not the
  --      input border, so caps blend into the bar instead of
  --      reading as islands of a different shade. Window-local
  --      `winhighlight` remaps the legacy group names onto the
  --      `RouterChipBar*` variants for this window only — the
  --      footer-mode placement (legacy) is unaffected.
  pcall(function()
    vim.wo[bar_win].winhighlight = table.concat({
      "Normal:RouterChipBar",
      "EndOfBuffer:RouterChipBar",
      "RouterFooterChipLeft:RouterChipBarLeft",
      "RouterFooterChipRight:RouterChipBarRight",
      "RouterFooterChipSep:RouterChipBarSep",
    }, ",")
  end)

  local ns = vim.api.nvim_create_namespace("router.chips_win")
  render_chunks(buf, ns, chunks)

  local augroup = vim.api.nvim_create_augroup(
    "router.chips_win." .. tostring(bar_win), { clear = true })

  local function realign()
    local st = state[picker]
    if not st or st.bar_win ~= bar_win then return end
    if not valid_win(bar_win) then return end
    if not valid_win(input_win) then
      M.close(picker)
      return
    end
    pcall(vim.api.nvim_win_set_config, bar_win, place_config(input_win))
  end

  vim.api.nvim_create_autocmd({ "WinResized", "VimResized" }, {
    group    = augroup,
    callback = realign,
  })

  vim.api.nvim_create_autocmd("WinClosed", {
    group   = augroup,
    pattern = tostring(input_win),
    callback = function()
      M.close(picker)
    end,
  })

  state[picker] = {
    bar_win = bar_win,
    bar_buf = buf,
    ns      = ns,
    augroup = augroup,
  }
  return bar_win
end

--- Close the bar window, drop its buffer, deregister autocmds.
---@param picker table
function M.close(picker)
  local st = state[picker]
  if not st then return end
  state[picker] = nil

  if st.augroup then
    pcall(vim.api.nvim_del_augroup_by_id, st.augroup)
  end
  if st.bar_win and valid_win(st.bar_win) then
    pcall(vim.api.nvim_win_close, st.bar_win, true)
  end
  if st.bar_buf and vim.api.nvim_buf_is_valid(st.bar_buf) then
    pcall(vim.api.nvim_buf_delete, st.bar_buf, { force = true })
  end
end

-- Exposed for tests.
M._internal = { state = state }

return M
