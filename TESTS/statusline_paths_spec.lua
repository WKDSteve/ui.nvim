--- `ui.statusline.modules.lsp.helpers.paths` and the path formatter: what the
--- statusline shows as the path of a file.

local paths = require("ui.statusline.modules.lsp.helpers.paths")

describe("statusline path of a file next to the base folder", function()
  it("is not shortened when only the name of the folder begins alike", function()
    local home = vim.fs.normalize(vim.uv.os_homedir())
    local beside_home = paths.path_relative("home", home .. "xx/a.lua", true)
    assert.is_nil(beside_home:find("~", 1, true), beside_home)
    assert.is_truthy(beside_home:find("xx/a.lua", 1, true))

    local cwd = vim.fs.normalize(vim.fn.getcwd())
    local beside_cwd = paths.path_relative("cwd", cwd .. "xx/a.lua")
    assert.equals(paths.path_absolute(cwd .. "xx/a.lua"), beside_cwd)

    assert.equals("~/a.lua", paths.path_relative("home", home .. "/a.lua", true))
    assert.equals("sub/a.lua", paths.path_relative("cwd", cwd .. "/sub/a.lua"))
  end)
end)

describe("statusline path relative to the working directory", function()
  it("follows a :cd", function()
    local before = vim.fn.getcwd()
    local dir = vim.fn.tempname()
    vim.fn.mkdir(dir .. "/sub", "p")
    dir = vim.fs.normalize(vim.uv.fs_realpath(dir))
    local file = dir .. "/sub/a.lua"
    vim.fn.writefile({ "x" }, file)
    vim.cmd.cd(vim.fn.fnameescape(dir))
    local outer = paths.path_relative("cwd", file)
    vim.cmd.cd(vim.fn.fnameescape(dir .. "/sub"))
    local inner = paths.path_relative("cwd", file)
    vim.cmd.cd(vim.fn.fnameescape(before))
    assert.equals("sub/a.lua", outer)
    assert.equals("a.lua", inner)
  end)
end)

describe("statusline path below a folder that is entered through a link", function()
  local before, base, link, file
  local home_var = vim.fn.has("win32") == 1 and "USERPROFILE" or "HOME"
  local home

  before_each(function()
    before, home = vim.fn.getcwd(), vim.env[home_var]
    base = vim.fn.tempname()
    -- a junction on Windows (no privilege needed), a symbolic link elsewhere
    link = base .. "-link"
    vim.fn.mkdir(base .. "/Übung", "p")
    assert(vim.uv.fs_symlink(base, link, { junction = true }))
    file = link .. "/Übung/a.lua"
    vim.fn.writefile({ "x" }, file)
  end)

  after_each(function()
    vim.env[home_var] = home
    vim.fn.chdir(before)
    vim.fn.delete(link)
    vim.fn.delete(base, "rf")
  end)

  it("is relative to the working directory", function()
    vim.fn.chdir(link)
    assert.equals("Übung/a.lua", paths.path_relative("cwd", file))
    assert.equals("Übung/a.lua", paths.display_path({ path_mode = "auto" }, file))
  end)

  it("gets the tilde of the home folder", function()
    vim.env[home_var] = link
    assert.equals("~/Übung/a.lua", paths.path_relative("home", file, true))
    -- outside a repository the "repo" path is the one below the home folder
    assert.equals("Übung/a.lua", paths.path_relative("repo", file, true))
  end)
end)

describe("statusline path shortened to a width", function()
  it("keeps the slash behind the tilde", function()
    local format = require("ui.statusline.modules.formatters").ellipsize_path_components
    local path = "~/projects/one/two/three/four/file.lua"
    assert.equals("~/projects/…/four/file.lua", format(path, 26))
    assert.equals("~/…/file.lua", format(path, 13))
    for max = 12, 40 do
      local out = format(path, max)
      assert.is_true(vim.fn.strdisplaywidth(out) <= max, out)
      assert.equals("~/", out:sub(1, 2))
    end
  end)
end)
