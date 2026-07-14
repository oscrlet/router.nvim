local function fresh()
  for k in pairs(package.loaded) do
    if k == "router" or k:sub(1, 7) == "router." then
      package.loaded[k] = nil
    end
  end
  local ext  = require("router.extensions")
  local tree = require("router.tree")
  tree.reset()
  ext.reset()
  return ext, tree
end

describe("router.extensions operation", function()
  it("registers an operation into the registry and returns its id", function()
    local ext = fresh()
    local ran = false
    local id = ext.register({
      id = "git.amend", label = "Amend",
      run = function() ran = true end,
    })
    assert.equals("git.amend", id)
    local entry = ext.get("git.amend")
    assert.equals("operation", entry.kind)
    assert.equals("Amend", entry.label)
    entry.run()
    assert.is_true(ran)
  end)

  it("missing id or label returns nil", function()
    local ext = fresh()
    assert.is_nil(ext.register({ label = "no id", run = function() end }))
    assert.is_nil(ext.register({ id = "no.label", run = function() end }))
  end)

  it("operation missing run returns nil", function()
    local ext = fresh()
    assert.is_nil(ext.register({ id = "x", label = "X", kind = "operation" }))
  end)
end)

describe("router.extensions search + builtin", function()
  it("search+builtin registers a node with snacks_format and builtin defaults",
    function()
      local ext, tree = fresh()
      local id = ext.register({
        id = "todo.list", label = "TODOs", builtin = "grep",
        items = function() return { { file = "a", pos = { 1, 1 }, text = "x" } } end,
      })
      assert.equals("todo.list", id)
      local node = tree.get("todo.list")
      assert.is_table(node)
      assert.equals("grep", node.snacks_format)
      assert.equals("preview", node.preview)
      assert.equals("TODOs", node.title)
      assert.is_function(node.items)
      assert.is_function(node.on_confirm)
    end)

  it("explicit preview/on_select override builtin defaults", function()
    local ext, tree = fresh()
    local myprev = function() return "p" end
    local chosen
    ext.register({
      id = "s2", label = "S2", builtin = "files",
      items = {},
      preview = myprev,
      on_select = function(sel) chosen = sel end,
    })
    local node = tree.get("s2")
    assert.equals(myprev, node.preview)
    node.on_confirm({ marker = 1 })
    assert.same({ marker = 1 }, chosen)
  end)

  it("builtin='files' default on_select edits the item file", function()
    local ext, tree = fresh()
    local edited
    local orig_edit = vim.cmd.edit
    vim.cmd.edit = function(p) edited = p end  -- stub
    ext.register({ id = "f", label = "F", builtin = "files", items = {} })
    local node = tree.get("f")
    node.on_confirm({ file = "x.lua" })
    vim.cmd.edit = orig_edit  -- restore
    assert.matches("x.lua", edited)
  end)

  it("no builtin (item type) requires on_select", function()
    local ext = fresh()
    assert.is_nil(ext.register({ id = "n", label = "N", items = {} }))
  end)

  it("no builtin + on_select registers an item-type node (no snacks_format)",
    function()
      local ext, tree = fresh()
      ext.register({ id = "n2", label = "N2", items = {}, on_select = function() end })
      local node = tree.get("n2")
      assert.is_nil(node.snacks_format)
      assert.is_function(node.on_confirm)
    end)

  it("unknown builtin is rejected", function()
    local ext = fresh()
    assert.is_nil(ext.register({ id = "u", label = "U", builtin = "nope", items = {} }))
  end)

  it("explicit preview=false suppresses the builtin preview", function()
    local ext, tree = fresh()
    ext.register({ id = "pf", label = "PF", builtin = "files", items = {}, preview = false })
    assert.is_false(tree.get("pf").preview)
  end)

  it("builtin without items is rejected", function()
    local ext = fresh()
    assert.is_nil(ext.register({ id = "bi", label = "BI", builtin = "grep" }))
  end)
end)

describe("router.extensions validation", function()
  it("rejects id colliding with an existing built-in node", function()
    local ext, tree = fresh()
    tree.register_node("builtin.x", { title = "B" })
    assert.is_nil(ext.register({
      id = "builtin.x", label = "X", builtin = "files", items = {},
    }))
    assert.equals("B", tree.get("builtin.x").title)
  end)

  it("rejects operation id colliding with a node", function()
    local ext, tree = fresh()
    tree.register_node("op.x", { title = "B" })
    assert.is_nil(ext.register({ id = "op.x", label = "X", run = function() end }))
  end)

  it("ambiguous kind (run + items) is rejected", function()
    local ext = fresh()
    assert.is_nil(ext.register({
      id = "amb", label = "A", run = function() end, items = {},
    }))
  end)
end)

describe("router.extensions palette", function()
  it("palette_items lists palette=true entries and skips palette=false", function()
    local ext = fresh()
    ext.register({ id = "p.on",  label = "On",  run = function() end })
    ext.register({ id = "p.off", label = "Off", run = function() end, palette = false })
    local items = ext.palette_items()
    local byid = {}
    for _, it in ipairs(items) do byid[it.id] = it end
    assert.is_table(byid["p.on"])
    assert.is_nil(byid["p.off"])
    assert.equals("p.on", byid["p.on"].ext_op)
    assert.is_string(byid["p.on"].text)
  end)

  it("search palette item carries target_node", function()
    local ext = fresh()
    ext.register({ id = "s.pal", label = "S", builtin = "files", items = {} })
    local items = ext.palette_items()
    local found
    for _, it in ipairs(items) do if it.id == "s.pal" then found = it end end
    assert.equals("s.pal", found.target_node)
  end)
end)

describe("router.extensions keymap", function()
  local function unmap(lhs)
    pcall(vim.keymap.del, "n", lhs)
  end

  it("operation key binds to a normal-mode mapping", function()
    local ext = fresh()
    unmap("<Plug>(extOpTest)")
    ext.register({
      id = "k.op", label = "KOp", run = function() end,
      key = "<Plug>(extOpTest)",
    })
    local maps = vim.fn.maparg("<Plug>(extOpTest)", "n", false, true)
    assert.is_true(maps and maps.lhs ~= nil)
    unmap("<Plug>(extOpTest)")
  end)

  it("search accepts a list of keys", function()
    local ext = fresh()
    unmap("<Plug>(extA)"); unmap("<Plug>(extB)")
    ext.register({
      id = "k.se", label = "KSe", builtin = "files", items = {},
      key = { "<Plug>(extA)", "<Plug>(extB)" },
    })
    assert.is_true(vim.fn.maparg("<Plug>(extA)", "n", false, true).lhs ~= nil)
    assert.is_true(vim.fn.maparg("<Plug>(extB)", "n", false, true).lhs ~= nil)
    unmap("<Plug>(extA)"); unmap("<Plug>(extB)")
  end)
end)
