describe("volt backend source capability", function()
  before_each(function()
    for name in pairs(package.loaded) do
      if name == "router" or name:sub(1, 7) == "router." then
        package.loaded[name] = nil
      end
    end
    package.loaded["router.backends.volt"] = nil
  end)

  after_each(function()
    package.loaded["router.backend"] = nil
    package.loaded["volt-picker.router_adapter"] = nil
    package.loaded["volt-picker"] = nil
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

  it("success orders semantic commit before frontend-authorized retirement", function()
    local events, edge = {}, nil
    local outgoing = { id = 7, teardown = function() end }
    local incoming = { closed = false, close = function(self)
      self.closed = true
      events[#events + 1] = "close-outgoing"
    end }
    package.loaded["volt-picker"] = {
      FALLBACK_SOURCES = { explorer = true },
      destroy = function(view, reason)
        assert.equals(outgoing, view)
        assert.equals("replaced", reason)
        events[#events + 1] = "close-outgoing"
      end,
    }
    package.loaded["volt-picker.router_adapter"] = {
      _open_from_snacks_opts = function()
        events[#events + 1] = "build-volt"
        return outgoing
      end,
    }
    _G.Snacks = { picker = { pick = function()
      events[#events + 1] = "build-native"
      return incoming
    end } }

    local router = require("router")
    router.setup({
      backend = "volt", entry_command = "", entry_keymap = "",
      explore_command = "", theme = { preset = "classic" },
    })
    router.register_node("test.surface.volt", {
      title = "Volt", source = "files",
    })
    router.register_node("test.surface.native", {
      title = "Native", source = "explorer",
    })
    router.set_surface_coordinator({
      begin = function(next_edge)
        edge = next_edge
        assert.equals(outgoing, router.active_session())
        assert.is_number(edge.id)
        assert.equals("volt", edge.backend)
        assert.equals("volt_to_native", edge.direction)
        assert.equals(incoming, edge.incoming)
        assert.equals(outgoing, edge.outgoing)
        assert.has_error(function() edge.direction = "changed" end,
          "surface edge identity is immutable")
        events[#events + 1] = "begin"
      end,
      semantic_commit = function(committed)
        assert.equals(edge, committed)
        assert.equals(incoming, router.active_session())
        events[#events + 1] = "semantic-commit"
      end,
      outgoing_retired = function(retired)
        assert.equals(edge, retired)
        events[#events + 1] = "outgoing-retired"
      end,
    })

    router.open("test.surface.volt")
    router.open("test.surface.native")

    assert.equals(outgoing, router.active_session())
    assert.same({ "build-volt", "build-native", "begin" }, events)
    assert.is_function(edge.target_ready)
    assert.is_true(edge.target_ready())
    assert.equals(incoming, router.active_session())
    assert.same({
      "build-volt", "build-native", "begin", "semantic-commit",
    }, events)
    assert.is_false(edge.target_ready())
    assert.equals(incoming, router.active_session())
    assert.same({
      "build-volt", "build-native", "begin", "semantic-commit",
    }, events)
    events[#events + 1] = "frontend-authorized"
    assert.is_true(edge.retire_outgoing())
    assert.is_false(edge.target_ready())
    assert.is_false(edge.retire_outgoing())
    assert.is_false(edge.rollback_incoming("after-frontend-commit"))
    assert.same({
      "build-volt", "build-native", "begin", "semantic-commit",
      "frontend-authorized", "close-outgoing", "outgoing-retired",
    }, events)
  end)

  it("supersession invalidates a generation and ignores its stale callbacks", function()
    local outgoing = { id = 7, teardown = function() end }
    local incoming = {
      { closed = false, close = function(self) self.closed = true end },
      { closed = false, close = function(self) self.closed = true end },
    }
    local built, edges, committed, retired, closes = 0, {}, {}, {}, 0
    package.loaded["volt-picker"] = {
      FALLBACK_SOURCES = { explorer = true },
      destroy = function(view, reason)
        assert.equals(outgoing, view)
        assert.equals("replaced", reason)
        closes = closes + 1
      end,
    }
    package.loaded["volt-picker.router_adapter"] = {
      _open_from_snacks_opts = function() return outgoing end,
    }
    _G.Snacks = { picker = { pick = function()
      built = built + 1
      return incoming[built]
    end } }

    local router = require("router")
    router.setup({
      backend = "volt", entry_command = "", entry_keymap = "",
      explore_command = "", theme = { preset = "classic" },
    })
    router.register_node("test.stale.volt", { title = "Volt", source = "files" })
    router.register_node("test.stale.first", {
      title = "First native", source = "explorer",
    })
    router.register_node("test.stale.latest", {
      title = "Latest native", source = "explorer",
    })
    router.set_surface_coordinator({
      begin = function(edge)
        edges[#edges + 1] = edge
        if #edges == 1 then
          router.open("test.stale.latest")
        else
          assert.is_true(edge.target_ready())
        end
      end,
      semantic_commit = function(edge)
        committed[#committed + 1] = edge
      end,
      outgoing_retired = function(edge)
        retired[#retired + 1] = edge
      end,
    })

    router.open("test.stale.volt")
    router.open("test.stale.first")

    assert.equals(incoming[2], router.active_session())
    assert.same({ edges[2] }, committed)
    assert.is_false(edges[1].retire_outgoing())
    assert.is_false(edges[1].rollback_incoming("stale"))
    assert.is_false(edges[1].target_ready())
    assert.is_true(incoming[1].closed)
    assert.equals(0, closes)
    assert.is_true(edges[2].retire_outgoing())
    assert.equals(1, closes)
    assert.same({ edges[2] }, retired)
  end)

  it("keeps the public handoff synchronous without a coordinator", function()
    local events = {}
    local outgoing = { id = 7, teardown = function() end }
    local incoming = { close = function() end }
    package.loaded["volt-picker"] = {
      FALLBACK_SOURCES = { explorer = true },
      destroy = function(view, reason)
        assert.equals(outgoing, view)
        assert.equals("replaced", reason)
        events[#events + 1] = "close-outgoing"
      end,
    }
    package.loaded["volt-picker.router_adapter"] = {
      _open_from_snacks_opts = function()
        events[#events + 1] = "build-volt"
        return outgoing
      end,
    }
    _G.Snacks = { picker = { pick = function()
      events[#events + 1] = "build-native"
      return incoming
    end } }

    local router = require("router")
    router.setup({
      backend = "volt", entry_command = "", entry_keymap = "",
      explore_command = "", theme = { preset = "classic" },
    })
    router.register_node("test.legacy.volt", { title = "Volt", source = "files" })
    router.register_node("test.legacy.native", {
      title = "Native", source = "explorer",
    })

    router.open("test.legacy.volt")
    router.open("test.legacy.native")

    assert.equals(incoming, router.active_session())
    assert.same({ "build-volt", "build-native", "close-outgoing" }, events)
  end)

  it("rollback invalidates and disposes the current incoming exactly once", function()
    local events, edge = {}, nil
    local disposals = 0
    local outgoing = { id = 7, teardown = function() end }
    local incoming = { closed = false, close = function(self, reason)
      assert.is_false(self.closed)
      self.closed = true
      disposals = disposals + 1
      events[#events + 1] = "dispose-incoming:" .. reason
    end }
    package.loaded["volt-picker"] = {
      FALLBACK_SOURCES = { explorer = true },
      destroy = function()
        events[#events + 1] = "retire-outgoing"
      end,
    }
    package.loaded["volt-picker.router_adapter"] = {
      _open_from_snacks_opts = function() return outgoing end,
    }
    _G.Snacks = { picker = { pick = function() return incoming end } }

    local router = require("router")
    router.setup({
      backend = "volt", entry_command = "", entry_keymap = "",
      explore_command = "", theme = { preset = "classic" },
    })
    router.register_node("test.rollback.volt", {
      title = "Volt", source = "files",
    })
    router.register_node("test.rollback.native", {
      title = "Native", source = "explorer",
    })
    local semantic_commits = 0
    router.set_surface_coordinator({
      begin = function(next_edge)
        edge = next_edge
      end,
      semantic_commit = function()
        semantic_commits = semantic_commits + 1
      end,
      outgoing_retired = function()
        events[#events + 1] = "outgoing-retired"
      end,
      incoming_rolled_back = function(rolled_back, reason)
        assert.equals(edge, rolled_back)
        assert.equals(edge.id, rolled_back.id)
        assert.equals("readiness-timeout", reason)
        assert.equals(outgoing, router.active_session())
        assert.is_true(incoming.closed)
        events[#events + 1] = "incoming-rolled-back:" .. reason
      end,
    })

    router.open("test.rollback.volt")
    router.open("test.rollback.native")

    assert.equals(outgoing, router.active_session())
    assert.equals(0, semantic_commits)
    assert.is_true(edge.rollback_incoming("readiness-timeout"))
    assert.is_false(edge.rollback_incoming("duplicate"))
    assert.equals(1, disposals)
    assert.is_false(edge.retire_outgoing())
    assert.is_false(edge.rollback_incoming("late"))
    assert.is_false(edge.target_ready())
    assert.same({
      "dispose-incoming:readiness-timeout",
      "incoming-rolled-back:readiness-timeout",
    }, events)
  end)

  it("rollback restores outgoing when it follows semantic commit", function()
    local events, edge = {}, nil
    local outgoing = { id = 7, teardown = function() end }
    local incoming = { closed = false, close = function(self, reason)
      self.closed = true
      events[#events + 1] = "dispose-incoming:" .. reason
    end }
    package.loaded["volt-picker"] = {
      FALLBACK_SOURCES = { explorer = true },
      destroy = function()
        events[#events + 1] = "retire-outgoing"
      end,
    }
    package.loaded["volt-picker.router_adapter"] = {
      _open_from_snacks_opts = function() return outgoing end,
    }
    _G.Snacks = { picker = { pick = function() return incoming end } }

    local router = require("router")
    router.setup({
      backend = "volt", entry_command = "", entry_keymap = "",
      explore_command = "", theme = { preset = "classic" },
    })
    router.register_node("test.semantic-rollback.volt", {
      title = "Volt", source = "files",
    })
    router.register_node("test.semantic-rollback.native", {
      title = "Native", source = "explorer",
    })
    router.set_surface_coordinator({
      begin = function(next_edge) edge = next_edge end,
      semantic_commit = function(committed)
        assert.equals(edge, committed)
        events[#events + 1] = "semantic-commit"
      end,
      outgoing_retired = function()
        events[#events + 1] = "outgoing-retired"
      end,
      incoming_rolled_back = function(rolled_back, reason)
        assert.equals(edge, rolled_back)
        assert.equals("frontend-rejected", reason)
        assert.equals(outgoing, router.active_session())
        assert.is_true(incoming.closed)
        events[#events + 1] = "incoming-rolled-back:" .. reason
      end,
    })

    router.open("test.semantic-rollback.volt")
    router.open("test.semantic-rollback.native")
    assert.equals(outgoing, router.active_session())
    assert.is_true(edge.target_ready())
    assert.equals(incoming, router.active_session())

    assert.is_true(edge.rollback_incoming("frontend-rejected"))
    assert.equals(outgoing, router.active_session())
    assert.is_false(edge.rollback_incoming("duplicate"))
    assert.is_false(edge.retire_outgoing())
    assert.same({
      "semantic-commit", "dispose-incoming:frontend-rejected",
      "incoming-rolled-back:frontend-rejected",
    }, events)
  end)

  it("terminal drains only the latest superseding target and admits the next generation", function()
    local events, edges, native_builds = {}, {}, {}
    local outgoing = { id = 7, teardown = function() end }
    local native = {}
    for _, source in ipairs({ "native_a", "native_b", "native_c", "native_d" }) do
      native[source] = {
        source = source,
        closed = false,
        close = function(self, reason)
          assert.is_false(self.closed)
          self.closed = true
          events[#events + 1] = "dispose:" .. source .. ":" .. reason
        end,
      }
    end
    package.loaded["volt-picker"] = {
      FALLBACK_SOURCES = {
        native_a = true,
        native_b = true,
        native_c = true,
        native_d = true,
      },
      destroy = function(view, reason)
        assert.equals("replaced", reason)
        events[#events + 1] = "retire:" .. tostring(view.source or view.id)
      end,
    }
    package.loaded["volt-picker.router_adapter"] = {
      _open_from_snacks_opts = function() return outgoing end,
    }
    _G.Snacks = { picker = { pick = function(source)
      native_builds[#native_builds + 1] = source
      events[#events + 1] = "build:" .. source
      return native[source]
    end } }

    local router = require("router")
    router.setup({
      backend = "volt", entry_command = "", entry_keymap = "",
      explore_command = "", theme = { preset = "classic" },
    })
    router.register_node("test.flight.volt", {
      title = "Volt", source = "files",
    })
    for _, suffix in ipairs({ "a", "b", "c", "d" }) do
      router.register_node("test.flight." .. suffix, {
        title = "Native " .. suffix,
        source = "native_" .. suffix,
      })
    end
    router.set_surface_coordinator({
      begin = function(edge)
        edges[#edges + 1] = edge
        events[#events + 1] = "begin:" .. edge.incoming.source
        if edge.incoming ~= native.native_a then
          assert.is_true(edge.target_ready())
        end
      end,
      semantic_commit = function(edge)
        events[#events + 1] = "commit:" .. edge.incoming.source
        if edge.incoming ~= native.native_a then
          assert.is_true(edge.retire_outgoing())
        end
      end,
      outgoing_retired = function(edge)
        events[#events + 1] = "stable:" .. edge.incoming.source
      end,
      incoming_rolled_back = function(edge, reason)
        assert.equals(edges[1], edge)
        assert.equals("superseded", reason)
        events[#events + 1] = "rollback-event:start"
        router.open("test.flight.c")
        events[#events + 1] = "rollback-event:end"
      end,
    })

    router.open("test.flight.volt")
    router.open("test.flight.a")
    router.open("test.flight.a")
    router.open("test.flight.b")

    assert.same({ "native_a", "native_c" }, native_builds)
    assert.equals(native.native_c, router.active_session())
    assert.equals(2, #edges)
    assert.is_false(edges[1].rollback_incoming("stale"))
    assert.is_false(edges[1].retire_outgoing())
    assert.same({
      "build:native_a", "begin:native_a", "dispose:native_a:superseded",
      "rollback-event:start",
      "rollback-event:end", "build:native_c", "begin:native_c",
      "commit:native_c", "retire:7", "stable:native_c",
    }, events)

    router.open("test.flight.d")

    assert.same({ "native_a", "native_c", "native_d" }, native_builds)
    assert.equals(native.native_d, router.active_session())
    assert.equals(3, #edges)
    assert.is_false(edges[2].retire_outgoing())
    assert.is_false(edges[2].rollback_incoming("stale-after-terminal"))
    assert.same({
      "build:native_a", "begin:native_a", "dispose:native_a:superseded",
      "rollback-event:start",
      "rollback-event:end", "build:native_c", "begin:native_c",
      "commit:native_c", "retire:7", "stable:native_c",
      "build:native_d", "begin:native_d", "commit:native_d",
      "dispose:native_c:replaced", "stable:native_d",
    }, events)
  end)
end)
