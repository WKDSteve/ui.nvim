-- See TESTS/config_spec.lua for what these suppressions cover and why.
---@diagnostic disable: need-check-nil, undefined-field, duplicate-set-field

--- A folder may really be called `$NAME`. `vim.fs.normalize` puts the value of a
--- variable of that name in, so a path that went through it twice names another
--- folder. What the user configures (`~`, `$VAR`) is expanded exactly once.

local VAR = "UI_NVIM_LITERAL_NAME"

describe("a folder called $NAME", function()
  local root, literal, other, cwd

  before_each(function()
    root = vim.fs.normalize(vim.fn.tempname())
    vim.fn.mkdir(root, "p")
    root = vim.fs.normalize(vim.uv.fs_realpath(root))
    literal, other = root .. "/$" .. VAR, root .. "/val"
    vim.fn.mkdir(literal, "p")
    vim.fn.mkdir(other, "p")
    vim.env[VAR] = "val"
    vim.env[VAR .. "_BASE"] = literal
    cwd = vim.uv.cwd()
  end)

  after_each(function()
    vim.env[VAR], vim.env[VAR .. "_BASE"] = nil, nil
    vim.uv.chdir(cwd)
    vim.cmd("silent! %bwipeout!")
    vim.fn.delete(root, "rf")
  end)

  describe("as the data_dir of the slots", function()
    local config = require("ui.slots.config")
    local store = require("ui.slots.store")

    after_each(function()
      store.reload()
      config.setup({})
    end)

    ---@param data_dir string
    ---@return string dir where a slot is saved
    local function saved_in(data_dir)
      config.setup({ data_dir = data_dir, save_delay_ms = 0, scope = "global" })
      store.reload()
      assert.is_true((store.set(1, { kind = "text", text = "x" })))
      store.flush()
      local path = store.path()
      assert.equals(1, vim.fn.filereadable(path))
      return vim.fs.dirname(path)
    end

    it("is reached through a variable, which is expanded once", function()
      assert.equals(literal, saved_in("$" .. VAR .. "_BASE"))
      assert.same({}, vim.fn.readdir(other))
    end)

    it("is reached with a relative path from inside it", function()
      -- not nvim_set_current_dir: that puts the variable in itself
      vim.uv.chdir(literal)
      assert.equals(literal .. "/slots", saved_in("slots"))
      assert.same({}, vim.fn.readdir(other))
    end)

    it("is not meant by a typed $VAR", function()
      assert.equals(other, saved_in(literal))
    end)
  end)

  describe("as the place of the sticky state file", function()
    local state = require("ui.context.state")

    it("is reached through a variable and with a relative path", function()
      assert.equals(literal .. "/s.json", state.resolve("$" .. VAR .. "_BASE/s.json"))
      vim.uv.chdir(literal)
      assert.equals(literal .. "/s.json", state.resolve("s.json"))
    end)

    it("is not meant by a typed $VAR", function()
      assert.equals(other .. "/s.json", state.resolve(literal .. "/s.json"))
      assert.equals(vim.fs.normalize("~/s.json"), state.resolve("~/s.json"))
    end)
  end)

  it("as the state folder of Neovim keeps the default state files", function()
    local stdpath = vim.fn.stdpath
    vim.fn.stdpath = function()
      return literal
    end
    local sticky = require("ui.context.state").default_path()
    local order = require("ui.statusline.state").default_path()
    vim.fn.stdpath = stdpath
    assert.equals(literal .. "/ui.nvim/sticky.json", sticky)
    assert.equals(literal .. "/ui.nvim/statusline_order.json", order)
  end)

  it("as a repository is the one whose commits the idle statusline reads", function()
    vim.fn.mkdir(literal .. "/.git", "p")
    vim.fn.mkdir(literal .. "/sub", "p")
    vim.fn.mkdir(other .. "/.git", "p")
    local dirs = {}
    local real_git = package.loaded["lib.nvim.git"]
    package.loaded["lib.nvim.git"] = {
      log_async = function(_, opts)
        dirs[#dirs + 1] = opts.dir
        return { stop = function() end }
      end,
    }
    package.loaded["ui.statusline.modules.idle_git_log"] = nil
    local module = require("ui.statusline.modules.idle_git_log")
    package.loaded["lib.nvim.git"] = real_git
    package.loaded["ui.statusline.modules.idle_git_log"] = nil
    vim.api.nvim_set_current_buf(vim.fn.bufadd(literal .. "/sub/file.lua"))
    vim.g.statusline_winid = vim.api.nvim_get_current_win()
    module()
    vim.api.nvim_exec_autocmds("CursorHold", {})
    module()
    vim.g.statusline_winid = nil
    assert.same({ literal }, dirs)
  end)
end)
