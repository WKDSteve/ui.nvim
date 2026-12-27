-- See TESTS/config_spec.lua for what these suppressions cover and why.
---@diagnostic disable: need-check-nil, undefined-field, discard-returns

--- `ui.statusline.utils.clickable` (the generic click layer) and the three
--- modules built on it: `diagnostics_clickable`, `git_clickable`, `variant`.
--- No NvChad on the runtimepath -- same constraint as every other spec here.

local clickable = require("ui.statusline.utils.clickable")

describe("ui.statusline.utils.clickable", function()
  it("wraps non-empty output in the %id@UiSlClick@...%X protocol", function()
    local render, id = clickable.wrap(function()
      return "hello"
    end, {})

    assert.equals("%" .. id .. "@UiSlClick@hello%X", render())
  end)

  it("returns empty output unwrapped -- nothing to click on", function()
    local render = clickable.wrap(function()
      return ""
    end, { l = function() end })

    assert.equals("", render())
  end)

  it("hands out distinct, increasing ids across separate wrap() calls", function()
    local _, id1 = clickable.wrap(function()
      return "a"
    end, {})
    local _, id2 = clickable.wrap(function()
      return "b"
    end, {})

    assert.is_true(id2 > id1)
  end)

  it("registers the UiSlClick global Vimscript function", function()
    assert.equals(1, vim.fn.exists("*UiSlClick"))
  end)

  it("_dispatch calls the handler for the clicked button", function()
    local called_with = nil
    local id = clickable.register({
      l = function()
        called_with = "l"
      end,
      r = function()
        called_with = "r"
      end,
    })

    clickable._dispatch(id, "r")
    assert.equals("r", called_with)
  end)

  it("_dispatch is a no-op for an unregistered id", function()
    assert.has_no.errors(function()
      clickable._dispatch(999999, "l")
    end)
  end)

  it("_dispatch is a no-op for a button the handler table does not cover", function()
    local id = clickable.register({
      l = function()
        error("should not run")
      end,
    })

    assert.has_no.errors(function()
      clickable._dispatch(id, "r")
    end)
  end)

  it("_dispatch swallows a handler error rather than propagating it", function()
    local id = clickable.register({
      l = function()
        error("boom")
      end,
    })

    assert.has_no.errors(function()
      clickable._dispatch(id, "l")
    end)
  end)

  it("_dispatch treats a missing clicks argument as a single click", function()
    local called_with = nil
    local id = clickable.register({
      l = function()
        called_with = "l"
      end,
      dbl = function()
        called_with = "dbl"
      end,
    })

    clickable._dispatch(id, "l")
    assert.equals("l", called_with)
  end)

  it("_dispatch prefers 'dbl' over 'l' when clicks is 2 or more", function()
    local called_with = nil
    local id = clickable.register({
      l = function()
        called_with = "l"
      end,
      dbl = function()
        called_with = "dbl"
      end,
    })

    clickable._dispatch(id, "l", 2)
    assert.equals("dbl", called_with)
  end)

  it("_dispatch falls back to 'l' on a double click when no 'dbl' handler exists", function()
    local called_with = nil
    local id = clickable.register({
      l = function()
        called_with = "l"
      end,
    })

    clickable._dispatch(id, "l", 2)
    assert.equals("l", called_with)
  end)

  it("_dispatch never treats 'dbl' as a fallback for a double right click", function()
    -- `dbl` is specifically the double-LEFT-click convention (Neovim's own
    -- `<2-LeftMouse>`) -- a double right click has no native equivalent this
    -- protocol carries, so it must keep resolving against `r`, never `dbl`.
    local called_with = nil
    local id = clickable.register({
      r = function()
        called_with = "r"
      end,
      dbl = function()
        called_with = "dbl"
      end,
    })

    clickable._dispatch(id, "r", 2)
    assert.equals("r", called_with)
  end)
end)

