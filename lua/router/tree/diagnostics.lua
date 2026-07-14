return {
  parent = "root",
  entry  = nil,  -- folded into the LSP menu (lsp_diagnostics); off the root menu
  nodes = {
    diagnostics = {
      title  = "Diagnostics",
      source = "diagnostics",
      footer = function() return { require("router.footer").mode("diagnostics") } end,
    },
  },
}
