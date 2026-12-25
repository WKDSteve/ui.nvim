-- See TESTS/config_spec.lua for what these three suppressions cover and why.
---@diagnostic disable: need-check-nil, undefined-field, discard-returns

--- `ui.util.state_file` -- the persistence `ui.context.state` and
--- `ui.statusline.state` share. Checked on a file of its own, so what is pinned
--- here is the shared behaviour, not either module's keys.

local state_file = require("ui.util.state_file")

describe("ui.util.state_file", function()
  local dir, default, file

  before_each(function()
    dir = vim.fn.tempname()
    vim.fn.mkdir(dir, "p")
    default = dir .. "/default.json"
    file = state_file.new({
      default_path = function()
        return default
      end,
      own_keys = { a = true },
      max_bytes = 64,
      label = "demo",
      hint = " (hint)",
    })
  end)

  after_each(function()
    vim.fn.delete(dir, "rf")
  end)

  it("round-trips a table and removes it again", function()
    local path = dir .. "/mine.json"
    assert.is_true(file.write(path, { a = 1 }))
    assert.same({ a = 1 }, file.read(path))
    assert.is_true(file.remove(path))
    assert.is_nil(file.read(path))
    assert.is_true(file.remove(path), "a missing file is not an error")
  end)

  it("reads nothing from an absent, empty, corrupt or oversized file", function()
    local path = dir .. "/x.json"
    assert.is_nil(file.read(path))
    vim.fn.writefile({ "" }, path)
    assert.is_nil(file.read(path))
    vim.fn.writefile({ "{ half a json" }, path)
    assert.is_nil(file.read(path))
    vim.fn.writefile({ vim.json.encode({ a = string.rep("x", 100) }) }, path)
    assert.is_nil(file.read(path))
  end)

  it("refuses to replace or delete a foreign file, and says how to avoid it", function()
    local path = dir .. "/foreign.json"
    vim.fn.writefile({ vim.json.encode({ other = 1 }) }, path)
    local ok, err = file.write(path, { a = 1 })
    assert.is_false(ok)
    assert.is_truthy(
      err:find("not a ui.nvim demo state file, so it is not overwritten (hint)", 1, true)
    )
    ok, err = file.remove(path)
    assert.is_false(ok)
    assert.is_truthy(err:find("so it is not deleted (hint)", 1, true))
    assert.same({ other = 1 }, vim.json.decode(table.concat(vim.fn.readfile(path), "\n")))
  end)

  it("never touches a directory", function()
    local path = dir .. "/subdir"
    vim.fn.mkdir(path, "p")
    assert.is_false(file.write(path, { a = 1 }))
    assert.is_false(file.remove(path))
  end)

  it("owns its default location whatever it holds", function()
    vim.fn.writefile({ "-- anything at all" }, default)
    assert.is_true(file.write(default, { a = 2 }))
    assert.same({ a = 2 }, file.read(default))
  end)

  describe("with something else at its default location", function()
    ---@param text string
    local function put(text)
      local fd = assert(io.open(default, "wb"))
      fd:write(text)
      fd:close()
    end
    ---@param path string
    ---@return string
    local function bytes(path)
      local fd = assert(io.open(path, "rb"))
      local text = fd:read("*a")
      fd:close()
      return text
    end

    it("keeps every version of it, on a write and on a removal", function()
      put("{ first")
      local ok, err, backup = file.write(default, { a = 1 })
      assert.is_true(ok, err)
      assert.equals(default .. ".corrupt", backup)
      put('{"other": 1}')
      ok, err, backup = file.write(default, { a = 2 })
      assert.is_true(ok, err)
      assert.equals(default .. ".corrupt.2", backup)
      put("{ third")
      ok, err, backup = file.remove(default)
      assert.is_true(ok, err)
      assert.equals(default .. ".corrupt.3", backup)
      assert.equals("{ first", bytes(default .. ".corrupt"))
      assert.equals('{"other": 1}', bytes(default .. ".corrupt.2"))
      assert.equals("{ third", bytes(default .. ".corrupt.3"))
      assert.is_nil(vim.uv.fs_stat(default))
    end)

    it("makes no copy of a state file or an empty one", function()
      assert.is_true(file.write(default, { a = 1 }))
      local _, _, backup = file.write(default, { a = 2 })
      assert.is_nil(backup)
      put(" ")
      _, _, backup = file.write(default, { a = 3 })
      assert.is_nil(backup)
      assert.is_nil(vim.uv.fs_stat(default .. ".corrupt"))
    end)

    it("does not take a file it cannot look up for a missing one", function()
      put('{"a": 1}')
      local real_stat = vim.uv.fs_stat
      vim.uv.fs_stat = function(path, ...)
        if path == default then
          return nil, "EACCES: permission denied: " .. path, "EACCES"
        end
        return real_stat(path, ...)
      end
      local value, read_err = file.read(default)
      local ok, err = file.write(default, { a = 2 })
      local removed = file.remove(default)
      vim.uv.fs_stat = real_stat
      assert.is_nil(value)
      assert.is_truthy(read_err and read_err:find("EACCES", 1, true))
      assert.is_false(ok)
      assert.is_truthy(err:find("EACCES", 1, true))
      assert.is_false(removed)
      assert.equals('{"a": 1}', bytes(default))
      local _, absent_err = file.read(dir .. "/none.json")
      assert.is_nil(absent_err, "a missing file is no failed read")
    end)

    it("neither replaces nor deletes it without a copy", function()
      local saved = package.loaded["lib.nvim.fs.may_replace"]
      package.loaded["lib.nvim.fs.may_replace"] = function()
        return false, nil, "ENOSPC"
      end
      put("{ no room for a copy")
      local ok, err = file.write(default, { a = 1 })
      local removed, remove_err = file.remove(default)
      package.loaded["lib.nvim.fs.may_replace"] = saved
      assert.is_false(ok)
      assert.is_truthy(err:find("ENOSPC", 1, true))
      assert.is_false(removed)
      assert.is_truthy(remove_err:find("ENOSPC", 1, true))
      assert.equals("{ no room for a copy", bytes(default))
    end)
  end)

  it("is the one implementation behind both state modules", function()
    for _, rel in ipairs({ "lua/ui/context/state.lua", "lua/ui/statusline/state.lua" }) do
      local path = vim.api.nvim_get_runtime_file(rel, false)[1]
      local src = table.concat(vim.fn.readfile(path), "\n")
      assert.is_truthy(src:find("ui.util.state_file", 1, true), rel .. " uses the shared helper")
      assert.is_nil(
        src:find("local function may_touch", 1, true),
        rel .. " keeps no copy of may_touch"
      )
    end
  end)

  it("keeps what was saved when the disk is full", function()
    assert.is_true(file.write(default, { a = 1 }))
    local uv = vim.uv
    local original = uv.fs_write
    uv.fs_write = function(fd, text, at)
      original(fd, text:sub(1, 2), at)
      return nil, "ENOSPC: no space left on device", "ENOSPC"
    end
    local ok, err = file.write(default, { a = 2 })
    uv.fs_write = original
    assert.is_false(ok)
    assert.is_truthy(err:find("ENOSPC", 1, true))
    assert.same({ a = 1 }, file.read(default))
  end)

  it("saves by replacing the file, so nobody reads a half-written one", function()
    assert.is_true(file.write(default, { a = 1 }))
    local before = assert(io.open(default, "rb"))
    local ok, err = file.write(default, { a = 2 })
    local seen = before:read("*a")
    before:close()
    if not ok or vim.fn.has("win32") == 1 then
      -- Windows refuses the rename while the file is open: written in place then.
      assert.is_true(ok, err)
    else
      assert.same({ a = 1 }, vim.json.decode(seen))
    end
    assert.same({ a = 2 }, file.read(default))
  end)
end)
