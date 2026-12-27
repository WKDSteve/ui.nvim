-- See TESTS/config_spec.lua for what these suppressions cover and why.
---@diagnostic disable: need-check-nil, undefined-field, discard-returns

--- `ui.zen` -- the distraction-free box: the float, the hidden frame, and
--- the restore on every way out.

local zen = require("ui.zen")

describe("ui.zen", function()
  after_each(function()
    zen.close()
    vim.cmd("silent! %bwipeout!")
  end)

  local function open_buffer()
    vim.cmd("new")
    local buf = vim.api.nvim_get_current_buf()
    vim.api.nvim_buf_set_lines(buf, 0, -1, false, { "one", "two", "three" })
    vim.api.nvim_win_set_cursor(0, { 2, 1 })
    return buf, vim.api.nvim_get_current_win()
  end

  it("is closed by default", function()
    assert.is_false(zen.is_open())
    assert.is_nil(zen.win())
  end)

  it("opens the current buffer in a centred float and hides the frame", function()
    vim.o.laststatus = 2
    vim.o.showtabline = 2
    vim.wo.number = true
    local buf, origin = open_buffer()
    local win = zen.open()
    assert.is_true(zen.is_open())
    assert.equals(win, vim.api.nvim_get_current_win())
    assert.equals(buf, vim.api.nvim_win_get_buf(win))
    local wcfg = vim.api.nvim_win_get_config(win)
    assert.equals("editor", wcfg.relative)
    assert.equals(math.min(120, vim.o.columns), wcfg.width)
    assert.equals(0, vim.o.laststatus)
    assert.equals(0, vim.o.showtabline)
    assert.is_false(vim.wo[win].number)
    assert.equals("no", vim.wo[win].signcolumn)
    assert.same({ 2, 1 }, vim.api.nvim_win_get_cursor(win))
    assert.is_true(vim.api.nvim_win_is_valid(origin))
  end)

  it("restores the frame and hands the cursor back on close", function()
    vim.o.laststatus = 2
    vim.o.showtabline = 2
    local _, origin = open_buffer()
    local win = zen.open()
    vim.api.nvim_win_set_cursor(win, { 3, 0 })
    zen.close()
    assert.is_false(zen.is_open())
    assert.equals(2, vim.o.laststatus)
    assert.equals(2, vim.o.showtabline)
    assert.equals(origin, vim.api.nvim_get_current_win())
    assert.same({ 3, 0 }, vim.api.nvim_win_get_cursor(origin))
    assert.is_false(vim.api.nvim_win_is_valid(win))
  end)

  it("shows the same lines in the box and leaves the window scrolled as it was", function()
    vim.o.laststatus = 2
    vim.o.showtabline = 2
    vim.cmd("silent only")
    local lines = {}
    for i = 1, 200 do
      lines[i] = "line " .. i
    end
    -- Twice: whether Neovim scrolls on its own here depends on the window it had open before.
    for _ = 1, 2 do
      vim.cmd("enew")
      vim.api.nvim_buf_set_lines(0, 0, -1, false, lines)
      vim.api.nvim_win_set_cursor(0, { 120, 3 })
      vim.cmd("normal! zt")
      vim.cmd.redraw()
      local before = vim.fn.winsaveview()
      zen.open()
      vim.cmd.redraw()
      assert.equals(before.topline, vim.fn.winsaveview().topline)
      zen.close()
      vim.cmd.redraw()
      assert.same(before, vim.fn.winsaveview())

      -- A cursor moved inside the box comes along; the text stays while it is in view.
      local win = zen.open()
      vim.api.nvim_win_set_cursor(win, { 123, 0 })
      zen.close()
      vim.cmd.redraw()
      assert.same({ 123, 0 }, vim.api.nvim_win_get_cursor(0))
      assert.equals(before.topline, vim.fn.winsaveview().topline)
    end
  end)

  it("restores when the zen window is closed any other way", function()
    vim.o.laststatus = 2
    open_buffer()
    local win = zen.open()
    vim.api.nvim_win_close(win, true)
    vim.wait(50, function()
      return not zen.is_open() and vim.o.laststatus == 2
    end)
    assert.is_false(zen.is_open())
    assert.equals(2, vim.o.laststatus)
  end)

  it("does not close a new session opened before the deferred teardown runs", function()
    vim.o.laststatus = 2
    open_buffer()
    local winA = zen.open()
    -- Close externally, matching :q/<C-w>c: WinClosed fires synchronously
    -- and schedules its own restore, but does not run it yet.
    vim.api.nvim_win_close(winA, true)
    -- Reopen before the event loop drains the scheduled teardown -- the
    -- stale callback used to re-read the shared module state and tear
    -- down whichever session was current by the time it finally ran.
    local winB = zen.open()
    assert.is_true(zen.is_open())
    assert.not_equals(winA, winB)
    -- No condition: wait out the full interval so the loop is actually
    -- processed and any pending vim.schedule callback gets to run.
    vim.wait(80)
    assert.is_true(zen.is_open(), "a stale scheduled teardown closed the new session")
    assert.equals(winB, zen.win())
  end)

  it("puts the frame back and leaves no backdrop when the zen window cannot open", function()
    open_buffer()
    vim.o.laststatus = 2
    vim.o.showtabline = 2
    local wins_before = #vim.api.nvim_list_wins()
    local real_open, real_notify = vim.api.nvim_open_win, vim.notify
    local calls, warned = 0, nil
    vim.api.nvim_open_win = function(...)
      calls = calls + 1
      if calls == 2 then
        error("E11: Invalid in command-line window")
      end
      return real_open(...)
    end
    vim.notify = function(msg)
      warned = msg
    end
    local ok, win = pcall(zen.open)
    vim.api.nvim_open_win, vim.notify = real_open, real_notify
    assert.is_true(ok, tostring(win))
    assert.is_nil(win)
    assert.is_false(zen.is_open())
    assert.equals(2, vim.o.laststatus)
    assert.equals(2, vim.o.showtabline)
    assert.equals(wins_before, #vim.api.nvim_list_wins(), "the backdrop is closed again")
    assert.is_truthy(warned and warned:find("E11", 1, true))
  end)

  it("closes the zen float too when nvim_open_win fails after opening it", function()
    -- nvim_open_win reports an error of an autocmd that ran on entering as its own, but the window
    -- is open and current by then (nvim 0.12.2: a throwing BufEnter on entering another buffer).
    -- The zen float shows the buffer it came from, where no autocmd made it throw in 0.12.2, so
    -- the call is replaced by one that opens the window and then fails the same way.
    local _, origin = open_buffer()
    vim.o.laststatus = 2
    local wins_before = #vim.api.nvim_list_wins()
    local real_open, real_notify = vim.api.nvim_open_win, vim.notify
    local calls, warned = 0, nil
    vim.api.nvim_open_win = function(...)
      calls = calls + 1
      local win = real_open(...)
      if calls == 2 then
        error('BufEnter Autocommands for "*": foreign plugin failed')
      end
      return win
    end
    vim.notify = function(msg)
      warned = msg
    end
    local ok, win = pcall(zen.open)
    vim.api.nvim_open_win, vim.notify = real_open, real_notify
    assert.is_true(ok, tostring(win))
    assert.is_nil(win)
    assert.is_false(zen.is_open())
    assert.equals(2, vim.o.laststatus)
    assert.equals(
      wins_before,
      #vim.api.nvim_list_wins(),
      "neither the backdrop nor the zen float is left open"
    )
    assert.equals(
      origin,
      vim.api.nvim_get_current_win(),
      "the cursor is back in the window it came from"
    )
    assert.is_truthy(warned and warned:find("foreign plugin failed", 1, true))
  end)

  it("toggles, and setup() changes the width live", function()
    open_buffer()
    assert.is_true(zen.toggle())
    assert.is_true(zen.is_open())
    zen.setup({ width = 0.5 })
    local wcfg = vim.api.nvim_win_get_config(zen.win())
    assert.equals(math.floor(vim.o.columns * 0.5 + 0.5), wcfg.width)
    assert.is_false(zen.toggle())
    assert.is_false(zen.is_open())
    zen.setup({ width = 120 })
  end)

  it("setup() starts from the defaults: an option left out of a later call is back", function()
    local on_open = function() end
    zen.setup({ width = 0.5, backdrop = 0.1, wo = { number = true }, on_open = on_open })
    assert.equals(0.5, zen.config().width)
    assert.is_true(zen.config().wo.number)
    zen.setup({ height = 0.8 })
    local c = zen.config()
    assert.equals(120, c.width, "width is back at its default")
    assert.equals(0.6, c.backdrop, "backdrop is back at its default")
    assert.is_false(c.wo.number, "a window option left out is back at its default")
    assert.is_nil(c.on_open, "a hook left out is gone")
    assert.equals(0.8, c.height, "the option of this call applies")
    zen.setup()
    assert.equals(1, zen.config().height)
  end)
end)

describe("ui.zen window options", function()
  it("takes a winhighlight from `wo`", function()
    zen.setup({ wo = { winhighlight = "Normal:Comment" } })
    local win = zen.open()
    local value = vim.wo[win].winhighlight
    zen.close()
    zen.setup()
    assert.equals("Normal:Comment", value)
  end)
end)

describe("ui.zen close and the origin window", function()
  after_each(function()
    zen.close()
    vim.cmd("silent! only")
    vim.cmd("silent! %bwipeout!")
  end)

  it("leaves a buffer alone that the origin window was given meanwhile", function()
    local origin = vim.api.nvim_get_current_win()
    zen.open()
    local other = vim.api.nvim_create_buf(true, false)
    vim.api.nvim_win_set_buf(origin, other)
    zen.close()
    assert.equals(other, vim.api.nvim_win_get_buf(origin))
  end)

  it("still follows a buffer switched inside the box", function()
    local origin = vim.api.nvim_get_current_win()
    zen.open()
    local other = vim.api.nvim_create_buf(true, false)
    vim.api.nvim_set_current_buf(other)
    zen.close()
    assert.equals(other, vim.api.nvim_win_get_buf(origin))
  end)
end)