describe("ui.statusline.modules.diagnostics_clickable", function()
  local diagnostics_clickable = require("ui.statusline.modules.diagnostics_clickable")

  it("renders empty on a buffer with no diagnostics", function()
    local buf = vim.api.nvim_create_buf(true, false)
    vim.api.nvim_set_current_buf(buf)

    assert.equals("", diagnostics_clickable())

    pcall(vim.api.nvim_buf_delete, buf, { force = true })
  end)

  it("wraps the diagnostics text in the click protocol once there is one", function()
    -- primitives.diagnostics() gates on `rawget(vim, "lsp")` -- ported
    -- verbatim from nvchad/stl/utils.lua, whose own author used it as a
    -- cheap "has anything in this session touched vim.lsp" proxy. `vim.lsp`
    -- is lazy-loaded via a metatable, so a bare headless run that never
    -- referenced it sees `rawget` come back nil -- touching it once here is
    -- what a normal editing session already does by the time a diagnostic
    -- exists at all.
    local _ = vim.lsp

    local buf = vim.api.nvim_create_buf(true, false)
    vim.api.nvim_set_current_buf(buf)
    vim.g.statusline_winid = vim.api.nvim_get_current_win()

    local ns = vim.api.nvim_create_namespace("statusline_clickable_spec")
    vim.diagnostic.set(ns, buf, {
      { lnum = 0, col = 0, message = "boom", severity = vim.diagnostic.severity.ERROR },
    })

    local out = diagnostics_clickable()

    vim.diagnostic.reset(ns, buf)
    vim.g.statusline_winid = nil
    pcall(vim.api.nvim_buf_delete, buf, { force = true })

    assert.is_true(out:find("@UiSlClick@", 1, true) ~= nil, out)
  end)

  it(
    "right click and double click both open ui.statusline.menu for 'diagnostics_clickable'",
    function()
      -- Neither button is claimed for this module's own purposes (only `l`
      -- is), so both fall to the generic "manage this module" menu -- wired
      -- directly in the module rather than through render.lua's generic wrap,
      -- since this module already carries its own click protocol.
      local _ = vim.lsp

      local buf = vim.api.nvim_create_buf(true, false)
      vim.api.nvim_set_current_buf(buf)
      vim.g.statusline_winid = vim.api.nvim_get_current_win()

      local ns = vim.api.nvim_create_namespace("statusline_clickable_spec_rdbl")
      vim.diagnostic.set(ns, buf, {
        { lnum = 0, col = 0, message = "boom", severity = vim.diagnostic.severity.ERROR },
      })

      local out = diagnostics_clickable()
      local id = tonumber(out:match("^%%(%d+)@UiSlClick@"))

      vim.diagnostic.reset(ns, buf)
      vim.g.statusline_winid = nil
      pcall(vim.api.nvim_buf_delete, buf, { force = true })

      assert.is_not_nil(id, out)

      local menu = require("ui.statusline.menu")
      local original_open = menu.open
      local opened_with = {}
      ---@diagnostic disable-next-line: duplicate-set-field
      menu.open = function(key)
        opened_with[#opened_with + 1] = key
      end

      clickable._dispatch(id, "r")
      clickable._dispatch(id, "l", 2)
      menu.open = original_open

      assert.same({ "diagnostics_clickable", "diagnostics_clickable" }, opened_with)
    end
  )
end)

