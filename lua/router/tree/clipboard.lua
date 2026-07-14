local M_state = {
  initialized = false,
  ring = {},  -- { { text, regtype, time, id }, ... }, newest first
  max = 100,
  path = nil,
  next_id = 1,
}

local function path()
  if not M_state.path then
    M_state.path = vim.fn.stdpath("data") .. "/router_clipboard.json"
  end
  return M_state.path
end

local function read_file()
  local p = path()
  if vim.fn.filereadable(p) == 0 then return nil end
  local lines = vim.fn.readfile(p)
  if #lines == 0 then return nil end
  local ok, data = pcall(vim.json.decode, table.concat(lines, "\n"))
  if ok and type(data) == "table" then return data end
  return nil
end

local function write_file()
  local p = path()
  local ok, encoded = pcall(vim.json.encode, M_state.ring)
  if not ok then return end
  pcall(vim.fn.writefile, vim.split(encoded, "\n", { plain = true }), p)
end

local function load_ring()
  local data = read_file()
  if not data then return end
  M_state.ring = data
  for _, e in ipairs(M_state.ring) do
    if type(e.id) == "number" and e.id >= M_state.next_id then
      M_state.next_id = e.id + 1
    end
  end
end

local function push(entry)
  -- dedup: drop existing with same text
  local out = {}
  for _, e in ipairs(M_state.ring) do
    if e.text ~= entry.text then table.insert(out, e) end
  end
  table.insert(out, 1, entry)
  while #out > M_state.max do table.remove(out) end
  M_state.ring = out
  write_file()
end

local function invalidate_cache()
  local ok, renderer = pcall(require, "router.renderer")
  if ok and renderer.invalidate_items_cache then
    renderer.invalidate_items_cache("clipboard")
  end
end

local function on_yank()
  local ev = vim.v.event
  local text = table.concat(ev.regcontents or {}, "\n")
  if text == "" then return end
  push({
    id      = M_state.next_id,
    text    = text,
    regtype = ev.regtype or "v",
    time    = os.time(),
  })
  M_state.next_id = M_state.next_id + 1
  invalidate_cache()
end

local function init_once()
  if M_state.initialized then return end
  M_state.initialized = true
  load_ring()
  vim.api.nvim_create_autocmd("TextYankPost", {
    group    = vim.api.nvim_create_augroup("RouterClipboard", { clear = true }),
    callback = on_yank,
  })
end

local function build_items()
  local items = {}
  for i, e in ipairs(M_state.ring) do
    table.insert(items, {
      idx     = i,
      ring_id = e.id,
      text    = e.text,
      regtype = e.regtype,
      time    = e.time,
      preview = { text = e.text, ft = "text" },
    })
  end
  return items
end

local function fmt_preview(text)
  text = (text:gsub("\n", "⏎"))
  if #text > 80 then text = text:sub(1, 77) .. "…" end
  return text
end

local function paste_item(item)
  if not (item and item.text) then return end
  local lines = vim.split(item.text, "\n", { plain = true })
  local row = vim.api.nvim_win_get_cursor(0)[1]
  vim.api.nvim_buf_set_lines(0, row, row, false, lines)
end

local function delete_item(item)
  if not (item and item.ring_id) then return end
  local out = {}
  for _, e in ipairs(M_state.ring) do
    if e.id ~= item.ring_id then table.insert(out, e) end
  end
  M_state.ring = out
  write_file()
  invalidate_cache()
end

init_once()

return {
  parent = "root",
  entry  = nil,  -- folded into the Everything palette; leaves reachable by id
  nodes = {
    clipboard = {
      title = "Clipboard (yank history)",
      items = function() return build_items() end,
      on_confirm = function(item)
        if item and item.text then
          vim.schedule(function() paste_item(item) end)
        end
        return nil
      end,
      actions = {
        {
          key = "<C-y>", desc = "Copy to + register",
          run = function(item)
            if item and item.text then
              vim.fn.setreg("+", item.text)
              vim.notify("yanked to + register")
            end
          end,
          after = "stay",
        },
        {
          key = "<C-d>", desc = "Delete from history",
          run = function(item) delete_item(item) end,
          after = "refresh",
        },
      },
      picker_opts = {
        format = function(it)
          return { { fmt_preview(it.text or ""), "SnacksPickerLabel" } }
        end,
        preview = "preview",
        layout = { preview = true },
      },
      footer = function()
        return {
          require("router.footer").mode("clipboard"),
          require("router.footer").count("entries", #M_state.ring),
        }
      end,
    },
  },
}
