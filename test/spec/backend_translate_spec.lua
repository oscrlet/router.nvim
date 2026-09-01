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

  it("projects the Router drawer form to the backend protocol", function()
    local out = backend._translate({
      title = "Tools",
      items = {},
      presentation = {
        form = "drawer",
        preview = { available = false, visible = false },
        allocation = "list",
        list_render = "normal",
        focus = "list",
      },
    })
    assert.equals("drawer", out.presentation.form)
    assert.equals("drawer", out.snapshot.presentation.form)
  end)

  it("uses an explicit picker cwd as the search source root", function()
    local out = backend._translate({
      title = "Find Files",
      source = "files",
      cwd = "/repo/lua/actions",
    })
    assert.equals("/repo/lua/actions", out.source_root)
    assert.equals("/repo/lua/actions", out.status.right.label)
  end)

  it("anchors relative dirs and cwd to the semantic search cwd", function()
    local from_dirs = backend._translate({
      title = "Find Files",
      source = "files",
      cwd = "/repo",
      dirs = { "lua/actions" },
    })
    assert.equals("/repo/lua/actions", from_dirs.source_root)
    assert.equals("/repo/lua/actions", from_dirs.status.right.label)

    local process_cwd = vim.fn.getcwd()
    local from_cwd = backend._translate({
      title = "Find Files",
      source = "files",
      cwd = "lua/router",
    })
    assert.equals(vim.fs.normalize(process_cwd .. "/lua/router"),
      from_cwd.source_root)
  end)

  it("adapts exact Router files to Volt grep path arguments", function()
    local files = {
      "/repo/lua/router/init.lua",
      "/repo/tests/router_spec.lua",
    }
    local out = backend._translate({
      title = "Search: grep",
      source = "grep",
      cwd = "/repo",
      files = files,
    })
    assert.same(files, out.files)
    assert.same(files, out.dirs)
    assert.equals("/repo", out.source_root)
  end)

  it("promotes git-files searches to their repository root", function()
    local repo = vim.fn.tempname()
    vim.fn.mkdir(repo .. "/.git", "p")
    vim.fn.mkdir(repo .. "/lua/actions", "p")
    local out = backend._translate({
      title = "Git Files",
      source = "git_files",
      cwd = repo .. "/lua/actions",
    })
    assert.equals(repo, out.source_root)
    assert.equals(repo, out.status.right.label)
    vim.fn.delete(repo, "rf")
  end)
end)
