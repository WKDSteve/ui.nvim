-- See TESTS/config_spec.lua for what these suppressions cover and why.
---@diagnostic disable: need-check-nil, undefined-field, duplicate-set-field

--- The slot editor opened for the current file offers a path that opens this
--- file, also when its name holds a `$NAME` or braces.

local editor = require("ui.slots.view.editor")
local panel = require("ui.slots.view.panel")
local registry = require("ui.slots.kinds.registry")
local slots = require("ui.slots")

describe("ui.slots default path of the editor", function()
  local open_editor = editor.open
  local offered

  before_each(function()
    offered = nil
    editor.open = function(opts)
      offered = opts.defaults and opts.defaults.path
    end
    vim.env.UI_SPEC_NAME = "other"
    slots.setup({ enabled = true, persist = false })
  end)

  after_each(function()
    editor.open = open_editor
    vim.env.UI_SPEC_NAME = nil
    pcall(panel.close)
    slots.disable()
    vim.cmd("silent! %bwipeout!")
  end)

  ---@param name string
  ---@return string path
  local function edit(name)
    local dir = vim.fn.tempname()
    vim.fn.mkdir(dir, "p")
    local path = vim.fs.normalize(vim.uv.fs_realpath(dir)) .. "/" .. name
    vim.fn.writefile({ "x" }, path)
    -- Not `:edit`: on Windows it puts a variable in, and nothing escapes the `$` there.
    vim.api.nvim_set_current_buf(vim.fn.bufadd(path))
    return path
  end

  ---@param path string
  local function assert_opens(path)
    assert.is_string(offered)
    vim.cmd("enew")
    local ok, err = registry.apply({ kind = "file", path = offered })
    assert.is_true(ok, tostring(err))
    assert.equals(path, vim.fs.normalize(vim.api.nvim_buf_get_name(0), { expand_env = false }))
  end

  for _, name in ipairs({ "$UI_SPEC_NAME.md", "report {line}.md" }) do
    it("of the panel opens " .. name, function()
      local path = edit(name)
      panel.open()
      vim.fn.maparg("a", "n", false, true).callback()
      vim.wait(500, function()
        return offered ~= nil
      end, 5)
      pcall(panel.close)
      assert_opens(path)
    end)

    it("of edit() opens " .. name, function()
      local path = edit(name)
      slots.edit()
      assert_opens(path)
    end)
  end
end)
