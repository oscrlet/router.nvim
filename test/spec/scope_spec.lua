local function reload()
  package.loaded["router.scope"] = nil
  return require("router.scope")
end

describe("router.scope", function()
  it("exposes 5 ordered builtin options with ids", function()
    local Scope = reload()
    local ids = {}
    for _, o in ipairs(Scope.options) do ids[#ids + 1] = o.id end
    assert.same({ "cwd", "buffer_dir", "git_root", "pick_dir", "pick_dirs" }, ids)
  end)

  it("each option has a get(on_done) callback", function()
    local Scope = reload()
    for _, o in ipairs(Scope.options) do
      assert.is_function(o.get)
    end
  end)

  it("get('cwd') delivers the cwd + chip via the callback", function()
    local Scope = reload()
    local cwd_opt
    for _, o in ipairs(Scope.options) do if o.id == "cwd" then cwd_opt = o end end
    local dirs, chip
    cwd_opt.get(function(d, c) dirs = d; chip = c end)
    assert.same({ vim.uv.cwd() }, dirs)
    assert.equals("cwd", chip)
  end)

  it("register() appends to all(); all() = builtins ++ registered", function()
    local Scope = reload()
    local base = #Scope.all()
    Scope.register({ id = "x", label = "X", get = function(cb) cb({ "/x" }, "x") end })
    assert.equals(base + 1, #Scope.all())
    assert.equals("x", Scope.all()[#Scope.all()].id)
  end)
end)
