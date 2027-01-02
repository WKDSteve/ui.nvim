---@diagnostic disable: need-check-nil, undefined-field, discard-returns

--- The lists of `:UI` (`themes`, `variants`, `tabline-styles`, `kit-presets`, `modules`) open in a window.
--- They used to be a message, and a toast cuts a message after about ten lines: of 35 colorschemes ten were
--- named, and the active one was not among them.

describe("the lists of :UI open in a window", function()
  pcall(function()
    require("ui.bindings.usrcmds").setup()
  end)

  local columns, lines = vim.o.columns, vim.o.lines
  local notified, original_notify
  local restore = {} ---@type fun()[]

  ---Replace `tbl[key]` until the end of the case.
  ---@param tbl table
  ---@param key string
  ---@param value any
  local function swap(tbl, key, value)
    local before = tbl[key]
    tbl[key] = value
    restore[#restore + 1] = function()
      tbl[key] = before
    end
  end

  ---The text of the focused float; an error when the focus is not in one.
  ---@return string[]
  local function float_lines()
    local cfg = vim.api.nvim_win_get_config(0)
    assert.are_not.equal("", cfg.relative, "the focus is not in a float")
    return vim.api.nvim_buf_get_lines(0, 0, -1, false)
  end

  ---@param prefix string
  ---@param count integer
  ---@return string[]
  local function names(prefix, count)
    local out = {}
    for i = 1, count do
      out[i] = ("%s%02d"):format(prefix, i)
    end
    return out
  end

  ---Every name has its line, the active one is marked, has the cursor and is on the screen.
  ---@param all string[]
  ---@param active string
  ---@param mark string
  local function shows(all, active, mark)
    local got = float_lines()
    for _, name in ipairs(all) do
      local want = (name == active and mark or "  ") .. name
      assert.is_true(vim.tbl_contains(got, want), ("no line %q"):format(want))
    end
    assert.are.equal(mark .. active, vim.api.nvim_get_current_line())
    local row = vim.fn.line(".")
    assert.is_true(
      vim.fn.line("w0") <= row and row <= vim.fn.line("w$"),
      "the active one is not visible"
    )
    assert.is_true(vim.api.nvim_win_get_height(0) <= vim.o.lines - 2, "taller than the screen")
    assert.are.same({}, notified)
  end

  before_each(function()
    vim.o.columns, vim.o.lines = 120, 30
    notified, original_notify = {}, vim.notify
    vim.notify = function(msg)
      notified[#notified + 1] = tostring(msg)
    end
  end)

  after_each(function()
    vim.notify = original_notify
    for i = #restore, 1, -1 do
      restore[i]()
    end
    restore = {}
    vim.cmd("silent! fclose!")
    vim.o.columns, vim.o.lines = columns, lines
  end)

  it(":UI themes: all of 60, the active one far down", function()
    local theme = require("ui.bindings.usrcmds.themes")
    local all = names("scheme", 60)
    swap(theme, "list_themes", function()
      return all
    end)
    swap(theme, "get_current_theme", function()
      return "scheme52"
    end)
    vim.cmd("UI themes")
    shows(all, "scheme52", "✓ ")
  end)

  it(":UI themes without an active one starts at the top", function()
    local theme = require("ui.bindings.usrcmds.themes")
    swap(theme, "list_themes", function()
      return names("scheme", 60)
    end)
    swap(theme, "get_current_theme", function() end)
    vim.cmd("UI themes")
    assert.are.equal("Available themes (60):", float_lines()[1])
    assert.are.equal(1, vim.fn.line("w0"))
  end)

  it(":UI variants", function()
    local all = names("variant", 25)
    swap(require("ui.config.variants"), "list", function()
      return all
    end)
    swap(require("ui.config"), "get_variant", function()
      return "variant21"
    end)
    vim.cmd("UI variants")
    shows(all, "variant21", "✓ ")
  end)

  it(":UI tabline-styles", function()
    local all = names("style", 25)
    swap(require("ui.tabline.styles"), "list", function()
      return all
    end)
    swap(require("ui.tabline.render"), "current", function()
      return { style = "style21" }
    end)
    vim.cmd("UI tabline-styles")
    shows(all, "style21", "✓ ")
  end)

  it(":UI kit-presets", function()
    local kit_theme = require("ui.kit.theme")
    vim.cmd("UI kit-presets")
    shows(kit_theme.presets(), kit_theme.default(), "✓ ")
  end)

  it(":UI modules: every segment, from the top", function()
    vim.cmd("UI modules")
    local text = table.concat(float_lines(), "\n")
    for _, entry in ipairs(require("ui.statusline.catalog")) do
      assert.is_truthy(text:find(entry.key, 1, true), entry.key)
    end
    assert.is_truthy(text:find("docs/modules.md", 1, true))
    assert.are.equal(1, vim.fn.line("w0"))
    assert.are.same({}, notified)
  end)

  it("q closes it", function()
    vim.cmd("UI themes")
    local win = vim.api.nvim_get_current_win()
    float_lines()
    vim.api.nvim_feedkeys("q", "x", false)
    assert.is_false(vim.api.nvim_win_is_valid(win))
  end)
end)
