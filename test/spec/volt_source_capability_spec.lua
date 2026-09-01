describe("volt backend source capability", function()
  before_each(function()
    package.loaded["router.backends.volt"] = nil
  end)

  after_each(function()
    package.loaded["router.backend"] = nil
    package.loaded["volt-picker.router_adapter"] = nil
    _G.Snacks = nil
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
    local destroyed, events = nil, {}
    package.loaded["volt-picker"] = {
      FALLBACK_SOURCES = { explorer = true },
      destroy = function(session, reason)
        events[#events + 1] = "close-outgoing"
        destroyed = { session = session, reason = reason }
      end,
    }
    _G.Snacks = {
      picker = {
        pick = function(source)
          assert.equals("explorer", source)
          events[#events + 1] = "build-incoming"
          return snack
        end,
      },
    }
    local volt = require("router.backends.volt")

    local opened = volt.pick({
      source = "explorer",
      cwd = "/tmp",
      _router_handoff = function(incoming, outgoing)
        assert.equals(snack, incoming)
        assert.equals(owned, outgoing)
        assert.is_nil(destroyed)
        events[#events + 1] = "promote-incoming"
      end,
    }, owned)

    assert.equals(owned, destroyed.session)
    assert.equals("replaced", destroyed.reason)
    assert.same({ "build-incoming", "promote-incoming", "close-outgoing" }, events)
    assert.equals(snack, opened)
    assert.is_true(volt.is_alive(snack))
    volt.abort(snack)
    assert.is_true(snack.closed)
  end)

  it("keeps a fallback session alive until the replacement Volt view is built", function()
    local events, release = {}, nil
    local fallback = {
      close = function()
        events[#events + 1] = "close-outgoing"
      end,
    }
    local incoming = { id = 8, teardown = function() end }
    package.loaded["volt-picker"] = { FALLBACK_SOURCES = {} }
    package.loaded["router.backend"] = {
      _volt_can_handle = function() return true end,
      _translate = function() return {} end,
    }
    package.loaded["volt-picker.router_adapter"] = {
      _open_from_snacks_opts = function()
        events[#events + 1] = "build-incoming"
        return incoming
      end,
    }
    local volt = require("router.backends.volt")

    local opened = volt.pick({
      source = "files",
      _router_handoff = {
        prepare = function(view, outgoing, finish)
          assert.equals(incoming, view)
          assert.equals(fallback, outgoing)
          assert.same({ "build-incoming" }, events)
          events[#events + 1] = "promote-incoming"
          release = finish
          return false
        end,
        commit = function(view, outgoing)
          assert.equals(incoming, view)
          assert.equals(fallback, outgoing)
          events[#events + 1] = "commit-incoming"
        end,
      },
    }, fallback)

    assert.equals(incoming, opened)
    assert.same({ "build-incoming", "promote-incoming" }, events)
    assert.is_function(release)
    release()
    assert.same({
      "build-incoming", "promote-incoming", "close-outgoing", "commit-incoming",
    }, events)
  end)
end)
