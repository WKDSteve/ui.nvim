-- See TESTS/config_spec.lua for what these suppressions cover and why.
---@diagnostic disable: need-check-nil, undefined-field, discard-returns

--- With `laststatus=2` every window has a statusline, and Neovim evaluates the
--- one of an inactive window while the user stays in another: only
--- `g:statusline_winid` says which it is. Segments are asked here in a real
--- redraw of two windows.

describe("a statusline segment of an inactive window", function()
  local saved, other, current

  --- What `segment` answers for each of the two windows in one redraw.
  ---@param segment fun(): any
  ---@return any of_other
  ---@return any of_current
  local function drawn(segment)
    local got = {}
    _G.__ui_drawn_spec = function()
      got[vim.g.statusline_winid] = segment()
      return "x"
    end
    vim.o.statusline = "%!v:lua.__ui_drawn_spec()"
    vim.cmd("redrawstatus!")
    vim.cmd("redraw!")
    _G.__ui_drawn_spec = nil
    vim.o.statusline = ""
    assert.equals(current, vim.api.nvim_get_current_win())
    return got[other], got[current]
  end

  before_each(function()
    saved = { laststatus = vim.o.laststatus, statusline = vim.o.statusline }
    vim.cmd("silent! only!")
    vim.o.laststatus = 2
    vim.cmd("enew!")
    other = vim.api.nvim_get_current_win()
    vim.cmd("new")
    current = vim.api.nvim_get_current_win()
  end)

  after_each(function()
    vim.o.statusline = saved.statusline
    vim.o.laststatus = saved.laststatus
    vim.cmd("silent! only!")
    vim.cmd("enew!")
  end)

  ---@param win integer
  ---@param lines string[]
  ---@param cursor integer[]
  local function fill(win, lines, cursor)
    vim.api.nvim_buf_set_lines(vim.api.nvim_win_get_buf(win), 0, -1, false, lines)
    vim.api.nvim_win_set_cursor(win, cursor)
  end

  it("search_count counts in the buffer of that window", function()
    fill(other, { "foo", "foo", "foo" }, { 2, 0 })
    fill(current, { "foo" }, { 1, 0 })
    local pattern, hlsearch = vim.fn.getreg("/"), vim.v.hlsearch
    vim.fn.setreg("/", "foo")
    vim.v.hlsearch = 1
    local a, b = drawn(require("ui.statusline.modules.search_count"))
    vim.fn.setreg("/", pattern)
    vim.v.hlsearch = hlsearch
    assert.is_truthy(a:find("[2/3]", 1, true), a)
    assert.is_truthy(b:find("[1/1]", 1, true), b)
  end)

  it("cursor_ctl shows how far the cursor of that window is", function()
    local pct = require("ui.statusline.cursor_ctl.progress_calculators")
    fill(other, { "abcde", "abcde", "abcde", "abcde", "abcde" }, { 4, 1 })
    fill(current, { "abcde", "abcde", "abcde" }, { 1, 0 })
    local row_a, row_b = drawn(pct.compute_row_pct)
    assert.same({ 75, 0 }, { row_a, row_b })
    local col_a, col_b = drawn(pct.compute_col_pct)
    assert.same({ 20, 0 }, { col_a, col_b })
  end)

  describe("the symbol chain", function()
    local symbols = require("ui.statusline.modules.lsp")
    local lua = { "local M = {}", "function M.first()", "  return 1", "end" }

    before_each(function()
      fill(other, lua, { 3, 2 })
      lua[2] = "function M.second()"
      fill(current, lua, { 3, 2 })
      lua[2] = "function M.first()"
      for _, win in ipairs({ other, current }) do
        local buf = vim.api.nvim_win_get_buf(win)
        vim.treesitter.get_parser(buf, "lua"):parse()
      end
    end)

    it("is the one around the cursor of that window", function()
      local a, b = drawn(symbols.symbol_context_smart)
      assert.is_truthy(a and a:find("first", 1, true), tostring(a))
      assert.is_truthy(b and b:find("second", 1, true), tostring(b))
    end)

    it("is worked out once per window, not again in each redraw", function()
      local walker = require("ui.statusline.modules.lsp.symbols.treesitter")
      local original, walks = walker.symbol_context_ts, 0
      walker.symbol_context_ts = function()
        walks = walks + 1
        return "chain"
      end
      local settings = require("ui.statusline.modules.lsp.config")
      local get = settings.get
      settings.get = function(key)
        return key == "debounce_ms" and 60000 or get(key)
      end
      drawn(symbols.symbol_context_smart)
      drawn(symbols.symbol_context_smart)
      walker.symbol_context_ts, settings.get = original, get
      assert.equals(2, walks)
    end)
  end)
end)
