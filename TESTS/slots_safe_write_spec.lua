-- See TESTS/config_spec.lua for what these suppressions cover and why.
---@diagnostic disable: need-check-nil, undefined-field, discard-returns

--- `ui.util.safe_write`, on its own and under the data file of `ui.slots`:
--- whatever step fails, the old content is there afterwards.

local config = require("ui.slots.config")
local safe_write = require("ui.util.safe_write")
local store = require("ui.slots.store")

local uv = vim.uv or vim.loop

describe("ui.util.safe_write", function()
  local dir, path, originals

  ---@param file string
  ---@return string|nil
  local function bytes(file)
    local fd = io.open(file, "rb")
    if not fd then
      return nil
    end
    local text = fd:read("*a")
    fd:close()
    return text
  end

  ---@param file string
  ---@param text string
  local function put(file, text)
    local fd = assert(io.open(file, "wb"))
    fd:write(text)
    fd:close()
  end

  --- Replace a libuv function for the rest of the case.
  ---@param name string
  ---@param fn function
  local function stub(name, fn)
    originals[name] = originals[name] or uv[name]
    uv[name] = fn
  end

  local function no_rename()
    stub("fs_rename", function()
      return nil, "EXDEV: refused", "EXDEV"
    end)
  end

  --- A disk that takes three bytes of the text `bad`, and everything else.
  ---@param bad string
  local function full_disk(bad)
    local write = uv.fs_write
    stub("fs_write", function(fd, text, at)
      if text == bad then
        write(fd, text:sub(1, 3), at)
        return nil, "ENOSPC: no space left on device", "ENOSPC"
      end
      return write(fd, text, at)
    end)
  end

  ---@return integer
  local function entries()
    local n = 0
    for _ in vim.fs.dir(dir) do
      n = n + 1
    end
    return n
  end

  before_each(function()
    originals = {}
    dir = vim.fn.tempname()
    vim.fn.mkdir(dir, "p")
    path = dir .. "/file.json"
    put(path, "the old content\n")
  end)

  after_each(function()
    for name, fn in pairs(originals) do
      uv[name] = fn
    end
    vim.fn.setfperm(path, "rw-r--r--")
    vim.fn.delete(dir, "rf")
  end)

  it("replaces the content byte for byte and leaves nothing beside it", function()
    assert.is_true((safe_write(path, "new\n")))
    assert.equals("new\n", bytes(path))
    assert.is_true((safe_write(dir .. "/other.json", "x")))
    assert.equals("x", bytes(dir .. "/other.json"))
    assert.equals(2, entries())
  end)

  it("keeps the old content when the disk is full", function()
    full_disk("new\n")
    local ok, err = safe_write(path, "new\n")
    assert.is_false(ok)
    assert.is_truthy(err:find("ENOSPC", 1, true))
    assert.equals("the old content\n", bytes(path))
    assert.equals(1, entries())
  end)

  it("writes in place when the rename is refused", function()
    no_rename()
    assert.is_true((safe_write(path, "new\n")))
    assert.equals("new\n", bytes(path))
    assert.equals(1, entries())
  end)

  --- A disk that takes the temp file and is full when the text goes in place.
  ---@return fun(): integer calls
  local function full_in_place()
    local write, calls = uv.fs_write, 0
    stub("fs_write", function(fd, text, at)
      if text == "new\n" then
        calls = calls + 1
        if calls == 2 then
          write(fd, "ne", at)
          return nil, "ENOSPC: no space left on device", "ENOSPC"
        end
      end
      return write(fd, text, at)
    end)
    return function()
      return calls
    end
  end

  it("puts the old content back when writing in place fails", function()
    no_rename()
    local calls = full_in_place()
    local ok, err = safe_write(path, "new\n")
    assert.is_false(ok)
    assert.is_truthy(err:find("ENOSPC", 1, true))
    assert.equals(2, calls())
    assert.equals("the old content\n", bytes(path))
  end)

  it("leaves no part of a new file behind", function()
    no_rename()
    local calls = full_in_place()
    vim.fn.delete(path)
    assert.is_false((safe_write(path, "new\n")))
    assert.equals(2, calls())
    assert.is_nil(uv.fs_lstat(path))
    assert.equals(0, entries())
  end)

  it("keeps every name of a file with hard links", function()
    local other = dir .. "/second.json"
    if not uv.fs_link(path, other) then
      print("n/a  this file system has no hard links")
      return
    end
    assert.is_true((safe_write(path, "new\n")))
    assert.equals("new\n", bytes(other))
    assert.equals(2, uv.fs_stat(path).nlink)
  end)

  it("keeps a link a link, also one whose file does not exist yet", function()
    local link, dangling = dir .. "/link.json", dir .. "/dangling.json"
    if not uv.fs_symlink(path, link) then
      print("n/a  no right to make links here")
      return
    end
    assert.is_true((safe_write(link, "new\n")))
    assert.equals("link", uv.fs_lstat(link).type)
    assert.equals("new\n", bytes(path))
    uv.fs_symlink(dir .. "/later.json", dangling)
    assert.is_true((safe_write(dangling, "late\n")))
    assert.equals("link", uv.fs_lstat(dangling).type)
    assert.equals("late\n", bytes(dir .. "/later.json"))
  end)

  it("leaves a write-protected file alone", function()
    vim.fn.setfperm(path, "r--r--r--")
    if uv.fs_access(path, "W") then
      print("n/a  this user may write protected files")
      return
    end
    local ok, err = safe_write(path, "new\n")
    assert.is_false(ok)
    assert.is_truthy(err:find("write-protected", 1, true))
    assert.equals("the old content\n", bytes(path))
  end)

  it("works without lib.nvim", function()
    local name = "lib.nvim.fs.write.atomic"
    local loaded, preload = package.loaded[name], package.preload[name]
    package.loaded[name] = nil
    package.preload[name] = function()
      error("not installed")
    end
    local ok = safe_write(path, "new\n")
    package.loaded[name], package.preload[name] = loaded, preload
    assert.is_true(ok)
    assert.equals("new\n", bytes(path))
  end)

  describe("under the slots", function()
    local original_notify

    before_each(function()
      original_notify = vim.notify
      vim.notify = function() end
      store.reset()
      config.setup({ data_dir = dir, scope = "global", save_delay_ms = 60000 })
      store.reload()
      store.add({ kind = "file", path = "one" })
      assert.is_true(store.flush())
    end)

    after_each(function()
      vim.wait(20)
      store.reset()
      config.reset()
      vim.notify = original_notify
    end)

    it("saves them when the rename is refused", function()
      no_rename()
      store.add({ kind = "file", path = "two" })
      assert.is_true((store.flush()))
      assert.is_truthy(bytes(store.path()):find('"two"', 1, true))
    end)

    it("does not take the other names of the data file from it", function()
      local other = dir .. "/second.json"
      if not uv.fs_link(store.path(), other) then
        print("n/a  this file system has no hard links")
        return
      end
      store.add({ kind = "file", path = "two" })
      assert.is_true((store.flush()))
      assert.is_truthy(bytes(other):find('"two"', 1, true))
    end)

    it("keeps the old file and the unsaved slot when the disk is full", function()
      local before = bytes(store.path())
      stub("fs_write", function()
        return nil, "ENOSPC: no space left on device", "ENOSPC"
      end)
      store.add({ kind = "file", path = "two" })
      assert.is_false((store.flush()))
      assert.equals(before, bytes(store.path()))
      uv.fs_write = originals.fs_write
      assert.is_true((store.flush()))
      assert.is_truthy(bytes(store.path()):find('"two"', 1, true))
    end)
  end)
end)
