---@diagnostic disable: need-check-nil, undefined-field, duplicate-set-field

--- Callbacks that run later than they were asked for (a timer, the answer of a dialog) act on the buffers that were
--- meant then, not on whatever is current or open by now.

local state = require("ui.bindings.keymaps.tabufline.state")
local utils = require("ui.tabline.utils")

state.setup()

local api = vim.api

describe("late callbacks", function()
  local made, first, home_tab, said, real_notify

  local function buf(line)
    local b = api.nvim_create_buf(true, false)
    api.nvim_buf_set_lines(b, 0, -1, false, { line })
    vim.bo[b].modified = false
    made[#made + 1] = b
    return b
  end

  local function listed(b)
    return api.nvim_buf_is_valid(b) and vim.bo[b].buflisted
  end

  before_each(function()
    made, said = {}, {}
    home_tab = api.nvim_get_current_tabpage()
    first = api.nvim_get_current_buf()
    real_notify = vim.notify
    vim.notify = function(msg)
      said[#said + 1] = tostring(msg)
    end
  end)

  after_each(function()
    vim.notify = real_notify
    if #api.nvim_list_tabpages() > 1 then
      vim.cmd("silent! tabonly!")
    end
    if api.nvim_buf_is_valid(first) then
      api.nvim_set_current_buf(first)
    end
    for _, b in ipairs(made) do
      pcall(api.nvim_buf_delete, b, { force = true })
    end
  end)

  it("close_all_bufs closes the tab it was asked in, not the one of the moment", function()
    local a, b = buf("a"), buf("b")
    api.nvim_set_current_buf(a)
    vim.t.bufs = { a, b }
    vim.cmd("tabnew")
    local other_tab = api.nvim_get_current_tabpage()
    local c = buf("c")
    api.nvim_set_current_buf(c)
    vim.t.bufs = { c }
    api.nvim_set_current_tabpage(home_tab)

    utils.close_all_bufs()
    api.nvim_set_current_tabpage(other_tab) -- before the deferred close

    vim.wait(2000, function()
      return not listed(a) and not listed(b)
    end)
    assert.is_false(listed(a))
    assert.is_false(listed(b))
    assert.is_true(listed(c))
  end)
end)
