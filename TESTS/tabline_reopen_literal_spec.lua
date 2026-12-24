-- See TESTS/config_spec.lua for what these suppressions cover and why.
---@diagnostic disable: need-check-nil, undefined-field

--- "Reopen closed tab" opens the file that was closed, whatever a folder on the way is called: a blank, a `$NAME`
--- with that variable set, a line break, a leading `+`, `%`, `#`, `|`.

local reopen = require("ui.tabline.reopen")
local state = require("ui.bindings.keymaps.tabufline.state")

local NAME = "UI_NVIM_REOPEN_SPEC"
local MARK = "let g:ui_reopen_spec = 1"
local names = { "a b", "$" .. NAME, "+" .. MARK, "50%", "a#b", "a'b" }
if vim.fn.has("win32") == 0 then
  -- the last one: `:edit` reads "`=" in its argument as the start of an expression, escaped or not
  vim.list_extend(names, { "a\n" .. MARK, "a|" .. MARK, "`=(`" })
end

describe("ui.tabline.reopen, the name of the file", function()
  local root

  before_each(function()
    root = vim.fn.tempname()
    vim.env[NAME] = "val"
    for _, name in ipairs(vim.list_extend({ "val" }, names)) do
      vim.fn.mkdir(root .. "/" .. name, "p")
      vim.fn.writefile({ "one", "two" }, root .. "/" .. name .. "/a.txt")
    end
    root = vim.uv.fs_realpath(root)
    state.setup()
    vim.cmd("tabnew")
    reopen.clear()
  end)

  after_each(function()
    reopen.clear()
    vim.env[NAME] = nil
    vim.g.ui_reopen_spec = nil
    pcall(vim.cmd, "tabclose")
    vim.fn.delete(root, "rf")
  end)

  it("is taken by the letter", function()
    local bad = {}
    for _, name in ipairs(names) do
      local path = vim.fs.joinpath(root, name, "a.txt")
      vim.cmd("enew")
      local ok, opened = pcall(reopen.reopen, { path = path, cursor = { 2, 0 }, slot = 1 })
      local buf = vim.api.nvim_get_current_buf()
      local shown = vim.uv.fs_realpath(vim.api.nvim_buf_get_name(buf))
      if
        not ok
        or not opened
        or shown ~= vim.uv.fs_realpath(path)
        or vim.api.nvim_win_get_cursor(0)[1] ~= 2
      then
        bad[#bad + 1] = ("%s: %s, shown %s"):format(
          vim.inspect(name),
          tostring(opened),
          tostring(shown)
        )
      end
      assert.is_nil(vim.g.ui_reopen_spec)
      vim.cmd("enew")
      pcall(vim.api.nvim_buf_delete, buf, { force = true })
    end
    assert.same({}, bad)
  end)
end)
