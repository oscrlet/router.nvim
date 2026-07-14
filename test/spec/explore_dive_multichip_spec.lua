_G.Snacks = _G.Snacks or {}
_G.Snacks.picker = _G.Snacks.picker or setmetatable({}, {
  __index = function(_, _) return function(_) end end,
})
_G.Snacks.picker.pick = _G.Snacks.picker.pick or function(_) end

local function reload()
  for k, _ in pairs(package.loaded) do
    if k == "router" or k:sub(1, 7) == "router." then package.loaded[k] = nil end
  end
  return require("router.explore")
end

describe("router.explore.dive_segments", function()
  it("file under scope: dir is parent, chips are intermediate segments", function()
    local E = reload()
    local r = E.dive_segments({ file = "/scope/a/b/c.lua" }, "/scope")
    assert.equals("/scope/a/b", r.dir)
    assert.same({ "a", "b" }, r.chips)
  end)

  it("dir item: dir is item.dir, chips end at the dir itself", function()
    local E = reload()
    local r = E.dive_segments({ dir = "/scope/a/b" }, "/scope")
    assert.equals("/scope/a/b", r.dir)
    assert.same({ "a", "b" }, r.chips)
  end)

  it("file directly under scope: chips fall back to scope basename", function()
    local E = reload()
    local r = E.dive_segments({ file = "/scope/c.lua" }, "/scope")
    assert.equals("/scope", r.dir)
    assert.same({ "scope" }, r.chips)
  end)

  it("nil item: nil result", function()
    local E = reload()
    assert.is_nil(E.dive_segments(nil, "/scope"))
  end)

  it("item without dir/file: nil result", function()
    local E = reload()
    assert.is_nil(E.dive_segments({ label = "x" }, "/scope"))
  end)
end)

local function fresh()
  for k, _ in pairs(package.loaded) do
    if k == "router" or k:sub(1, 7) == "router." then package.loaded[k] = nil end
  end
  local r = require("router")
  r.setup({ entry_command = "RouterDiveMcSpec", entry_keymap = nil })
  require("router.subtrees").register_all()
  return r
end

describe("dive_segments prefix boundary-aware", function()
  it("'/foo' is NOT a prefix of '/foobar/x'", function()
    local E = (function()
      for k, _ in pairs(package.loaded) do
        if k == "router" or k:sub(1, 7) == "router." then package.loaded[k] = nil end
      end
      return require("router.explore")
    end)()
    local r = E.dive_segments({ file = "/foobar/x/y.lua" }, "/foo")
    -- Since /foo is NOT a prefix of /foobar, the dir should NOT be stripped;
    -- rel falls through to the full dir → chips reflect the actual segments
    -- under root "/" (or the basename fallback). Just assert chips[1] is NOT "ar"
    -- (which would mean we mistakenly stripped /foo+/).
    assert.not_equals("ar", r.chips[1])
  end)
end)

describe("renderer._dive multi-chip v2 (per-segment frames)", function()
  it("deep file: pushes N-1 silent frames + final open with LAST segment label", function()
    local r = fresh()
    r.ctx.nav = { scope = { "/scope" }, mode = "recursive", target = "file" }
    r._internal.stack.push("files_explore", r.ctx, nil, nil)
    local depth_before = r._internal.stack.depth()
    local opened
    local real_open = r.open
    r.open = function(id, c, s, o) opened = { id = id, c = c, o = o } end
    require("router.renderer")._dive({ file = "/scope/a/b/c.lua" }, r)
    r.open = real_open
    -- final open targets flat with final dir; uses breadcrumb_LABEL (overrides
    -- node title) so the breadcrumb shows the segment name in place of the
    -- repeated "Explore (flat)" — chip is NOT used.
    assert.equals("files_explore_flat", opened.id)
    assert.same({ "/scope/a/b" }, opened.c.nav.scope)
    assert.equals("b", opened.o.breadcrumb_label)
    assert.is_nil(opened.o.breadcrumb_chip)
    -- N-1 = 1 intermediate frame was pushed silently (for "a"). Segment name
    -- is stored as label (replaces title), not chip (appends to title).
    assert.equals(depth_before + 1, r._internal.stack.depth())
    local mid = r._internal.stack.top()
    assert.equals("files_explore_flat", mid.id)
    assert.equals("a", mid.label)
    assert.is_nil(mid.chip)
    assert.same({ "/scope/a" }, mid.ctx_snapshot.nav.scope)
  end)

  it("target='dir': dive targets dirs_explore_flat (NOT files_explore_flat)", function()
    local r = fresh()
    r.ctx.nav = { scope = { "/scope" }, mode = "recursive", target = "dir" }
    r._internal.stack.push("dirs_explore", r.ctx, nil, nil)
    local opened
    local real_open = r.open
    r.open = function(id, c, s, o) opened = { id = id, c = c, o = o } end
    require("router.renderer")._dive({ dir = "/scope/a/b" }, r)
    r.open = real_open
    assert.equals("dirs_explore_flat", opened.id)
    assert.same({ "/scope/a/b" }, opened.c.nav.scope)
    -- intermediate frame also targets the dirs twin, also uses label
    local mid = r._internal.stack.top()
    assert.equals("dirs_explore_flat", mid.id)
    assert.equals("a", mid.label)
  end)

  it("single-segment dive: no intermediate frame, only final open", function()
    local r = fresh()
    r.ctx.nav = { scope = { "/scope" }, mode = "recursive", target = "file" }
    r._internal.stack.push("files_explore", r.ctx, nil, nil)
    local depth_before = r._internal.stack.depth()
    local opened
    r.open = function(id, c, s, o) opened = { id = id, c = c, o = o } end
    require("router.renderer")._dive({ file = "/scope/a/c.lua" }, r)
    -- chips = {"a"}, so N-1 = 0 intermediate; depth unchanged
    assert.equals(depth_before, r._internal.stack.depth())
    assert.equals("a", opened.o.breadcrumb_label)
    assert.same({ "/scope/a" }, opened.c.nav.scope)
  end)
end)
