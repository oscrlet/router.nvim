describe("volt backend source capability", function()
  before_each(function()
    package.loaded["router.backends.volt"] = nil
  end)

  it("keeps source opening on the session-owning pick path", function()
    package.loaded["volt-picker"] = { FALLBACK_SOURCES = {} }
    local volt = require("router.backends.volt")

    assert.is_nil(volt.open_source)
  end)

  it("targets the Router-owned session instead of the picker global", function()
    local owned = { id = 7, teardown = function() end }
    local unrelated = { id = 99 }
    local destroyed, applied
    package.loaded["volt-picker"] = {
      active_view = function() return unrelated end,
      active_view_id = function() return unrelated.id end,
      is_alive = function(session) return session == owned end,
      destroy = function(session, reason)
        destroyed = { session = session, reason = reason }
      end,
      apply = function(id) applied = id end,
    }
    local volt = require("router.backends.volt")

    assert.is_true(volt.is_alive(owned))
    volt.apply_narrow({ subset = {} }, owned)
    volt.abort(owned)

    assert.equals(owned.id, applied)
    assert.equals(owned, destroyed.session)
    assert.equals("abort", destroyed.reason)
  end)

  it("hands a Volt session to a fallback source explicitly", function()
    local owned = { id = 7, teardown = function() end }
    local snack = { closed = false, close = function(self) self.closed = true end }
    local destroyed
    package.loaded["volt-picker"] = {
      FALLBACK_SOURCES = { explorer = true },
      destroy = function(session, reason)
        destroyed = { session = session, reason = reason }
      end,
    }
    _G.Snacks = {
      picker = {
        pick = function(source)
          assert.equals("explorer", source)
          return snack
        end,
      },
    }
    local volt = require("router.backends.volt")

    local opened = volt.pick({ source = "explorer", cwd = "/tmp" }, owned)

    assert.equals(owned, destroyed.session)
    assert.equals("replaced", destroyed.reason)
    assert.equals(snack, opened)
    assert.is_true(volt.is_alive(snack))
    volt.abort(snack)
    assert.is_true(snack.closed)
  end)
end)
