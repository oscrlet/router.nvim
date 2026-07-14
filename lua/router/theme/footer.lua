-- Render a footer payload into a value the input window's bottom
-- border can consume.
--
-- Input forms (collapsed by `M.render`):
--   * string         → returned verbatim (back-compat, no per-segment hi)
--   * chip[]         → list of `{ icon?, label?, value? }` records
--   * (already a snacks chunks list) → returned verbatim
--
-- Three styles are supported:
--   * plain    a single concatenated string, no hi groups
--   * bracket  `[ icon label: value ]` segments joined by chip_sep,
--              all painted with the `Comment` group (no font deps)
--   * pill     each chip framed by U+E0B6 / U+E0B4 half-circles,
--              icon+label and value drawn in distinct hi groups so
--              they read as a two-tone capsule (nerd-font required).
--
-- Pill hi groups (declared in `router.theme.base46`):
--   * RouterFooterChipLeft   half-circle leading the icon+label segment
--   * RouterFooterChipLabel  icon+label background
--   * RouterFooterChipValue  value background
--   * RouterFooterChipRight  half-circle trailing the value segment
--   * RouterFooterChipSep    inter-chip spacing fill

local M = {}

local PILL_LEFT  = ""  -- U+E0B6
local PILL_RIGHT = ""  -- U+E0B4

-- U+00A0 NO-BREAK SPACE. snacks's `update_titles` runs each chunk
-- through `vim.trim` and a `%s+` gsub before drawing the title. Both
-- patterns match Lua's `%s` class (` \t\n\v\f\r`) but NOT NBSP, so
-- NBSP is the only whitespace that survives. We use it for chip-inner
-- padding AND for inter-chip separators — otherwise pills lose their
-- pad-spaces and seps collapse to empty (chunk dropped), making chips
-- visually butt up against each other.
local NBSP = "\u{00A0}"

-- Pad ONLY on the leading side. snacks's `update_titles` has a HACK
-- (snacks/picker/core/picker.lua:432) that appends a regular space
-- when a chunk's last byte is not in `[%w%p]`. NBSP's last UTF-8 byte
-- (0xA0) doesn't match, so a `NBSP..text..NBSP` pad would mutate at
-- draw time into `NBSP..text..NBSP..space` — leaking 2 trailing cells
-- of the chunk's bg (accent on body chunks → an asymmetric "extra
-- space" on the right edge of every chip). By keeping only leading
-- NBSP and letting the body text end at its own last char (typically
-- `%w` / `%p`), the HACK doesn't fire and the chip closes flush.
local function nbsp_lead(s) return NBSP .. s end
local function nbsp_run(s) return (s:gsub(" ", NBSP)) end

local function looks_like_chunks(t)
  if type(t) ~= "table" or #t == 0 then return false end
  -- A chunks list is { { text, hl }, ... }; chip records have string
  -- keys (icon/label/value).
  local first = t[1]
  return type(first) == "table" and type(first[1]) == "string"
end

--- @param footer string|table|nil
--- @param style? string  "plain" | "bracket" | "pill"
--- @param chip_sep? string
--- @return string|table|nil
function M.render(footer, style, chip_sep)
  if footer == nil then return nil end
  if type(footer) == "string" then
    return footer ~= "" and footer or nil
  end
  if type(footer) ~= "table" then return nil end
  -- Already a chunks list — let the caller's choice through.
  if looks_like_chunks(footer) then return footer end
  if #footer == 0 then return nil end
  style    = style    or "pill"
  chip_sep = chip_sep or "  "
  if style == "plain"   then return M._plain(footer, chip_sep) end
  if style == "bracket" then return M._bracket(footer, chip_sep) end
  return M._pill(footer, chip_sep)
end

local function chip_label_text(c)
  local label = ""
  if c.icon  and c.icon  ~= "" then label = label .. c.icon end
  if c.label and c.label ~= "" then
    if label ~= "" then label = label .. " " end
    label = label .. c.label
  end
  return label
end

