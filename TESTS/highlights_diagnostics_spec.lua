--- `ui.highlights.diagnostics` -- the diagnostic virtual text without a
--- background, in the colours of the theme.

local diagnostics = require("ui.highlights.diagnostics")

---@param group string
---@return table
local function resolved(group)
  return vim.api.nvim_get_hl(0, { name = group, link = false })
end

describe("ui.highlights.diagnostics.apply", function()
  it("takes the background away and keeps the severity colour", function()
    vim.api.nvim_set_hl(
      0,
      "DiagnosticVirtualTextError",
      { fg = "#ff0000", bg = "#220000", bold = true }
    )
    diagnostics.apply()
    local def = resolved("DiagnosticVirtualTextError")
    assert.is_nil(def.bg)
    assert.equals(0xff0000, def.fg)
    assert.is_true(def.bold)
  end)

  it("keeps the colour of a group the theme only links", function()
    vim.api.nvim_set_hl(0, "UiSpecWarn", { fg = "#ffaa00", bg = "#221100" })
    vim.api.nvim_set_hl(0, "DiagnosticVirtualTextWarn", { link = "UiSpecWarn" })
    diagnostics.apply()
    local def = resolved("DiagnosticVirtualTextWarn")
    assert.is_nil(def.bg)
    assert.equals(0xffaa00, def.fg)
    assert.equals(0x221100, resolved("UiSpecWarn").bg, "the linked group is left alone")
  end)
end)
