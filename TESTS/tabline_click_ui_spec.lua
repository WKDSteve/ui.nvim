-- See TESTS/config_spec.lua for what these suppressions cover and why.
---@diagnostic disable: need-check-nil, undefined-field, discard-returns

--- A real right click on the first screen row, in a UI-attached Neovim.
---
--- That row is the tab bar only while there is one: `'showtabline'` 0 never
--- shows it, 1 (Neovim's default) from the second tab page on, 2 always.
--- Without a bar it is the first line of a window, and the click is for the
--- context menu. `tabline_menu_spec.lua` stubs the mouse position; what a real
--- click does there, the bar's own click handler included, takes a main loop.

---@type integer|nil
local chan

--- Root of the first runtimepath entry that carries `rel`.
---@param rel string
---@return string
local function root_of(rel)
  local found =
    assert(vim.api.nvim_get_runtime_file(rel, false)[1], "not on the runtimepath: " .. rel)
  local dir = vim.fs.dirname(found)
  for _ = 1, select(2, rel:gsub("/", "/")) do
    dir = vim.fs.dirname(dir)
  end
  return dir
end

--- Right click on the first row with this `'showtabline'` and number of tab
--- pages, and what answered it.
---@param showtabline integer
---@param tabs integer
---@return { menu: boolean, bar: string, mode: string }
local function right_click_on_top(showtabline, tabs)
  vim.rpcrequest(
    chan,
    "nvim_exec_lua",
    [[
      local showtabline, tabs = ...
      _G.BAR = ""
      function _G.BarClick(_, _, button)
        _G.BAR = _G.BAR .. button
      end
      vim.o.tabline = "%1@v:lua.BarClick@ the bar %X"
      vim.o.showtabline = showtabline
      for _ = 2, tabs do
        vim.cmd.tabnew()
      end
      vim.api.nvim_buf_set_lines(0, 0, -1, false, { "first line", "second line" })
      require("ui.menu").setup({ key = false, prewarm = false })
      vim.cmd.redraw()
    ]],
    { showtabline, tabs }
  )
  vim.rpcrequest(chan, "nvim_input_mouse", "right", "press", "", 0, 0, 4)
  vim.rpcrequest(chan, "nvim_input_mouse", "right", "release", "", 0, 0, 4)

  local seen
  vim.wait(5000, function()
    seen = vim.rpcrequest(
      chan,
      "nvim_exec_lua",
      [[
        return {
          menu = vim.api.nvim_win_get_config(0).relative ~= "",
          bar = _G.BAR,
          mode = vim.api.nvim_get_mode().mode,
        }
      ]],
      {}
    )
    return seen.menu or seen.bar ~= "" or seen.mode ~= "n"
  end, 20)
  return seen
end

describe("a right click on the first screen row", function()
  before_each(function()
    chan = vim.fn.jobstart({
      vim.v.progpath,
      "--embed",
      "-n",
      "-i",
      "NONE",
      "-u",
      "NONE",
      "--cmd",
      "set mouse=a",
    }, { rpc = true })
    assert.is_true(chan > 0, "the child Neovim did not start")
    vim.rpcrequest(chan, "nvim_ui_attach", 100, 40, { rgb = true })
    -- Over RPC, not as `--cmd "set rtp^=<dir>"`: `:set` splits at a space and at a comma.
    vim.rpcrequest(
      chan,
      "nvim_exec_lua",
      [[
        local lib, ui = ...
        vim.opt.rtp:prepend(lib)
        vim.opt.rtp:prepend(ui)
      ]],
      { root_of("lua/lib/nvim/init.lua"), root_of("lua/ui/kit/init.lua") }
    )
  end)

  after_each(function()
    if chan then
      pcall(vim.fn.jobstop, chan)
      chan = nil
    end
  end)

  local MENU = { menu = true, bar = "", mode = "n" }
  local BAR = { menu = false, bar = "r", mode = "n" }

  it("opens the context menu with showtabline=0, however many tab pages", function()
    assert.same(MENU, right_click_on_top(0, 2))
  end)

  it("opens the context menu with showtabline=1 and one tab page", function()
    assert.same(MENU, right_click_on_top(1, 1))
  end)

  it("is the bar's with showtabline=1 and two tab pages", function()
    assert.same(BAR, right_click_on_top(1, 2))
  end)

  it("is the bar's with showtabline=2 and one tab page", function()
    assert.same(BAR, right_click_on_top(2, 1))
  end)
end)
