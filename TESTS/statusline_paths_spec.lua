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
