-- Root subtree: an empty container. Sub-subtrees with parent='root' append
-- their entry to this node's items at register time.
return {
  parent = nil,
  entry  = nil,
  nodes = {
    root = {
      title = "Router",
      items = {},
      on_confirm = function(item) return item.id end,
    },
  },
}
