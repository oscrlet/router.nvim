describe("volt backend source capability", function()
  it("declines ordinary sources so Router dispatches them through pick", function()
    package.loaded["volt-picker"] = { FALLBACK_SOURCES = {} }
    local volt = require("router.backends.volt")

    assert.is_nil(volt.open_source("files"))
  end)

  it("reports handled only after opening a fallback source with Snacks", function()
    local opened
    package.loaded["volt-picker"] = { FALLBACK_SOURCES = { recent = true } }
    _G.Snacks = { picker = function(name) opened = name end }
    local volt = require("router.backends.volt")

    assert.is_true(volt.open_source("recent"))
    assert.equals("recent", opened)
  end)
end)