describe("ui.statusline.modules.diagnostics_clickable, left click", function()
  local buf, ns, orig_deprecate, orig_jump, orig_config, warned, given

  before_each(function()
    orig_config = vim.diagnostic.config().jump
    warned, given = {}, {}
    orig_deprecate, orig_jump = vim.deprecate, vim.diagnostic.jump
    -- Test doubles, restored below.
    ---@diagnostic disable-next-line: duplicate-set-field
    vim.deprecate = function(name)
      warned[#warned + 1] = name
    end
    ---@diagnostic disable-next-line: duplicate-set-field
    vim.diagnostic.jump = function(opts)
      given[#given + 1] = vim.deepcopy(opts)
      return orig_jump(opts)
    end
    buf = vim.api.nvim_create_buf(true, false)
    vim.api.nvim_set_current_buf(buf)
    vim.api.nvim_buf_set_lines(buf, 0, -1, false, { "one", "two", "three", "four" })
    ns = vim.api.nvim_create_namespace("diag_jump_window_spec")
    local severity = vim.diagnostic.severity
    vim.diagnostic.set(ns, buf, {
      { lnum = 1, col = 0, message = "first message", severity = severity.ERROR },
      { lnum = 2, col = 0, message = "second message", severity = severity.WARN },
      { lnum = 3, col = 0, message = "third message", severity = severity.ERROR },
    })
    vim.api.nvim_win_set_cursor(0, { 1, 0 })
  end)

  after_each(function()
    vim.deprecate, vim.diagnostic.jump = orig_deprecate, orig_jump
    vim.diagnostic.config({ jump = orig_config })
    vim.diagnostic.reset(ns, buf)
    for _, w in ipairs(vim.api.nvim_list_wins()) do
      if vim.api.nvim_win_is_valid(w) and vim.api.nvim_win_get_config(w).relative ~= "" then
        vim.api.nvim_win_close(w, true)
      end
    end
    pcall(vim.api.nvim_buf_delete, buf, { force = true })
  end)

  ---The message windows on screen, as their first line that holds a message of this spec.
  ---@return string[]
  local function shown()
    local out = {}
    for _, w in ipairs(vim.api.nvim_list_wins()) do
      if vim.api.nvim_win_get_config(w).relative ~= "" then
        local lines = vim.api.nvim_buf_get_lines(vim.api.nvim_win_get_buf(w), 0, -1, false)
        out[#out + 1] = table.concat(lines, "\n"):match("%a+ message") or "?"
      end
    end
    return out
  end

  ---Run `fn` and give the scheduled window time to come.
  ---@param fn fun()
  ---@return string[] shown
  ---@return integer line of the cursor
  local function after(fn)
    fn()
    vim.wait(20)
    return shown(), vim.api.nvim_win_get_cursor(0)[1]
  end

  ---A left click on the segment as the statusline draws it.
  local function click()
    vim.g.statusline_winid = vim.api.nvim_get_current_win()
    local out = require("ui.statusline.modules.diagnostics_clickable")()
    vim.g.statusline_winid = nil
    clickable._dispatch(tonumber(out:match("^%%(%d+)@UiSlClick@")), "l", 1)
  end

  it("goes to the next diagnostic and shows its message", function()
    local windows, line = after(click)
    assert.same({ "first message" }, windows)
    assert.equals(2, line)
    windows, line = after(click)
    assert.same({ "second message" }, windows)
    assert.equals(3, line)
  end)

  it("jumps in the window whose statusline was clicked", function()
    local clicked = vim.api.nvim_get_current_win()
    vim.cmd("new")
    local other = vim.api.nvim_get_current_win()
    local orig_pos, orig_laststatus = vim.fn.getmousepos, vim.o.laststatus
    vim.o.laststatus = 2
    vim.fn.getmousepos = function()
      return { winid = clicked }
    end
    vim.g.statusline_winid = clicked
    local out = require("ui.statusline.modules.diagnostics_clickable")()
    vim.g.statusline_winid = nil
    clickable._dispatch(tonumber(out:match("^%%(%d+)@UiSlClick@")), "l", 1)
    vim.fn.getmousepos, vim.o.laststatus = orig_pos, orig_laststatus
    local line = vim.api.nvim_win_get_cursor(clicked)[1]
    vim.api.nvim_win_close(other, true)
    assert.equals(2, line)
  end)

  it("past the end of the file it starts over", function()
    vim.api.nvim_win_set_cursor(0, { 4, 0 })
    local windows, line = after(click)
    assert.same({ "first message" }, windows)
    assert.equals(2, line)
  end)

  -- `goto_next()` and the option `float` of its successor: Neovim warns about the one since 0.12, the other in 0.13
  it("uses nothing Neovim calls deprecated", function()
    after(click)
    assert.same({}, warned)
    assert.equals(1, #given)
    assert.is_nil(given[1].float)
  end)

  it("the user's own on_jump does not run next to it, one window stays", function()
    local own = 0
    vim.diagnostic.config({
      jump = {
        on_jump = function()
          own = own + 1
        end,
      },
    })
    local windows = after(click)
    assert.same({ "first message" }, windows)
    assert.equals(0, own)
  end)
end)

describe("ui.statusline.modules.git_clickable", function()
  -- Required once: `clickable.wrap` registers its handlers at require time,
  -- and the id that registration hands out never changes for this loaded
  -- module instance -- only what the handlers *do* depends on the mocks
  -- below. `require()` itself only ever returns one value regardless of how
  -- many its module chunk returns (Lua adjusts a require's result to one
  -- value -- see the reference manual's §6.3), so the id cannot come from a
  -- second return value the way `clickable.wrap` itself is tested above; it
  -- is parsed out of the rendered `%<id>@UiSlClick@...%X` text instead.
  local git_clickable = require("ui.statusline.modules.git_clickable")
  local real_system
  local click_id

  -- GS-15: this module now goes through `lib.nvim.git`, which spawns via
  -- `vim.system` (not `vim.fn.systemlist`) -- fake that instead, routing by
  -- the git subcommand, the same way `lib.nvim.git`'s own argv
  -- distinguishes a branch listing from a `current_branch`/`checkout` call.
  --
  -- Every click goes through `lib.nvim.git.run_async` now: the fake answers a
  -- callback on the next loop iteration, and a blocking `:wait()` RAISES (and
  -- is counted in `sync_waits`) -- a click that froze the editor on a git
  -- process again fails these specs (`testing perf`, sheet
  -- statusline.git-branch, measured ~400 ms of freezes per switch before).
  local sync_waits = 0

  ---The subcommand of a git argv: `lib.nvim.git` may put global options in front of it.
  ---@param cmd string[]
  ---@return string|nil
  local function subcommand(cmd)
    local i = 2
    while cmd[i] and cmd[i]:sub(1, 1) == "-" do
      i = i + ((cmd[i] == "-c" or cmd[i] == "-C") and 2 or 1)
    end
    return cmd[i]
  end

  ---@param routes table<string, {code: integer, stdout: string, stderr: string}>
  local function mock_system(routes)
    sync_waits = 0
    ---@diagnostic disable-next-line: duplicate-set-field
    vim.system = function(cmd, opts, cb)
      local route = routes[subcommand(cmd)] or { code = 1, stdout = "", stderr = "" }
      local res = vim.tbl_extend("force", { signal = 0 }, route)
      if cb then
        vim.schedule(function()
          -- `lib.nvim.cross.run_argv` collects stderr through a stream callback.
          if opts and type(opts.stderr) == "function" then
            if (res.stderr or "") ~= "" then
              opts.stderr(nil, res.stderr)
            end
            opts.stderr(nil, nil)
          end
          cb(res)
        end)
      end
      return {
        wait = function()
          sync_waits = sync_waits + 1
          error("git_clickable must not wait on " .. table.concat(cmd, " "))
        end,
        kill = function() end,
        is_closing = function()
          return true
        end,
      }
    end
  end

  ---@param cond fun(): any
  local function wait_for(cond)
    return vim.wait(2000, function()
      return cond() and true or false
    end, 5)
  end

  before_each(function()
    real_system = vim.system

    -- Fake gitsigns state so primitives.git() -- and therefore this
    -- module's wrapped render -- produces non-empty text. An empty render
    -- carries no click wrapper at all (see clickable.wrap's own doc
    -- comment on why), so there would be no id to parse.
    local buf = vim.api.nvim_get_current_buf()
    vim.b[buf].gitsigns_head = true
    vim.b[buf].gitsigns_status_dict = { head = "main" }
    vim.g.statusline_winid = vim.api.nvim_get_current_win()

    local out = git_clickable()
    click_id = tonumber(out:match("^%%(%d+)@UiSlClick@"))
    assert.is_not_nil(click_id, out)
  end)

  after_each(function()
    vim.system = real_system
    package.loaded["gitsuite.features.branch"] = nil
    local buf = vim.api.nvim_get_current_buf()
    vim.b[buf].gitsigns_head = nil
    vim.b[buf].gitsigns_status_dict = nil
    vim.g.statusline_winid = nil
  end)

  it(
    "left click opens vim.ui.select over the branch list when git succeeds "
      .. "(gitsuite.nvim not loaded)",
    function()
      mock_system({
        ["for-each-ref"] = { code = 0, stdout = "*main\n feature/x\n", stderr = "" },
      })

      local original_select = vim.ui.select
      local seen_items, seen_opts
      ---@diagnostic disable-next-line: duplicate-set-field
      vim.ui.select = function(items, opts, _on_choice)
        seen_items, seen_opts = items, opts
      end

      clickable._dispatch(click_id, "l")
      wait_for(function()
        return seen_items
      end)
      vim.ui.select = original_select

      assert.same({ "main", "feature/x" }, seen_items)
      assert.is_true(seen_opts.prompt:find("current: main", 1, true) ~= nil, seen_opts.prompt)
      assert.equals(0, sync_waits)
    end
  )

  it("choosing a branch runs git checkout asynchronously and reports git's stderr", function()
    mock_system({
      ["for-each-ref"] = { code = 0, stdout = "*main\n feature/x\n", stderr = "" },
      ["checkout"] = { code = 1, stdout = "", stderr = "error: would be overwritten\n" },
    })
    local original_select = vim.ui.select
    ---@diagnostic disable-next-line: duplicate-set-field
    vim.ui.select = function(_items, _opts, on_choice)
      on_choice("feature/x")
    end
    local original_notify = vim.notify
    local said
    ---@diagnostic disable-next-line: duplicate-set-field
    vim.notify = function(msg)
      said = tostring(msg)
    end

    clickable._dispatch(click_id, "l")
    wait_for(function()
      return said
    end)
    vim.ui.select = original_select
    vim.notify = original_notify

    assert.is_true((said or ""):find("git checkout feature/x failed", 1, true) ~= nil, said)
    assert.is_true((said or ""):find("would be overwritten", 1, true) ~= nil, said)
    assert.equals(0, sync_waits)
  end)

  it("only the newest of two quick left clicks opens a picker", function()
    mock_system({
      ["for-each-ref"] = { code = 0, stdout = "*main\n", stderr = "" },
    })
    local original_select = vim.ui.select
    local opened = 0
    ---@diagnostic disable-next-line: duplicate-set-field
    vim.ui.select = function()
      opened = opened + 1
    end

    clickable._dispatch(click_id, "l")
    clickable._dispatch(click_id, "l")
    wait_for(function()
      return opened > 0
    end)
    vim.wait(50)
    vim.ui.select = original_select

    assert.equals(1, opened)
  end)

  it("left click warns instead of opening a picker when there are no branches", function()
    mock_system({
      ["for-each-ref"] = { code = 0, stdout = "", stderr = "" },
    })

    local original_select = vim.ui.select
    local select_called = false
    ---@diagnostic disable-next-line: duplicate-set-field
    vim.ui.select = function()
      select_called = true
    end
    local original_notify = vim.notify
    local warned
    ---@diagnostic disable-next-line: duplicate-set-field
    vim.notify = function(msg)
      warned = tostring(msg)
    end

    assert.has_no.errors(function()
      clickable._dispatch(click_id, "l")
    end)
    wait_for(function()
      return warned
    end)
    vim.ui.select = original_select
    vim.notify = original_notify

    assert.is_false(select_called)
    assert.is_true((warned or ""):find("no commits yet", 1, true) ~= nil, warned)
    assert.equals(0, sync_waits)
  end)

  it(
    "left click delegates to gitsuite.features.branch.switch() when gitsuite.nvim is loaded",
    function()
      local switch_called = false
      package.loaded["gitsuite.features.branch"] = {
        switch = function()
          switch_called = true
        end,
      }

      local original_select = vim.ui.select
      local select_called = false
      ---@diagnostic disable-next-line: duplicate-set-field
      vim.ui.select = function()
        select_called = true
      end

      clickable._dispatch(click_id, "l")
      vim.ui.select = original_select

      assert.is_true(switch_called, "gitsuite.features.branch.switch() should have run")
      assert.is_false(select_called, "the bare vim.ui.select fallback must not also run")
    end
  )

  -- `ui.contextmenu`, not `lib.nvim.contextmenu`. This module was the last
  -- caller of the pre-migration copy anywhere in the fleet, which mattered
  -- for more than tidiness: the lib copy has no `set_enabled`, so
  -- `ui.setup({ menu = false })` did not reach this menu. The last
  -- assertion is the regression guard for that.
  it("right click opens a ui.contextmenu", function()
    mock_system({
      ["for-each-ref"] = { code = 0, stdout = "main\n", stderr = "" },
      ["symbolic-ref"] = { code = 0, stdout = "main\n", stderr = "" },
    })

    local contextmenu = require("ui.contextmenu")
    local original_open = contextmenu.open
    local opened_with = nil
    ---@diagnostic disable-next-line: duplicate-set-field
    contextmenu.open = function(items)
      opened_with = items
    end

    clickable._dispatch(click_id, "r")
    contextmenu.open = original_open

    assert.equals("table", type(opened_with))
    assert.is_true(#opened_with > 0)
  end)

  -- The menu needs the current branch only (for "Copy branch name"), and
  -- reads it from `.git/HEAD`: listing every branch, and later even
  -- `symbolic-ref` alone, was a blocking git per right click, seen by
  -- `testing perf` (sheet statusline.git-branch).
  it("right click starts no git process at all before the menu opens", function()
    mock_system({
      ["for-each-ref"] = { code = 0, stdout = "main\n", stderr = "" },
      ["symbolic-ref"] = { code = 0, stdout = "main\n", stderr = "" },
    })
    local mocked = vim.system
    local subcommands = {}
    ---@diagnostic disable-next-line: duplicate-set-field
    vim.system = function(cmd, opts, cb)
      subcommands[#subcommands + 1] = subcommand(cmd)
      return mocked(cmd, opts, cb)
    end

    local contextmenu = require("ui.contextmenu")
    local original_open = contextmenu.open
    local opened_with = nil
    ---@diagnostic disable-next-line: duplicate-set-field
    contextmenu.open = function(items)
      opened_with = items
    end

    clickable._dispatch(click_id, "r")
    contextmenu.open = original_open

    assert.equals("table", type(opened_with))
    assert.same({}, subcommands)
  end)

  it("right click names the branch from .git/HEAD, also through a worktree's .git file", function()
    local root = vim.fn.tempname()
    local gitdir = root .. "/real-gitdir"
    local top = root .. "/wt"
    vim.fn.mkdir(gitdir, "p")
    vim.fn.mkdir(top .. "/sub", "p")
    vim.fn.writefile({ "ref: refs/heads/topic/x" }, gitdir .. "/HEAD")
    vim.fn.writefile({ "gitdir: ../real-gitdir" }, top .. "/.git")
    local saved_cwd = vim.fn.getcwd()
    vim.cmd("lcd " .. vim.fn.fnameescape(top .. "/sub"))

    local contextmenu = require("ui.contextmenu")
    local original_open = contextmenu.open
    local opened_with
    ---@diagnostic disable-next-line: duplicate-set-field
    contextmenu.open = function(items)
      opened_with = items
    end
    local reg
    local original_setreg = vim.fn.setreg
    ---@diagnostic disable-next-line: duplicate-set-field
    vim.fn.setreg = function(_, value)
      reg = value
    end
    local original_notify = vim.notify
    vim.notify = function() end

    clickable._dispatch(click_id, "r")
    local copy
    for _, item in ipairs(opened_with or {}) do
      if item.name == "Copy branch name" then
        copy = item
      end
    end
    if copy then
      copy.cmd()
    end

    contextmenu.open = original_open
    vim.fn.setreg = original_setreg
    vim.notify = original_notify
    vim.cmd("lcd " .. vim.fn.fnameescape(saved_cwd))
    vim.fn.delete(root, "rf")

    assert.is_not_nil(copy, vim.inspect(opened_with))
    assert.equals("topic/x", reg)
  end)

  it("acts on the repository of the buffer when the cwd is another one", function()
    local top = vim.fs.normalize(vim.fn.tempname())
    vim.fn.mkdir(top .. "/.git", "p")
    vim.fn.writefile({ "ref: refs/heads/topic/z" }, top .. "/.git/HEAD")
    vim.b.gitsigns_status_dict = { head = "topic/z", root = top }

    local contextmenu = require("ui.contextmenu")
    local original_open, original_setreg = contextmenu.open, vim.fn.setreg
    local original_select, original_notify = vim.ui.select, vim.notify
    local items, reg, offered
    local argvs, said = {}, {}
    ---@diagnostic disable-next-line: duplicate-set-field
    contextmenu.open = function(list)
      items = list
    end
    ---@diagnostic disable-next-line: duplicate-set-field
    vim.fn.setreg = function(_, value)
      reg = value
    end
    ---@diagnostic disable-next-line: duplicate-set-field
    vim.ui.select = function(list, _, on_choice)
      offered = list
      on_choice("other")
    end
    vim.notify = function(msg)
      said[#said + 1] = msg
    end
    ---@diagnostic disable-next-line: duplicate-set-field
    vim.system = function(cmd, _, cb)
      argvs[#argvs + 1] = " " .. table.concat(cmd, " ") .. " "
      vim.schedule(function()
        cb({ code = 0, signal = 0, stdout = "*topic/z\n other\n", stderr = "" })
      end)
      return {
        kill = function() end,
        is_closing = function()
          return true
        end,
      }
    end
    -- gitsuite only knows the cwd: it must not be asked for this one.
    local delegated = false
    package.loaded["gitsuite.features.branch"] = {
      switch = function()
        delegated = true
      end,
    }

    clickable._dispatch(click_id, "r")
    for _, item in ipairs(items or {}) do
      if item.name == "Copy branch name" then
        item.cmd()
      end
    end
    clickable._dispatch(click_id, "l")
    wait_for(function()
      return #argvs == 2 and table.concat(said, "\n"):find("Switched", 1, true)
    end)

    contextmenu.open, vim.fn.setreg = original_open, original_setreg
    vim.ui.select, vim.notify = original_select, original_notify
    vim.fn.delete(top, "rf")

    assert.equals("topic/z", reg)
    assert.is_false(delegated)
    assert.same({ "topic/z", "other" }, offered)
    assert.equals(2, #argvs)
    for i, verb in ipairs({ " for-each-ref ", " checkout other " }) do
      assert.is_truthy(argvs[i]:find(" -C " .. top .. " ", 1, true), argvs[i])
      assert.is_truthy(argvs[i]:find(verb, 1, true), argvs[i])
    end
  end)

  it("does not take the repository around a worktree whose folder is gone", function()
    local outer = vim.fs.normalize(vim.fn.tempname())
    vim.fn.mkdir(outer .. "/.git", "p")
    vim.fn.writefile({ "ref: refs/heads/main" }, outer .. "/.git/HEAD")
    local gone = outer .. "/worktrees/gone"
    vim.b.gitsigns_status_dict = { head = "topic/gone", root = gone }

    local contextmenu = require("ui.contextmenu")
    local original_open, original_notify = contextmenu.open, vim.notify
    local items, argv
    ---@diagnostic disable-next-line: duplicate-set-field
    contextmenu.open = function(list)
      items = list
    end
    vim.notify = function() end
    ---@diagnostic disable-next-line: duplicate-set-field
    vim.system = function(cmd, _, cb)
      argv = " " .. table.concat(cmd, " ") .. " "
      vim.schedule(function()
        cb({ code = 128, signal = 0, stdout = "", stderr = "fatal: cannot change to it" })
      end)
      return {
        kill = function() end,
        is_closing = function()
          return true
        end,
      }
    end

    clickable._dispatch(click_id, "r")
    clickable._dispatch(click_id, "l")
    wait_for(function()
      return argv ~= nil
    end)

    contextmenu.open, vim.notify = original_open, original_notify
    vim.fn.delete(outer, "rf")

    local offered = vim.tbl_map(function(item)
      return item.name
    end, items or {})
    assert.is_true(vim.tbl_contains(offered, "Switch branch"))
    assert.is_false(vim.tbl_contains(offered, "Copy branch name"))
    assert.is_truthy(argv:find(" -C " .. gone .. " ", 1, true), argv)
  end)

  it("does not claim to have copied the branch name without a clipboard provider", function()
    local top = vim.fn.tempname()
    vim.fn.mkdir(top .. "/.git", "p")
    vim.fn.writefile({ "ref: refs/heads/topic/y" }, top .. "/.git/HEAD")
    local saved_cwd = vim.fn.getcwd()
    vim.cmd("lcd " .. vim.fn.fnameescape(top))

    local contextmenu = require("ui.contextmenu")
    local original_open, original_notify = contextmenu.open, vim.notify
    local original_has = vim.fn.has
    local copy
    local said = {}
    ---@diagnostic disable-next-line: duplicate-set-field
    contextmenu.open = function(items)
      for _, item in ipairs(items) do
        copy = item.name == "Copy branch name" and item or copy
      end
    end
    vim.notify = function(msg)
      said[#said + 1] = msg
    end
    ---@diagnostic disable-next-line: duplicate-set-field
    vim.fn.has = function(feature)
      return feature == "clipboard" and 0 or original_has(feature)
    end

    clickable._dispatch(click_id, "r")
    local ok, err = pcall(function()
      copy.cmd()
    end)

    contextmenu.open, vim.notify, vim.fn.has = original_open, original_notify, original_has
    vim.cmd("lcd " .. vim.fn.fnameescape(saved_cwd))
    vim.fn.delete(top, "rf")

    assert.is_true(ok, tostring(err))
    local text = table.concat(said, "\n")
    assert.is_nil(text:find("Copied", 1, true), text)
    assert.is_truthy(text:find("No clipboard provider", 1, true), text)
    assert.equals("topic/y", vim.fn.getreg('"'))
  end)

  it("right click honours ui.setup({ menu = false })", function()
    mock_system({
      ["for-each-ref"] = { code = 0, stdout = "main\n", stderr = "" },
      ["symbolic-ref"] = { code = 0, stdout = "main\n", stderr = "" },
    })

    local contextmenu = require("ui.contextmenu")
    local rendered = false
    local original_menu = require("ui.kit.menu").open
    ---@diagnostic disable-next-line: duplicate-set-field
    require("ui.kit.menu").open = function(...)
      rendered = true
      return original_menu(...)
    end

    contextmenu.set_enabled(false)
    clickable._dispatch(click_id, "r")
    contextmenu.set_enabled(true)
    require("ui.kit.menu").open = original_menu

    assert.is_false(rendered)
  end)

  it(
    "double click falls back to the same branch switcher as a plain left click -- "
      .. "no 'dbl' handler, deliberately: see the module's own doc comment on why "
      .. "wiring one there would have raced ui.statusline.menu against this picker",
    function()
      mock_system({
        ["for-each-ref"] = { code = 0, stdout = "*main\n", stderr = "" },
      })

      local menu = require("ui.statusline.menu")
      local original_menu_open = menu.open
      local menu_opened = false
      ---@diagnostic disable-next-line: duplicate-set-field
      menu.open = function()
        menu_opened = true
      end

      local original_select = vim.ui.select
      local select_called = false
      ---@diagnostic disable-next-line: duplicate-set-field
      vim.ui.select = function()
        select_called = true
      end

      clickable._dispatch(click_id, "l", 2)
      wait_for(function()
        return select_called
      end)

      menu.open = original_menu_open
      vim.ui.select = original_select

      assert.is_true(select_called)
      assert.is_false(menu_opened)
    end
  )

  -- ERR-11: "git succeeded but the repo is genuinely empty" and "git itself
  -- failed" used to collapse into the same warning. This section never
  -- installs `mock_system`, so it runs against a real `git` in a real temp
  -- directory -- what actually distinguishes the two cases (`git.in_git_repo`
  -- inside `select_and_checkout`, itself a second real process).
  describe("the two distinct 'no branches' cases (ERR-11)", function()
    ---@param dir string
    local function goto_dir(dir)
      local saved_cwd = vim.fn.getcwd()
      vim.cmd("lcd " .. vim.fn.fnameescape(dir))
      return saved_cwd
    end

    ---@return string
    local function capture_warning()
      local warned
      local original_notify = vim.notify
      ---@diagnostic disable-next-line: duplicate-set-field
      vim.notify = function(msg)
        warned = tostring(msg)
      end
      clickable._dispatch(click_id, "l")
      wait_for(function()
        return warned
      end)
      vim.notify = original_notify
      assert.is_not_nil(warned, "expected switch_branch() to warn")
      return warned
    end

    it("leaves a file alone that is called like a branch that is gone by now @spawn", function()
      local dir = vim.fn.tempname()
      vim.fn.mkdir(dir, "p")
      local function run(...)
        local argv = { "git", "-c", "user.name=t", "-c", "user.email=t@t", ... }
        local res = vim.system(argv, { cwd = dir, text = true }):wait()
        assert.equals(0, res.code, res.stderr)
        return vim.trim(res.stdout)
      end
      run("init", "-q", "-b", "main")
      vim.fn.writefile({ "committed" }, dir .. "/notes")
      run("add", "notes")
      run("commit", "-q", "-m", "one")
      run("branch", "notes")
      run("branch", "other")
      vim.fn.writefile({ "changed" }, dir .. "/notes")

      ---@param name string
      ---@param before fun()
      ---@return string said
      local function choose(name, before)
        local original_select, original_notify = vim.ui.select, vim.notify
        local said
        ---@diagnostic disable-next-line: duplicate-set-field
        vim.ui.select = function(_items, _opts, on_choice)
          before()
          on_choice(name)
        end
        ---@diagnostic disable-next-line: duplicate-set-field
        vim.notify = function(msg)
          said = tostring(msg)
        end
        clickable._dispatch(click_id, "l")
        wait_for(function()
          return said
        end)
        vim.ui.select, vim.notify = original_select, original_notify
        return said or ""
      end

      local saved_cwd = goto_dir(dir)
      local ok, err = pcall(function()
        local said = choose("notes", function()
          run("branch", "-D", "notes")
        end)
        assert.same({ "changed" }, vim.fn.readfile(dir .. "/notes"))
        assert.is_truthy(said:find("git checkout notes failed", 1, true), said)

        said = choose("other", function() end)
        assert.is_truthy(said:find("Switched to branch other", 1, true), said)
        assert.equals("other", run("branch", "--show-current"))
        assert.same({ "changed" }, vim.fn.readfile(dir .. "/notes"))
      end)
      vim.cmd("lcd " .. vim.fn.fnameescape(saved_cwd))
      vim.fn.delete(dir, "rf")
      assert(ok, err)
    end)

    it("warns 'no commits yet' when git succeeds on a genuinely empty repo", function()
      local dir = vim.fn.tempname()
      vim.fn.mkdir(dir, "p")
      vim.fn.system({ "git", "init", dir })

      local saved_cwd = goto_dir(dir)
      local warned = capture_warning()
      vim.cmd("lcd " .. vim.fn.fnameescape(saved_cwd))
      vim.fn.delete(dir, "rf")

      assert.is_true(warned:find("no commits yet", 1, true) ~= nil, warned)
    end)

    it("warns with the underlying git error text when the git command itself fails", function()
      local dir = vim.fn.tempname()
      vim.fn.mkdir(dir, "p") -- a real directory, deliberately not a git repo

      local saved_cwd = goto_dir(dir)
      local warned = capture_warning()
      vim.cmd("lcd " .. vim.fn.fnameescape(saved_cwd))
      vim.fn.delete(dir, "rf")

      assert.is_true(warned:find("not a git repo", 1, true) ~= nil, warned)
      -- The real defect this closes: the two "empty" cases used to be
      -- indistinguishable from one another.
      assert.is_nil(warned:find("no commits yet", 1, true), warned)
    end)
  end)
end)

describe("ui.statusline.modules.variant", function()
  -- Same one-require, parse-the-id-from-render() reasoning as
  -- ui.statusline.modules.git_clickable above -- `render()` here is never
  -- empty (it always has at least "?" to show), so every test can rely on
  -- the id being present without first faking any state.
  local variant_module = require("ui.statusline.modules.variant")
  local click_id = tonumber((variant_module()):match("^%%(%d+)@UiSlClick@"))

  before_each(function()
    require("ui").setup({ all = true })
  end)

  it("has parsed a real click id out of its own render", function()
    assert.is_not_nil(click_id)
  end)

  it("renders the active variant's name", function()
    vim.cmd("UI variant minimal")
    assert.is_true(variant_module():find("minimal", 1, true) ~= nil)
  end)

  it("left click opens vim.ui.select over the registered variants", function()
    local original_select = vim.ui.select
    local seen_items
    ---@diagnostic disable-next-line: duplicate-set-field
    vim.ui.select = function(items, _opts, _on_choice)
      seen_items = items
    end

    clickable._dispatch(click_id, "l")
    vim.ui.select = original_select

    for _, expected in ipairs({ "default", "minimal", "lsp", "blocks" }) do
      assert.is_true(vim.tbl_contains(seen_items, expected), ("missing %q"):format(expected))
    end
  end)

  it("choosing a variant from the quick-switch runs :UI variant <name>", function()
    vim.cmd("UI variant default")

    local original_select = vim.ui.select
    ---@diagnostic disable-next-line: duplicate-set-field
    vim.ui.select = function(_items, _opts, on_choice)
      on_choice("minimal")
    end

    clickable._dispatch(click_id, "l")
    vim.ui.select = original_select

    assert.equals("minimal", require("ui.config").get_variant())
  end)

  it("right click opens ui.statusline.menu for 'variant'", function()
    local menu = require("ui.statusline.menu")
    local original_open = menu.open
    local opened_with = nil
    ---@diagnostic disable-next-line: duplicate-set-field
    menu.open = function(key)
      opened_with = key
    end

    clickable._dispatch(click_id, "r")
    menu.open = original_open

    assert.equals("variant", opened_with)
  end)

  it(
    "double click falls back to the same quick-switch as a plain left click -- "
      .. "no 'dbl' handler, deliberately: see the module's own doc comment on why "
      .. "wiring one there would have raced ui.statusline.menu against this picker",
    function()
      local menu = require("ui.statusline.menu")
      local original_menu_open = menu.open
      local menu_opened = false
      ---@diagnostic disable-next-line: duplicate-set-field
      menu.open = function()
        menu_opened = true
      end

      local original_select = vim.ui.select
      local select_called = false
      ---@diagnostic disable-next-line: duplicate-set-field
      vim.ui.select = function()
        select_called = true
      end

      clickable._dispatch(click_id, "l", 2)

      menu.open = original_menu_open
      vim.ui.select = original_select

      assert.is_true(select_called)
      assert.is_false(menu_opened)
    end
  )
end)
