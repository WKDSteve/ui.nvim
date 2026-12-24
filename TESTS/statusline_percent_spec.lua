--- A "%" in text the statusline shows (a directory, a progress message) is
--- text, not a statusline item.

---@param expr string
---@return string
local function drawn(expr)
  return vim.api.nvim_eval_statusline(expr, { maxwidth = 1000 }).str
end

describe("statusline variant minimal", function()
  it("shows a working directory with a percent sign as it is called", function()
    local before = vim.fn.getcwd()
    local dir = vim.fn.tempname() .. "/100%fertig"
    vim.fn.mkdir(dir, "p")
    vim.cmd.cd(vim.fn.fnameescape(dir))
    local cwd = vim.fn.getcwd()
    local segment = require("ui.config.statusline.minimal").ui.statusline.modules.cwd()
    vim.cmd.cd(vim.fn.fnameescape(before))
    assert.is_truthy(cwd:find("100%fertig", 1, true))
    assert.equals(cwd, drawn(segment))
  end)
end)

describe("statusline module plugin_progress", function()
  it("shows a message with a percent sign", function()
    local style = require("lib.nvim.progress.styles.statusline")
    local running = style.start({ title = "[x]", text = "50% done" })
    local segment = require("ui.statusline.modules.plugin_progress")()
    style.finish(running)
    assert.is_truthy(drawn(segment):find("50% done", 1, true))
  end)
end)
