--- `ui.bindings.keymaps.setup(false)`: no keymap, but the buffer list the
--- tabline draws from is kept all the same.

describe("ui.bindings.keymaps.setup(false) and the tabline", function()
  it("keeps vim.t.bufs, so the tabs are drawn without any keymap", function()
    vim.t.bufs = nil
    require("ui").setup({ all = true, keymaps = false })
    vim.cmd("edit ui-spec-keymaps-off.lua")
    assert.is_true(vim.tbl_contains(vim.t.bufs or {}, vim.api.nvim_get_current_buf()))
    assert.equals("", vim.fn.maparg("<S-Tab>", "n"))
  end)
end)