function M._plain(chips, chip_sep)
  local sep = chip_sep == "  " and " · " or chip_sep
  local parts = {}
  for _, c in ipairs(chips) do
    local label = chip_label_text(c)
    local value = c.value or ""
    if label ~= "" and value ~= "" then
      parts[#parts + 1] = label .. ": " .. value
    elseif label ~= "" then
      parts[#parts + 1] = label
    elseif value ~= "" then
      parts[#parts + 1] = value
    end
  end
  if #parts == 0 then return nil end
  return table.concat(parts, sep)
end

function M._bracket(chips, chip_sep)
  local out = {}
  for i, c in ipairs(chips) do
    local label = chip_label_text(c)
    local value = c.value or ""
    local body
    if label ~= "" and value ~= "" then
      body = "[ " .. label .. ": " .. value .. " ]"
    elseif label ~= "" then
      body = "[ " .. label .. " ]"
    elseif value ~= "" then
      body = "[ " .. value .. " ]"
    else
      body = nil
    end
    if body then
      if #out > 0 then out[#out + 1] = { chip_sep, "Comment" } end
      out[#out + 1] = { body, "Comment" }
    end
  end
  if #out == 0 then return nil end
  return out
end

--- All chips — including the breadcrumb (`_kind = "breadcrumb"`) — share
--- the `RouterFooterChip*` hi family. The breadcrumb used to route
--- through a green `RouterChipBreadcrumb*` family, but the accent-split
--- read as visually inconsistent against the rest of the strip; one
--- color across all chips (location + state) keeps the row uniform.
---
--- The `*Mask` groups are invisible siblings (fg = bg) used as trailing
--- pad caps after each body chunk. We can't end body chunks with NBSP
--- because snacks's HACK appends a regular space after any chunk whose
--- last byte is non-`%w%p` (NBSP's `0xA0` qualifies) — leaking 2 cells
--- of acc bg on the right. Instead, body chunks end at their actual
--- text (typically `%w` / `%p`, no HACK), and a single-cell `.` chunk
--- with mask hi follows: `.` is `%p` so HACK is also suppressed, and
--- because mask hi has fg = bg the `.` itself renders invisible — net
--- exactly one trailing cell of acc bg, mirroring the leading NBSP.
local function pill_groups(_chip)
  return {
    label      = "RouterFooterChipLabel",
    value      = "RouterFooterChipValue",
    left       = "RouterFooterChipLeft",
    right      = "RouterFooterChipRight",
    label_mask = "RouterFooterChipLabelMask",
    value_mask = "RouterFooterChipValueMask",
  }
end

-- Trailing pad mark. A single `.` rendered with a fg = bg hi group, so
-- the cell shows exactly the body bg color and the dot itself is
-- invisible. `.` matches Lua's `%p` class, which means snacks's
-- last-byte HACK at picker.lua:432 keeps the chunk text intact (no
-- regular space appended). Net: 1 cell of right-side body padding.
local PAD_MASK = "."

function M._pill(chips, chip_sep)
  local out = {}
  local function append(chunk)
    out[#out + 1] = chunk
  end
  -- Inter-chip sep: NBSP-ify any regular spaces so vim.trim/gsub leaves
  -- it intact. Empty-after-conversion falls back to a single NBSP so
  -- adjacent chips never merge into a single visual pill.
  local sep = nbsp_run(chip_sep or "  ")
  if sep == "" then sep = NBSP end
  for _, c in ipairs(chips) do
    local g = pill_groups(c)
    local label = chip_label_text(c)
    local value = c.value or ""
    local has_label = label ~= ""
    local has_value = value ~= ""
    if has_label or has_value then
      if #out > 0 then append({ sep, "RouterFooterChipSep" }) end
      if has_label and has_value then
        append({ PILL_LEFT,        g.left       })
        append({ nbsp_lead(label), g.label      })
        append({ PAD_MASK,         g.label_mask })
        append({ nbsp_lead(value), g.value      })
        append({ PAD_MASK,         g.value_mask })
        append({ PILL_RIGHT,       g.right      })
      elseif has_label then
        -- single-tone capsule painted in label color; both caps borrow
        -- the label-side hi so the value-side group can stay valued.
        append({ PILL_LEFT,        g.left       })
        append({ nbsp_lead(label), g.label      })
        append({ PAD_MASK,         g.label_mask })
        append({ PILL_RIGHT,       g.left       })
      else  -- value only
        append({ PILL_LEFT,        g.right      })
        append({ nbsp_lead(value), g.value      })
        append({ PAD_MASK,         g.value_mask })
        append({ PILL_RIGHT,       g.right      })
      end
    end
  end
  if #out == 0 then return nil end
  return out
end

return M
