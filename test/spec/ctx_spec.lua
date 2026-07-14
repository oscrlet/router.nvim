local ctx_mod = require("router.ctx")

describe("router.ctx", function()
  it("new returns an empty table", function()
    local c = ctx_mod.new()
    assert.same({}, c)
  end)

  it("snapshot is a deep copy", function()
    local c = { search = { dirs = { "/a" } } }
    local s = ctx_mod.snapshot(c)
    c.search.dirs[1] = "/b"
    assert.equals("/a", s.search.dirs[1])
  end)

  it("merge combines tables, override wins", function()
    local merged = ctx_mod.merge({ a = 1, nested = { x = 1, y = 2 } },
                                  { nested = { y = 99, z = 3 } })
    assert.equals(1, merged.a)
    assert.equals(1, merged.nested.x)
    assert.equals(99, merged.nested.y)
    assert.equals(3, merged.nested.z)
  end)

  it("ns creates and returns the namespace table", function()
    local c = {}
    local ns = ctx_mod.ns(c, "search")
    ns.dirs = { "/tmp" }
    assert.same({ "/tmp" }, c.search.dirs)
    -- second call returns the same table
    local ns2 = ctx_mod.ns(c, "search")
    assert.equals(ns, ns2)
  end)

  it("set / get round-trip", function()
    local c = {}
    ctx_mod.set(c, "search", "scope", "cwd")
    assert.equals("cwd", ctx_mod.get(c, "search", "scope"))
  end)

  it("get returns default when missing", function()
    local c = {}
    assert.equals("fallback", ctx_mod.get(c, "search", "scope", "fallback"))
    ctx_mod.set(c, "search", "scope", "cwd")
    assert.equals("fallback", ctx_mod.get(c, "search", "missing", "fallback"))
  end)

  it("get without key returns the whole namespace", function()
    local c = {}
    ctx_mod.set(c, "search", "scope", "cwd")
    assert.same({ scope = "cwd" }, ctx_mod.get(c, "search"))
  end)

  it("clear drops the namespace", function()
    local c = {}
    ctx_mod.set(c, "search", "scope", "cwd")
    ctx_mod.clear(c, "search")
    assert.is_nil(c.search)
  end)
end)
