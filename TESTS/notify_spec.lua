-- See TESTS/config_spec.lua for what these suppressions cover and why.
---@diagnostic disable: need-check-nil, undefined-field, discard-returns

--- `ui.notify` -- the vim.notify seam, the toasts it opens, the history.

local notify = require("ui.notify")
local toast = require("ui.kit.toast")

describe("ui.notify", function()
  local original

  before_each(function()
    original = vim.notify
    notify.clear_history()
    toast.clear()
  end)

  after_each(function()
    notify.disable()
    vim.notify = original
    toast.clear()
    notify.setup({ min_level = vim.log.levels.INFO, history_size = 200 })
  end)

  it("is off by default and enable()/disable() swap vim.notify in and out", function()
    assert.is_false(notify.is_enabled())
    notify.enable()
    assert.is_true(notify.is_enabled())
    assert.equals(notify.handler, vim.notify)
    notify.disable()
    assert.is_false(notify.is_enabled())
    assert.equals(original, vim.notify)
  end)

  it("records every notification and toasts the ones at or above min_level", function()
    notify.enable()
    vim.notify("hello", vim.log.levels.INFO)
    vim.notify("careful", vim.log.levels.WARN, { title = "Disk" })
    vim.notify("noise", vim.log.levels.DEBUG)
    local h = notify.history()
    assert.equals(3, #h)
    assert.equals("hello", h[1].msg)
    assert.equals(vim.log.levels.WARN, h[2].level)
    assert.equals("Disk", h[2].title)
    assert.equals(2, toast.active())
  end)

  it("accepts string levels and non-string messages", function()
    notify.enable()
    vim.notify({ a = 1 }, "error")
    local h = notify.history()
    assert.equals(vim.log.levels.ERROR, h[1].level)
    assert.truthy(h[1].msg:find("a = 1"))
  end)

  it("drops a title that is not a string, so the history still renders", function()
    notify.enable()
    notify.handler("a", vim.log.levels.DEBUG, { title = true })
    notify.handler("b", vim.log.levels.DEBUG, { title = { "x" } })
    notify.handler("c", vim.log.levels.DEBUG, { title = "Plug" })
    local lines
    assert.has_no.errors(function()
      lines = notify.history_lines()
    end)
    assert.truthy(table.concat(lines, "\n"):find("Plug: c", 1, true))
  end)

  it("trims the history to history_size", function()
    notify.setup({ history_size = 3, min_level = vim.log.levels.ERROR })
    notify.enable()
    for i = 1, 5 do
      vim.notify("m" .. i)
    end
    local h = notify.history()
    assert.equals(3, #h)
    assert.equals("m3", h[1].msg)
    assert.equals(0, toast.active())
  end)

  it("renders the history newest first and opens it in a viewer", function()
    notify.enable()
    vim.notify("first")
    vim.notify("second\nline two", vim.log.levels.WARN)
    local lines = notify.history_lines()
    assert.truthy(lines[1]:find("WARN"))
    assert.truthy(lines[1]:find("second"))
    assert.truthy(lines[2]:find("line two"))
    assert.truthy(lines[3]:find("first"))
    local surf = notify.show_history()
    assert.is_not_nil(surf)
    assert.is_true(vim.api.nvim_win_is_valid(surf.winid))
    local shown = vim.api.nvim_buf_get_lines(surf.bufnr, 0, -1, false)
    assert.equals(#lines, #shown)
    surf:close()
  end)

  it("toggles", function()
    assert.is_true(notify.toggle())
    assert.is_false(notify.toggle())
    assert.equals(original, vim.notify)
  end)

  it("does not recurse without bound when showing a toast itself fails", function()
    notify.enable()
    local orig_open = toast.open
    local open_calls = 0
    -- Simulate a toast float that cannot be created (e.g. no room to open
    -- a window) reporting its own failure back through vim.notify -- the
    -- exact re-entrant path that used to recurse until the stack blew.
    toast.open = function(_)
      open_calls = open_calls + 1
      vim.notify("could not open a toast float", vim.log.levels.ERROR)
      return nil
    end
    local ok = pcall(vim.notify, "trigger", vim.log.levels.WARN)
    toast.open = orig_open
    assert.is_true(ok, "vim.notify must not raise even when show() itself fails")
    -- Exactly one nested attempt: the guard stops the second (re-entrant)
    -- call from trying to open its own toast.
    assert.equals(1, open_calls)
  end)

  it("keeps the true original handler across a foreign wrapper disable/enable cycle", function()
    notify.enable()
    local ours = vim.notify
    -- Another plugin wraps vim.notify after we enabled -- still calling
    -- through to us, which disable() cannot fully unhook from.
    local wrapper_calls = 0
    vim.notify = function(...)
      wrapper_calls = wrapper_calls + 1
      ours(...)
    end
    notify.disable()
    assert.is_false(notify.is_enabled())
    -- vim.notify was left as the wrapper (disable() could not restore
    -- through it), but the handler itself must now be inert: a call
    -- reaching M.handler through the wrapper must not grow the history.
    local before = #notify.history()
    vim.notify("still routed through the wrapper", vim.log.levels.INFO)
    assert.equals(1, wrapper_calls)
    assert.equals(before, #notify.history(), "disabled handler must not record")
    -- The true original (from before enable()) must still be recoverable.
    vim.notify = original
    notify.enable()
    notify.disable()
    assert.equals(original, vim.notify)
  end)
end)

-- A stand-in with the parts of noice.nvim that matter here: lua/noice/source/notify.lua swaps `vim.notify`,
-- lua/noice/health.lua checks it every second while noice runs, lua/noice/init.lua switches noice on and off.
describe("ui.notify beside noice.nvim", function()
  local MODULES = { "noice.config", "noice.source.notify" }
  local original, before, config, source, got

  ---What `health.check()` reports: nil while all is well.
  local function complaint()
    if config.is_running() and config.options.notify.enabled and vim.notify ~= source.notify then
      return "`vim.notify` has been overwritten by another plugin?"
    end
  end

  before_each(function()
    original, before, got = vim.notify, {}, { noice = {}, plain = {} }
    for _, name in ipairs(MODULES) do
      before[name] = package.loaded[name]
    end
    vim.notify = function(msg)
      got.plain[#got.plain + 1] = msg
    end
    local running = true
    config = {
      options = { notify = { enabled = true } },
      is_running = function()
        return running
      end,
    }
    source = {
      notify = function(msg)
        got.noice[#got.noice + 1] = msg
      end,
    }
    function source.enable()
      if vim.notify ~= source.notify then
        source._orig = vim.notify
        vim.notify = source.notify
      end
    end
    function source.disable()
      if source._orig then
        vim.notify = source._orig
        source._orig = nil
      end
    end
    ---`:Noice disable` and `:Noice enable`
    function config.switch(on)
      running = on
      if config.options.notify.enabled then
        source[on and "enable" or "disable"]()
      end
    end
    package.loaded["noice.config"], package.loaded["noice.source.notify"] = config, source
    source.enable()
    notify.clear_history()
    toast.clear()
  end)

  after_each(function()
    notify.disable()
    vim.notify = original
    for _, name in ipairs(MODULES) do
      package.loaded[name] = before[name]
    end
    toast.clear()
  end)

  it("gives noice nothing to complain about, and the messages back afterwards", function()
    assert.is_nil(complaint())
    notify.enable()
    assert.is_nil(complaint())
    vim.notify("as a toast", vim.log.levels.INFO)
    assert.equals(1, toast.active())
    assert.same({}, got.noice)
    notify.disable()
    assert.is_nil(complaint())
    assert.equals(source.notify, vim.notify)
    assert.is_true(config.options.notify.enabled)
    vim.notify("through noice", vim.log.levels.INFO)
    assert.same({ "through noice" }, got.noice)
  end)

  it("does so when a profiler has wrapped the handler in between", function()
    local handler = notify.handler
    notify.enable()
    notify.handler = function(...)
      return handler(...)
    end
    notify.disable()
    notify.handler = handler
    assert.equals(source.notify, vim.notify)
    assert.is_nil(complaint())
  end)

  it("stays quiet about a wrapper that disable() cannot take away", function()
    notify.enable()
    local ours = vim.notify
    vim.notify = function(...)
      return ours(...)
    end
    notify.disable()
    assert.is_nil(complaint())
    vim.notify("through both", vim.log.levels.INFO)
    assert.same({ "through both" }, got.noice)
  end)

  it("leaves no message to a noice that was switched off meanwhile", function()
    notify.enable()
    config.switch(false)
    notify.disable()
    vim.notify("said", vim.log.levels.INFO)
    assert.same({}, got.noice)
    assert.same({ "said" }, got.plain)
    config.switch(true)
    assert.equals(source.notify, vim.notify)
  end)

  it("leaves a noice alone that does not handle vim.notify or does not run", function()
    config.options.notify.enabled = false
    notify.enable()
    notify.disable()
    assert.is_false(config.options.notify.enabled)
    config.options.notify.enabled = true
    config.switch(false)
    notify.enable()
    assert.is_true(config.options.notify.enabled)
  end)
end)

describe("ui.notify history lines", function()
  local n = require("ui.notify")

  after_each(function()
    n.disable()
    n.clear_history()
  end)

  it("puts a title of several lines on one line, so the history opens", function()
    n.enable()
    n.handler("text", vim.log.levels.INFO, { title = "build\nstep" })
    local lines = n.history_lines()
    assert.equals(1, #lines)
    assert.is_truthy(lines[1]:find("build step: text", 1, true))
    local surf = n.show_history()
    assert.is_truthy(surf)
    surf:close()
  end)

  it("lines up the further lines under the first when the title has umlauts", function()
    n.enable()
    n.handler("eins\nzwei", vim.log.levels.INFO, { title = "Übergröße" })
    local lines = n.history_lines()
    local before = lines[1]:sub(1, lines[1]:find("eins", 1, true) - 1)
    assert.equals(vim.fn.strdisplaywidth(before), #lines[2]:match("^ *"))
  end)
end)
