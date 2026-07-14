-- snacks is not required for translate(); crumb_icon uses nr2char only.
local backend = require("router.backend")

describe("router.backend.translate", function()
  it("passes snacks_format through to the volt adapter shape", function()
    local out = backend._translate({
      title = "T",
      items = { { file = "a.lua" } },
      snacks_format = "grep",
    })
    assert.equals("grep", out.snacks_format)
  end)

  it("leaves snacks_format nil when not provided", function()
    local out = backend._translate({ title = "T", items = {} })
    assert.is_nil(out.snacks_format)
  end)
end)
