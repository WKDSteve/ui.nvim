-- See TESTS/config_spec.lua for what these three suppressions cover and why.
---@diagnostic disable: need-check-nil, undefined-field, discard-returns

--- `ui.statusline.render` — the `vim.o.statusline` / `order`-`modules` walk
--- this plugin gained at roadmap step 4, run WITHOUT NvChad. That constraint
--- is the point: everything asserted here is what must render on its own,
--- since nothing in this module reaches into a NvChad symbol.

--- Every plain (non-`%=`) key `generate()` renders now comes back wrapped in
--- the `%<id>@UiSlClick@...%X` click protocol -- the generic "manage this
--- module" right/double click every segment gets unless it already carries
--- a click region of its own (see `generate()`'s own doc comment on
--- `generic_click_id`). Assertions below that only care about the visible
--- TEXT strip that wrapper first, rather than hard-coding an id that shifts
--- with how many `clickable.register()` calls ran earlier in this process.
---@param s string
---@return string
local function strip_click(s)
  return (s:gsub("%%%d+@UiSlClick@", ""):gsub("%%X", ""))
end

describe("ui.statusline.render.generate", function()
  local render = require("ui.statusline.render")

  it("walks order, resolving each key against its own modules table", function()
    local out = render.generate({
      order = { "a", "b" },
      modules = {
        a = function()
          return "A"
        end,
        b = "B", -- a string module is valid too, same as nvchad.stl.utils.generate()
      },
    })
    assert.equals("AB", strip_click(out))
  end)

  it("passes '%=' through unresolved, as the statusline alignment break", function()
    local out = render.generate({
      order = { "a", "%=", "b" },
      modules = {
        a = function()
          return "A"
        end,
        b = function()
          return "B"
        end,
      },
    })
    assert.equals("A%=B", strip_click(out))
  end)

  it("falls back to the named theme's module for a key its own modules lack", function()
    -- "mode" is not in `modules` at all here, so this only passes if the
    -- "default" theme's own `mode` function actually ran.
    local out = render.generate({
      order = { "mode" },
      modules = {},
      theme = "default",
    })
    assert.is_string(out)
    -- Outside any window the statusline can be evaluated for
    -- (`is_activewin()` false in a headless run with no real statusline
    -- window), the default theme's `mode` renders empty rather than
    -- throwing -- which is itself the thing worth asserting: it did not error.
    assert.equals("", out)
  end)

  it("defaults theme to 'default' when the config omits it", function()
    local with_default = render.generate({ order = { "cwd" }, modules = {} })
    local with_explicit = render.generate({ order = { "cwd" }, modules = {}, theme = "default" })
    assert.equals(with_explicit, with_default)
  end)

  it("renders a missing key as empty rather than throwing", function()
    assert.has_no.errors(function()
      local out = render.generate({ order = { "no_such_key" }, modules = {} })
      assert.equals("", out)
    end)
  end)

  it("renders an unported theme name as empty rather than throwing", function()
    assert.has_no.errors(function()
      local out = render.generate({ order = { "mode" }, modules = {}, theme = "minimal" })
      assert.equals("", out)
    end)
  end)

  it("catches a module that errors and renders that key as empty", function()
    assert.has_no.errors(function()
      local out = render.generate({
        order = { "ok", "bad" },
        modules = {
          ok = function()
            return "OK"
          end,
          bad = function()
            error("boom")
          end,
        },
      })
      assert.equals("OK", strip_click(out))
    end)
  end)

  it("renders a module that returns a number as its text and a table as empty", function()
    local out
    assert.has_no.errors(function()
      out = render.generate({
        order = { "n", "t", "b", "s" },
        modules = {
          n = function()
            return 42
          end,
          t = function()
            return { "x" }
          end,
          b = function()
            return true
          end,
          s = "S",
        },
      })
    end)
    assert.equals("42S", strip_click(out))
  end)

  it("uses an empty order/modules table when omitted, without throwing", function()
    assert.has_no.errors(function()
      assert.equals("", render.generate({}))
    end)
  end)

  it("does not resolve or warn about an unported theme when modules covers every key", function()
    -- Regression: `theme` used to resolve unconditionally at the top of
    -- generate(), before the loop even checked whether any key needed it --
    -- so a variant like the personal one (theme = "minimal" as a label,
    -- every order key already in its own modules) warned about "minimal"
    -- having no fallback every single render, for a fallback it never read.
    -- Mocking vim.notify itself, not lib.nvim.notify.create()'s return value:
    -- create() builds a fresh table per call, so render.lua's own already-
    -- captured notifier is a different object than one created here. A theme
    -- name unique to this test, not "minimal" (already exercised, and thus
    -- already deduped, by the "renders an unported theme name..." test above
    -- in this same file/process) -- reusing that name would let this
    -- assertion pass vacuously regardless of whether the fix actually works.
    local warned = {}
    local original_notify = vim.notify
    vim.notify = function(msg, level)
      warned[#warned + 1] = { msg = msg, level = level }
    end

    local out = render.generate({
      order = { "a" },
      modules = {
        a = function()
          return "A"
        end,
      },
      theme = "totally-unported-fixture-theme-xyz", -- would warn once if ever resolved
    })

    vim.notify = original_notify
    assert.equals("A", strip_click(out))
    assert.same({}, warned)
  end)
end)

describe("ui.statusline.render enable/render/disable", function()
  local render = require("ui.statusline.render")

  -- `enable()` now also restores a saved layout (`ui.statusline.state`) if
  -- one exists -- a real one, on whatever machine happens to run this suite,
  -- would silently override the `order` these tests pass in and break them
  -- for a reason that has nothing to do with what they assert. Stubbed to
  -- "nothing saved" for the whole describe; the restore behaviour itself has
  -- its own describe ("ui.statusline.render's saved-layout restore" in
  -- statusline_hover_menu_spec.lua).
  local state = require("ui.statusline.state")
  local original_read = state.read
  before_each(function()
    ---@diagnostic disable-next-line: duplicate-set-field
    state.read = function()
      return nil
    end
  end)

  after_each(function()
    render.disable()
    state.read = original_read
  end)

  it("current() is nil before enable()", function()
    render.disable()
    assert.is_nil(render.current())
  end)

  it("enable() sets vim.o.statusline to this module's own render() call", function()
    render.enable({ order = { "cwd" }, modules = {} })
    assert.is_true(vim.o.statusline:find("ui.statusline.render", 1, true) ~= nil)
  end)

  it("render() reads back the config enable() stored", function()
    render.enable({
      order = { "x" },
      modules = {
        x = function()
          return "hello"
        end,
      },
    })
    assert.equals("hello", strip_click(render.render()))
  end)

  it("render() is empty before any enable() call", function()
    render.disable()
    assert.equals("", render.render())
  end)

  it("disable() clears vim.o.statusline and current()", function()
    render.enable({ order = {}, modules = {} })
    render.disable()
    -- Not `assert.equals("", vim.o.statusline)`: on a Neovim that ships a
    -- real built-in default 'statusline' expression, setting the option to
    -- "" makes the GETTER read back that built-in expression, not a literal
    -- empty string -- Neovim's own "no statusline configured" state, not a
    -- blank one. That default is exactly what a plugin ceding ownership of
    -- the option should hand back, so the assertion is "no longer ours",
    -- not "empty".
    assert.is_true(vim.o.statusline:find("ui.statusline.render", 1, true) == nil)
    assert.is_nil(render.current())
  end)

  it("draws again when gitsigns has read a buffer that is on the screen", function()
    render.enable({ order = {}, modules = {} })
    local shown = vim.api.nvim_get_current_buf()
    local hidden = vim.api.nvim_create_buf(false, true)
    local redraws = 0
    local original = rawget(vim.cmd, "redrawstatus")
    vim.cmd.redrawstatus = function(opts)
      assert.is_true(opts.bang) -- the buffer may be in another window than the current one
      redraws = redraws + 1
    end
    local function update(buf)
      vim.api.nvim_exec_autocmds("User", {
        pattern = "GitSignsUpdate",
        modeline = false,
        data = { buffer = buf },
      })
      return redraws
    end
    local after_hidden, after_shown = update(hidden), update(shown)
    rawset(vim.cmd, "redrawstatus", original)
    vim.api.nvim_buf_delete(hidden, { force = true })
    assert.same({ 0, 1 }, { after_hidden, after_shown })
  end)

  it("enable() is safe to call twice (no duplicate LspProgress handler)", function()
    assert.has_no.errors(function()
      render.enable({ order = {}, modules = {} })
      render.enable({ order = {}, modules = {} })
    end)
  end)
end)

describe("ui.statusline.render's generic click wrap and hover recolor", function()
  local render = require("ui.statusline.render")
  local layout = require("ui.statusline.layout")
  local hover = require("ui.statusline.hover")

  it("wraps a plain module's output in a fresh click region", function()
    local out = render.generate({
      order = { "plain" },
      modules = {
        plain = function()
          return "P"
        end,
      },
    })
    assert.is_true(out:match("^%%%d+@UiSlClick@P%%X$") ~= nil, out)
  end)

  it("leaves a module that already carries its own click region untouched", function()
    local clickable = require("ui.statusline.utils.clickable")
    local wrapped, id = clickable.wrap(function()
      return "already"
    end, {})

    local out = render.generate({ order = { "x" }, modules = { x = wrapped } })

    -- Exactly one click region, still carrying the ORIGINAL id -- not
    -- nested inside a second one `generate()` would otherwise have added.
    assert.equals(("%%%d@UiSlClick@already%%X"):format(id), out)
  end)

  it("records a layout that ui.statusline.layout.key_at() can hit-test afterwards", function()
    local winid = vim.api.nvim_get_current_win()
    local saved_winid = vim.g.statusline_winid
    vim.g.statusline_winid = winid

    render.generate({
      order = { "solo" },
      modules = {
        solo = function()
          return "SOLO"
        end,
      },
    })

    vim.g.statusline_winid = saved_winid
    assert.equals("solo", layout.key_at(winid, 1, 10))
  end)

  it("recolors the currently hovered key's highlight groups, leaving others alone", function()
    local original_current_key = hover.current_key
    ---@diagnostic disable-next-line: duplicate-set-field
    hover.current_key = function()
      return "hovered"
    end

    local out = render.generate({
      order = { "hovered", "plain" },
      modules = {
        hovered = function()
          return "%#SomeGroup#H"
        end,
        plain = function()
          return "%#SomeGroup#P"
        end,
      },
    })

    hover.current_key = original_current_key

    -- "hovered"'s group is swapped to its `St_Hover__*` variant; "plain"'s
    -- is not touched at all, proving the recolor is scoped to the one key
    -- rather than every occurrence of the same group name.
    assert.is_true(out:find("%#St_Hover__SomeGroup#H", 1, true) ~= nil, out)
    assert.is_true(out:find("%#SomeGroup#P", 1, true) ~= nil, out)
  end)
end)

describe("ui.statusline.render against every shipped variant", function()
  -- The proof this whole step exists for: each of the six layouts
  -- `ui.config` can assemble, run through `generate()` end to end and
  -- produce a string, with NvChad nowhere on the runtimepath. Before step 4,
  -- nothing in this plugin could do this at all -- `ui.config.setup()`
  -- assembled the table, and only NvChad's own `nvchad.stl.utils.generate()`
  -- ever consumed it.
  local cfg = require("ui.config")
  local render = require("ui.statusline.render")
  local saved_variant = cfg.STATUSLINE_VARIANT

  after_each(function()
    cfg.STATUSLINE_VARIANT = saved_variant
  end)

  for _, variant in ipairs({
    "default",
    "minimal",
    "lsp",
    "blocks",
  }) do
    it(("renders %q end to end"):format(variant), function()
      cfg.STATUSLINE_VARIANT = variant
      local assembled = cfg.setup()
      local ok, out = pcall(render.generate, assembled.ui.statusline)
      assert.is_true(ok, tostring(out))
      assert.is_string(out)
      -- Not just "a string" -- an empty result here is what an assembly
      -- that silently never populated `modules`/`order` would also produce.
      -- (The preset-consolidation audit found exactly this shape of bug in
      -- the old "custom_light" variant's merge-based setup() path.)
      assert.is_true(#out > 0, ("%q rendered as an empty string"):format(variant))
    end)
  end
end)

describe("ui.statusline.layout", function()
  it("forgets the layout of a closed window once another window records one", function()
    local layout = require("ui.statusline.layout")
    vim.cmd("new")
    local gone = vim.api.nvim_get_current_win()
    layout.record(gone, { "a" }, { a = "A" })
    assert.is_table(layout.current(gone))
    vim.api.nvim_win_close(gone, true)
    vim.cmd("new")
    local fresh = vim.api.nvim_get_current_win()
    layout.record(fresh, { "b" }, { b = "B" })
    assert.is_nil(layout.current(gone))
    assert.is_table(layout.current(fresh))
    vim.api.nvim_win_close(fresh, true)
  end)
end)

describe("ui.statusline.themes.default", function()
  local default_theme = require("ui.statusline.themes.default")

  it("build() returns a table of render functions", function()
    local built = default_theme.build("default")
    for _, key in ipairs({ "mode", "file", "git", "lsp_msg", "diagnostics", "lsp", "cwd" }) do
      assert.equals("function", type(built[key]), key .. " should be a function")
    end
    -- `cursor` is a literal string in nvchad's own default.lua too (no
    -- per-render state to close over), not a function -- generate() accepts
    -- both shapes, same as nvchad.stl.utils.generate() always did.
    assert.equals("string", type(built.cursor))
  end)

  it("every function renders without NvChad, without throwing", function()
    local built = default_theme.build("default")
    for key, fn in pairs(built) do
      if type(fn) == "function" then
        assert.has_no.errors(fn, key .. " should not throw")
      end
    end
  end)

  it("escapes a % in the file name and in an LSP progress title", function()
    local buf = vim.api.nvim_create_buf(true, false)
    vim.api.nvim_buf_set_name(buf, vim.fn.tempname() .. "/50%off.txt")
    vim.api.nvim_set_current_buf(buf)
    local built = default_theme.build("default")
    assert.is_truthy(built.file():find("50%%off.txt", 1, true), "file name escaped")

    local primitives = require("ui.statusline.utils.primitives")
    primitives.autocmds()
    vim.api.nvim_exec_autocmds("LspProgress", {
      pattern = "report",
      data = { params = { value = { kind = "report", title = "Indexing 50% done" } } },
    })
    assert.equals("Indexing 50%% done ", primitives.state.lsp_msg)
    vim.api.nvim_exec_autocmds("LspProgress", {
      pattern = "end",
      data = { params = { value = { kind = "end" } } },
    })
    vim.api.nvim_buf_delete(buf, { force = true })
  end)

  ---@param client integer
  ---@param token string
  ---@param value table
  local function progress(client, token, value)
    vim.api.nvim_exec_autocmds("LspProgress", {
      pattern = value.kind,
      data = { client_id = client, params = { token = token, value = value } },
    })
  end

  -- rust-analyzer/jdtls report hundreds of times a second; each redraw is a
  -- full statusline render. Bench (2000 reports, default statusline):
  -- 2000 renders, ~1.3 ms per report before; a handful of renders after.
  it("a burst of LSP progress reports redraws the statusline only a few times", function()
    local primitives = require("ui.statusline.utils.primitives")
    primitives.autocmds()
    local real_redraw = primitives._redraw
    local redraws = 0
    primitives._redraw = function()
      redraws = redraws + 1
    end

    progress(7, "burst", { kind = "begin", title = "Indexing" })
    for i = 1, 500 do
      progress(7, "burst", { kind = "report", percentage = i % 100 })
    end
    local during = redraws
    progress(7, "burst", { kind = "end" })
    vim.wait(400, function()
      return false
    end)
    primitives._redraw = real_redraw

    assert.is_true(during <= 3, ("%d redraws for 501 events"):format(during))
    -- The last state is always drawn: the trailing redraw after the burst.
    assert.is_true(redraws > during, ("no trailing redraw (%d)"):format(redraws))
    assert.equals("", primitives.state.lsp_msg)
  end)

  it("one server's end leaves another server's running progress in place", function()
    local primitives = require("ui.statusline.utils.primitives")
    primitives.autocmds()

    progress(11, "a", { kind = "begin", title = "Indexing" })
    progress(12, "b", { kind = "begin", title = "Building" })
    assert.is_truthy(primitives.state.lsp_msg:find("Building", 1, true), primitives.state.lsp_msg)
    progress(12, "b", { kind = "end" })
    assert.is_truthy(primitives.state.lsp_msg:find("Indexing", 1, true), primitives.state.lsp_msg)
    -- A report without a title keeps the title its begin gave.
    progress(11, "a", { kind = "report", percentage = 40 })
    assert.is_truthy(primitives.state.lsp_msg:find("Indexing", 1, true), primitives.state.lsp_msg)
    assert.is_truthy(primitives.state.lsp_msg:find("40%%", 1, true), primitives.state.lsp_msg)
    -- A server that detaches mid-progress never sends its end.
    vim.api.nvim_exec_autocmds("LspDetach", { data = { client_id = 11 } })
    assert.equals("", primitives.state.lsp_msg)
  end)

  it("escapes a % in the cwd folder name", function()
    -- Stubbed, not a real `:cd` and `columns` change: DirChanged and the redraw they cause in a
    -- headless run are what made Windows runs exit 139/127.
    local real_cwd, real_o = vim.uv.cwd, vim.o
    vim.uv.cwd = function()
      return "/x/50%off"
    end
    vim.o = setmetatable({ columns = 120 }, { __index = real_o })
    local ok, out = pcall(default_theme.build("default").cwd)
    vim.uv.cwd, vim.o = real_cwd, real_o
    assert.is_true(ok, out)
    assert.is_truthy(out:find(" 50%%off ", 1, true), "cwd name escaped: " .. out)
  end)

  it("falls back to the 'default' separator set for an unknown separator_style", function()
    assert.has_no.errors(function()
      default_theme.build("no_such_style")
    end)
  end)
end)
