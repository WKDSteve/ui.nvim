--- The mode segment of the statusline variant `blocks`.

describe("statusline variant blocks", function()
  local get_mode = vim.api.nvim_get_mode
  local winid = vim.g.statusline_winid

  after_each(function()
    vim.api.nvim_get_mode = get_mode
    vim.g.statusline_winid = winid
  end)

  it("shows a mode it has no name for instead of failing", function()
    vim.g.statusline_winid = vim.api.nvim_get_current_win()
    local mode = require("ui.config.statusline.blocks").ui.statusline.modules.mode
    for _, code in ipairs({ "no\22", "cvr", "\22s" }) do
      vim.api.nvim_get_mode = function()
        return { mode = code, blocking = false }
      end
      local ok, out = pcall(mode)
      assert.is_true(ok, tostring(out))
      assert.is_truthy(out:find(code, 1, true))
      assert.is_truthy(out:find("St_NormalMode", 1, true))
    end
  end)
end)
