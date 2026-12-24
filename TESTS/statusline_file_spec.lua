--- The file segment of the statusline for a buffer that shows a directory.

describe("statusline file segment", function()
  it("shows the root directory by its path", function()
    local primitives = require("ui.statusline.utils.primitives")
    local get_name = vim.api.nvim_buf_get_name
    vim.api.nvim_buf_get_name = function()
      return "/"
    end
    local ok, icon, name = pcall(primitives.file)
    vim.api.nvim_buf_get_name = get_name
    assert.is_true(ok, tostring(icon))
    assert.equals("/", name)
  end)
end)
