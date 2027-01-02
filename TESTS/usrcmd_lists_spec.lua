---@diagnostic disable: need-check-nil, undefined-field

--- The lists of `:UI` (`themes`, `variants`, `tabline-styles`, `kit-presets`, `modules`) open in a window. As a
--- message the toast of a notification plugin showed the first ten rows, and the active entry was often not one of them.

describe("the lists of :UI open in a window", function()
  pcall(function()
    require("ui.bindings.usrcmds").setup()
  end)
  local themes = require("ui.bindings.usrcmds.themes")
  local variants = require("ui.config.variants")
  local styles = require("ui.tabline.styles")
  local kit_theme = require("ui.kit.theme")

  local columns, lines = vim.o.columns, vim.o.lines
  local notified, undo

  ---Replace `tbl[key]` until the end of the case.
  local function stub(tbl, key, value)
    local original = tbl[key]
    undo[#undo + 1] = function()
      tbl[key] = original
    end
    tbl[key] = value
  end

  before_each(function()
    notified, undo = {}, {}
    vim.o.columns, vim.o.lines = 120, 30
    stub(vim, "notify", function(msg)
      notified[#notified + 1] = tostring(msg)
    end)
  end)

  after_each(function()
    for _, fn in ipairs(undo) do
      fn()
    end
    vim.cmd("silent! fclose!")
    vim.o.columns, vim.o.lines = columns, lines
  end)

  local many = {}
  for i = 1, 60 do
    many[i] = ("name-%02d"):format(i)
  end
  local function list()
    return many
  end
  local function current()
    return "name-57"
  end

  ---Run `cmd`; its window has the focus and nothing was sent as a message.
  ---@param cmd string
  ---@return integer win, string[] rows, string title
  local function open(cmd)
    vim.cmd(cmd)
    local win = vim.api.nvim_get_current_win()
    local cfg = vim.api.nvim_win_get_config(win)
    assert.are_not.equal("", cfg.relative, "the focus is not in a float")
    assert.are.same({}, notified)
    local title = vim.iter(cfg.title or {}):fold("", function(acc, chunk)
      return acc .. chunk[1]
    end)
    return win, vim.api.nvim_buf_get_lines(0, 0, -1, false), title
  end

  for cmd, prepare in pairs({
    ["UI themes"] = function()
      stub(themes, "list_themes", list)
      stub(themes, "get_current_theme", current)
    end,
    ["UI variants"] = function()
      stub(variants, "list", list)
      stub(require("ui.config"), "get_variant", current)
    end,
    ["UI tabline-styles"] = function()
      stub(styles, "list", list)
      stub(require("ui.tabline.render"), "current", function()
        return { style = current() }
      end)
    end,
    ["UI kit-presets"] = function()
      stub(kit_theme, "presets", list)
      stub(kit_theme, "default", current)
    end,
  }) do
    it(":" .. cmd .. " has every name, marks the active one and opens on it", function()
      -- before the stubs: the window itself asks the kit for its preset
      local viewer = require("ui.kit").viewer
      prepare()
      stub(require("ui.kit"), "viewer", function(opts)
        for _, fn in ipairs(undo) do
          if fn ~= undo[1] then
            fn()
          end
        end
        return viewer(opts)
      end)
      local win, rows, title = open(cmd)
      assert.are.equal(60, #rows)
      assert.are.equal("  name-01", rows[1])
      assert.are.equal("✓ name-57", rows[57])
      assert.is_truthy(title:find("(60)", 1, true), title)
      assert.are.same({ 57, 0 }, vim.api.nvim_win_get_cursor(win))
      assert.is_true(vim.fn.line("w0") <= 57 and vim.fn.line("w$") >= 57, "the active one is off the screen")
      assert.is_true(vim.fn.line("w0") > 1, "everything fits, the case proves nothing")
      vim.api.nvim_feedkeys("q", "x", false)
      assert.is_false(vim.api.nvim_win_is_valid(win))
    end)
  end

  it("shows a short list whole, the active one last", function()
    stub(themes, "list_themes", function()
      return { "one", "two", "three" }
    end)
    stub(themes, "get_current_theme", function()
      return "three"
    end)
    open("UI themes")
    vim.cmd("redraw")
    assert.are.equal(1, vim.fn.line("w0"))
    assert.are.equal(3, vim.fn.line("w$"))
  end)

  it("opens on the first row when none is active", function()
    stub(themes, "list_themes", list)
    stub(themes, "get_current_theme", function() end)
    local win, rows = open("UI themes")
    assert.are.equal("  name-57", rows[57])
    assert.are.same({ 1, 0 }, vim.api.nvim_win_get_cursor(win))
  end)

  it(":UI modules has every segment of the catalog", function()
    local _, rows = open("UI modules")
    local text = table.concat(rows, "\n")
    for _, entry in ipairs(require("ui.statusline.catalog")) do
      assert.is_truthy(text:find("\n  " .. entry.key .. " ", 1, true), entry.key)
    end
  end)
end)
