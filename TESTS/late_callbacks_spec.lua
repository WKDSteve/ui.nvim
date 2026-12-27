---@diagnostic disable: need-check-nil, undefined-field, duplicate-set-field

--- Callbacks that run later than they were asked for (a timer, the answer of a dialog) act on the buffers that were
--- meant then, not on whatever is current or open by now.

local state = require("ui.bindings.keymaps.tabufline.state")
local tabufline = require("ui.bindings.keymaps.tabufline")
local utils = require("ui.tabline.utils")
local sections = require("ui.menu.sections")
local hook = require("lib.nvim.ui.kit.hook")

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
    hook.set(nil)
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

  it("Delete All does not clear another buffer when its own is gone at the answer", function()
    local other, target = buf("keep me"), buf("delete me")
    api.nvim_set_current_buf(other)
    api.nvim_set_current_buf(target)
    local cfg = vim.deepcopy(require("ui.menu.config").get())
    cfg.entries.delete_all = true
    local entry
    for _, it in ipairs(sections.build(cfg, false)) do
      if it.name and it.name:find("Delete All", 1, true) then
        entry = it
      end
    end
    assert.is_not_nil(entry)

    local answered = false
    hook.set(function()
      api.nvim_buf_delete(target, { force = true })
      answered = true
      return true, true
    end)
    entry.cmd()
    vim.wait(2000, function()
      return answered and #said > 0
    end)

    assert.are.same({ "keep me" }, api.nvim_buf_get_lines(other, 0, -1, false))
  end)

  --- Four buffers, the last one with unsaved text, the first one current.
  local function four()
    local x, y, z, m = buf("x"), buf("y"), buf("z"), buf("m")
    api.nvim_buf_set_lines(m, 0, -1, false, { "unsaved" })
    api.nvim_set_current_buf(x)
    vim.t.bufs = { x, y, z, m }
    return x, y, z, m
  end

  it(
    "close_n_buffers closes nothing when the current buffer changed during the question",
    function()
      local x, y, _, m = four()
      hook.set(function()
        api.nvim_set_current_buf(m)
        return true, 2
      end)
      tabufline.close_n_buffers(2)
      vim.wait(2000, function()
        return #said > 0 or not listed(m)
      end)

      assert.is_true(listed(m))
      assert.are.same({ "unsaved" }, api.nvim_buf_get_lines(m, 0, -1, false))
      assert.is_true(listed(x))
      assert.is_true(listed(y))
    end
  )

  it("close_n_buffers still closes after a yes in the same buffer", function()
    local x, y, z, m = four()
    hook.set(function()
      return true, 2
    end)
    tabufline.close_n_buffers(2)
    vim.wait(2000, function()
      return not listed(x) and not listed(y)
    end)

    assert.is_false(listed(x))
    assert.is_false(listed(y))
    assert.is_true(listed(z))
    assert.is_true(listed(m))
  end)
end)
