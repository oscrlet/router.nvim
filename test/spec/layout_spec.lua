local layout = require("router.layout")

describe("router.layout", function()
  it("preset is a 3-card block: input on top, list+preview below, "
     .. "no outer wrapping border", function()
    local p = layout.preset
    assert.is_table(p)
    assert.is_table(p.layout)
    assert.equals("vertical", p.layout.box)
    assert.equals("none", p.layout.border, "outer ring must be borderless")
    -- First child: prompt card with single border.
    local first = p.layout[1]
    assert.equals("input", first.win)
    assert.equals("single", first.border)
    -- Second child: horizontal split list + preview, both single border.
    local row = p.layout[2]
    assert.equals("horizontal", row.box)
    assert.equals("list", row[1].win)
    assert.equals("single", row[1].border)
    assert.equals("preview", row[2].win)
    assert.equals("single", row[2].border)
  end)

  it("snacks_opts wires the preset under the router_block name", function()
    local opts = layout.snacks_opts()
    assert.equals("router_block", opts.layout.preset)
    assert.is_table(opts.layouts.router_block)
    assert.equals(layout.preset, opts.layouts.router_block)
  end)

  it("install injects into snacks layouts module when available",
    function()
      package.loaded["snacks.picker.config.layouts"] = { default = {} }
      layout.install()
      assert.equals(layout.preset,
        package.loaded["snacks.picker.config.layouts"].router_block)
      package.loaded["snacks.picker.config.layouts"] = nil
    end)

  it("router.theme.layout still works as a back-compat re-export",
    function()
      package.loaded["router.theme.layout"] = nil
      local compat = require("router.theme.layout")
      assert.equals(layout, compat,
        "router.theme.layout must alias router.layout")
      assert.equals(layout.preset, compat.preset)
    end)

  it("pin returns false when snacks is not loaded yet", function()
    local snacks_was = package.loaded.snacks
    package.loaded.snacks = nil
    local before = _G.Snacks
    _G.Snacks = nil
    local ok = layout.pin()
    assert.is_false(ok)
    _G.Snacks = before
    package.loaded.snacks = snacks_was
  end)
end)
