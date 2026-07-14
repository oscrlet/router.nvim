-- Grep: a single root entry that groups the two grep flavours, instead of
-- "Live grep" sitting directly on root as a leaf (which read like a result,
-- not an entry). The leaves themselves are reused as-is from other subtrees:
--   live  → search_grep        (live grep, cwd scope; search.lua)
--   word  → utility_grep_word  (grep the cword under cursor; utility.lua)
-- Keeping the routing here (rather than moving the nodes) leaves every keymap
-- that opens search_grep / utility_grep_word untouched.
return {
  parent = "root",
  entry  = { id = "grep", label = "Grep" },
  nodes  = {
    grep = {
      title = "Grep",
      items = {
        { id = "live", label = "Live grep",              target_node = "search_grep" },
        { id = "word", label = "Grep word under cursor", target_node = "utility_grep_word" },
      },
      on_confirm = function(item)
        if item.id == "live" then return "search_grep" end
        if item.id == "word" then return "utility_grep_word" end
        return nil
      end,
    },
  },
}
