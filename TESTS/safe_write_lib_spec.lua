-- See TESTS/config_spec.lua for what these suppressions cover and why.
---@diagnostic disable: need-check-nil, undefined-field, discard-returns

--- `ui.util.safe_write` hands the write to lib.nvim, and still keeps the file
--- whole with a lib.nvim that only knows the rename.

local safe_write = require("ui.util.safe_write")

local uv = vim.uv or vim.loop
local ATOMIC, IN_PLACE = "lib.nvim.fs.write.atomic", "lib.nvim.fs.write.in_place"

describe("ui.util.safe_write and lib.nvim", function()
  local dir, path, modules

  ---@param name string
  ---@param value any # nil: the module is not there
  local function module(name, value)
    modules[name] = { package.loaded[name], package.preload[name] }
    package.loaded[name] = value
    package.preload[name] = value == nil and function()
      error("not installed")
    end or nil
  end

  before_each(function()
    modules = {}
    dir = vim.fn.tempname()
    vim.fn.mkdir(dir, "p")
    path = dir .. "/file.json"
    vim.fn.writefile({ "old" }, path)
  end)

  after_each(function()
    for name, was in pairs(modules) do
      package.loaded[name], package.preload[name] = was[1], was[2]
    end
    vim.fn.delete(dir, "rf")
  end)

  it("hands every file over to a lib.nvim that can write in place", function()
    local calls = {}
    module(IN_PLACE, function() end)
    module(ATOMIC, function(...)
      calls[#calls + 1] = { ... }
      return false, "the reason of lib.nvim"
    end)
    uv.fs_link(path, dir .. "/second.json")
    local ok, err = safe_write(path, "new\n")
    assert.is_false(ok)
    assert.equals("the reason of lib.nvim", err)
    assert.same({ { path, "new\n" } }, calls)
    assert.same({ "old" }, vim.fn.readfile(path))
  end)

  it("keeps the hard links with a lib.nvim that only renames", function()
    module(IN_PLACE, nil)
    module(ATOMIC, function(target, text)
      vim.fn.writefile(vim.split(text, "\n"), target .. ".tmp", "b")
      return uv.fs_rename(target .. ".tmp", target) and true or false
    end)
    assert.is_true((safe_write(path, "new\n")))
    assert.same({ "new" }, vim.fn.readfile(path))
    local other = dir .. "/second.json"
    if not uv.fs_link(path, other) then
      print("n/a  this file system has no hard links")
      return
    end
    assert.is_true((safe_write(path, "newer\n")))
    assert.same({ "newer" }, vim.fn.readfile(other))
  end)
end)
