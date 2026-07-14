return {
  parent = "root",
  entry  = nil,  -- folded into the Files menu (files_buffers); off the root menu
  nodes = {
    buffers = {
      title  = "Buffers",
      source = "buffers",
      footer = function() return { require("router.footer").mode("buffers") } end,
    },
  },
}
