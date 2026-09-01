-- router.tree.source_menu: builds a menu subtree from a single declarative
-- item list. Source items become auto-generated leaf nodes (`<prefix><id>`)
-- that reuse the snacks builtin source; run items execute a function on
-- confirm with no leaf. Keeps the router wrapper (breadcrumb/back/footer).

local source_menu = require("router.tree.source_menu")

describe("router.tree.source_menu.build", function()
  local function sample(extra)
    return source_menu.build({
      id     = "demo",
      label  = "Demo",
      footer = function() return { "default" } end,
      leaf_presentation = { list_density = "compact" },
      items  = {
        { id = "a", label = "Alpha", source = "files" },
        { id = "b", label = "Beta",  source = "grep", footer = function() return { "own" } end },
        { id = "act", label = "Act", run = function() _G._sm_ran = true end },
      },
      nodes  = extra,
    })
  end

  it("returns a root subtree with the big entry", function()
    local st = sample()
    assert.equals("root", st.parent)
    assert.same({ id = "demo", label = "Demo" }, st.entry)
    assert.is_table(st.nodes.demo)
    assert.equals("Demo", st.nodes.demo.title)
    assert.equals("demo_", st.nodes.demo.child_prefix)
    assert.equals(3, #st.nodes.demo.items)        -- a, b, act
  end)

  it("auto-generates a leaf per source item, reusing the snacks source", function()
    local n = sample().nodes
    assert.equals("files", n.demo_a.source)
    assert.equals("grep",  n.demo_b.source)
    assert.equals("Demo: a", n.demo_a.title)
    assert.is_nil(n.demo_act, "run items must NOT get a leaf node")
    assert.same({ list_density = "compact" }, n.demo_a.presentation)
    assert.is_nil(n.demo.presentation,
      "the source menu must keep the default comfortable Router body")
  end)

  it("routes source items to their leaf, run items execute and stay", function()
    local menu = sample().nodes.demo
    assert.equals("demo_a", menu.on_confirm({ id = "a" }))
    assert.equals("demo_b", menu.on_confirm({ id = "b" }))
    _G._sm_ran = false
    assert.is_nil(menu.on_confirm({ id = "act" }))  -- no nav
    vim.wait(50, function() return _G._sm_ran end)
    assert.is_true(_G._sm_ran, "run item's function fired (scheduled)")
    assert.is_nil(menu.on_confirm({ id = "missing" }))
  end)

  it("per-item footer overrides the default footer", function()
    local n = sample().nodes
    assert.same({ "default" }, n.demo_a.footer())
    assert.same({ "own" },     n.demo_b.footer())
  end)

  it("passes per-item actions onto the leaf (reuse source, add decoration)", function()
    local acts = { { key = "<C-y>", desc = "Yank", run = function() end } }
    local st = source_menu.build({
      id = "demo", label = "Demo",
      items = { { id = "a", label = "Alpha", source = "files", actions = acts } },
    })
    assert.equals(acts, st.nodes.demo_a.actions)
    -- leaf carries NO custom preview/items: content + preview come from the source
    assert.equals("files", st.nodes.demo_a.source)
    assert.is_nil(st.nodes.demo_a.preview)
    assert.is_nil(st.nodes.demo_a.items)
  end)

  it("merges extra hand-written nodes", function()
    local custom = { title = "Custom", items = function() return {} end }
    local n = sample({ demo_custom = custom }).nodes
    assert.equals(custom, n.demo_custom)
  end)
end)
