local source_menu = require("router.tree.source_menu")

local function git_footer()
  local F = require("router.footer")
  local chips = {}
  local b = F.branch(); if b then chips[#chips + 1] = b end
  local r = F.repo();   if r then chips[#chips + 1] = r end
  return chips
end

-- Each item is a snacks git source reused directly as a router leaf (the
-- single source of truth — no parallel source_for map / generation loop).
return source_menu.build({
  id     = "git",
  label  = "Git",
  footer = git_footer,
  leaf_presentation = { list_density = "compact" },
  items  = {
    { id = "status",   label = "Status (changed files)", source = "git_status" },
    { id = "log",      label = "Log (commits)",          source = "git_log" },
    { id = "branches", label = "Branches",               source = "git_branches" },
    { id = "stash",    label = "Stash",                  source = "git_stash" },
    { id = "bcommits", label = "Buffer commits",         source = "git_log_file" },
    { id = "diff",     label = "Diff (working tree)",    source = "git_diff" },
  },
})
