--- Tab actions started from a window locked with 'winfixbuf' (a file tree).

local state = require("ui.bindings.keymaps.tabufline.state")
local reopen = require("ui.tabline.reopen")

describe("ui.tabufline from a winfixbuf window", function()
  local dir

  before_each(function()
    state.setup()
    dir = vim.fn.tempname()
    vim.fn.mkdir(dir, "p")
    dir = vim.fs.normalize(vim.uv.fs_realpath(dir))
  end)

  after_each(function()
    vim.wo.winfixbuf = false
    reopen.clear()
    vim.cmd("silent! tabonly!")
    vim.cmd("silent! only!")
    vim.cmd("silent! %bwipeout!")
  end)

  ---@param name string
  ---@return string path
  local function file(name)
    local path = dir .. "/" .. name
    vim.fn.writefile({ "x" }, path)
    return path
  end

  --- A locked window beside the current one, as a file tree is.
  local function locked_sidebar()
    vim.cmd("topleft vnew")
    vim.bo.buflisted = false
    vim.wo.winfixbuf = true
  end

  it("shows the buffer in the same tab page, not in the first one", function()
    vim.cmd("edit " .. vim.fn.fnameescape(file("one.txt")))
    local first = vim.api.nvim_get_current_buf()
    local first_win = vim.api.nvim_get_current_win()
    vim.cmd("tabnew " .. vim.fn.fnameescape(file("two.txt")))
    local page = vim.api.nvim_get_current_tabpage()
    local three = vim.fn.bufadd(file("three.txt"))
    locked_sidebar()

    state.goto_buf(three)

    assert.equals(page, vim.api.nvim_get_current_tabpage())
    assert.equals(three, vim.api.nvim_get_current_buf())
    assert.equals(first, vim.api.nvim_win_get_buf(first_win))
  end)
end)
