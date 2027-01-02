-- The items of the bindings checklist of the nvim config that open something (BINDINGS-RUNTIME-CHECKLIST.md,
-- sections "ui.nvim", ":UI" and ":KitPreview"): <leader>bq, :UI picker, keys, color, screenkey, zen, notify, winpick
-- and :KitPreview, with the setup of the nvim config (TESTS/sheets/_bindings.lua). Each is typed as a person types
-- it, and the sheet reads what opened, what it shows and what is left once it is closed. How it looks is the
-- judge's; the commands that only answer with a message are in ui-bindings-commands.sheet.lua.

local steps = {
  {
    lua = [[dofile(vim.fn.getcwd() .. "/TESTS/sheets/_bindings.lua")]],
    note = "ui.setup as in the nvim config, vim.notify a recorder",
  },
}

local function add(step)
  steps[#steps + 1] = step
end

local NO_FLOAT = "#_G.floats() == 0"

-- <leader>bq: every listed buffer of the tab flashes, then all of them close. The flash is on the screen for a few
-- hundredths of a second, so the cells are read at the last moment before the close, inside the call that closes.
add({
  lua = [[
  local state = require("ui.bindings.keymaps.tabufline.state")
  _G.bufs = {}
  for _, name in ipairs({ "a.txt", "b.txt", "c.txt" }) do
    vim.cmd.edit(vim.fn.fnameescape(_G.fixture .. "/" .. name))
    _G.bufs[#_G.bufs + 1] = vim.api.nvim_get_current_buf()
  end
  -- The colours of the first letter of each name in the tabline.
  _G.chips = function()
    local line, out = _G.drawn(1, 1, vim.o.columns), {}
    for _, name in ipairs({ "a.txt", "b.txt", "c.txt" }) do
      local at = line:find(name, 1, true)
      local c = at and _G.cell(1, vim.fn.strdisplaywidth(line:sub(1, at - 1)) + 1)
      out[#out + 1] = c and ("%s fg=%s bg=%s"):format(c.char, c.fg, c.bg) or (name .. " is not drawn")
    end
    return out
  end
  local close = state.close_all_bufs
  state.close_all_bufs = function(...)
    _G.at_close = _G.chips()
    return close(...)
  end]],
  note = "three clean buffers in the tab; the drawn chips are read when the close begins",
})
add({
  wait = [[#vim.tbl_filter(function(b) return vim.tbl_contains(vim.t.bufs or {}, b) end, _G.bufs) == 3
    and _G.drawn(1, 1, vim.o.columns):find("a.txt.*b.txt.*c.txt") ~= nil]],
  note = "the three chips are drawn",
})
add({ lua = [[_G.at_rest = _G.chips()]] })
add({ keys = " bq", note = "<leader>bq: close every listed buffer of the tab" })
add({
  wait = [[_G.at_close ~= nil and #vim.tbl_filter(function(b)
    return vim.api.nvim_buf_is_valid(b) and vim.bo[b].buflisted
  end, _G.bufs) == 0]],
  note = "all three are closed",
})
add({
  expect = [[(function()
    local flash = vim.api.nvim_get_hl(0, { name = "UiTbBufFlash", link = false })
    for i, letter in ipairs({ "a", "b", "c" }) do
      local want = ("%s fg=%s bg=%s"):format(letter, flash.fg, flash.bg)
      if _G.at_close[i] ~= want or _G.at_rest[i] == want or _G.at_rest[i]:sub(1, 1) ~= letter then
        error(vim.inspect({ want = want, at_rest = _G.at_rest, at_close = _G.at_close }), 0)
      end
    end
    return true
  end)()]],
  note = "until then each chip was drawn in the flash colours, which it did not have before",
})

-- :UI picker: the theme under the cursor applies live, <Esc> restores, <CR> keeps.
add({ keys = ":UI picker<CR>", note = ":UI picker: the visual theme picker" })
add({
  wait = [[_G.float_text():find("tokyonight-storm", 1, true) ~= nil]],
  note = "a float lists the colorschemes",
})
add({
  expect = [[vim.api.nvim_get_current_line():find("tokyonight-storm", 1, true) ~= nil]],
  note = "the cursor is on the active one",
})
add({ keys = "k", note = "one up" })
add({
  wait = [[vim.g.colors_name == "tokyonight-day" and vim.o.background == "light"]],
  note = "the one under the cursor is previewed, a light one",
})
add({
  hl = { row = 25, col = 118, bg = "#e1e2e7" },
  note = "the editor behind the list is drawn in it",
})
add({ keys = "k", note = "one more up" })
add({
  wait = [[vim.g.colors_name == "tokyonight" and vim.o.background == "dark"]],
  note = "the next one, in the dark half the user has set",
})
add({ hl = { row = 25, col = 118, bg = "#1a1b26" } })
add({ keys = "j", note = "one down" })
add({ wait = [[vim.g.colors_name == "tokyonight-day" and vim.o.background == "light"]] })
add({ hl = { row = 25, col = 118, bg = "#e1e2e7" }, note = "j previews as well" })
add({ keys = "<Esc>", note = "cancel" })
add({
  wait = [[vim.g.colors_name == "tokyonight-storm" and ]] .. NO_FLOAT,
  note = "the float is gone, the theme from before is back",
})
add({ expect = [[vim.o.background == "dark"]], note = "with the background from before" })
add({ hl = { row = 25, col = 118, bg = "#24283b" }, note = "and on the screen" })
add({ keys = ":UI picker<CR>" })
add({ wait = [[_G.float_text() ~= ""]] })
add({ keys = "kk<CR>", note = "two up and confirm" })
add({
  wait = [[vim.g.colors_name == "tokyonight" and ]] .. NO_FLOAT,
  note = "the confirmed theme stays",
})
add({ hl = { row = 25, col = 118, bg = "#1a1b26" } })

-- :UI keys: the mappings under a prefix, the default prefix <leader>. The rows are read from the screen and
-- compared with what is mapped: every description whole, every key ending at the right edge.
add({
  lua = [[
  local function mapped(prefix)
    local out = {}
    for _, m in ipairs(vim.api.nvim_get_keymap("n")) do
      local lhs = m.lhs:gsub(" ", "<Space>")
      if lhs:sub(1, #prefix) == prefix and #lhs > #prefix then
        out[#out + 1] = { key = lhs:sub(#prefix + 1), desc = m.desc }
      end
    end
    return out
  end
  _G.leaves = function(prefix)
    local want = {}
    for _, m in ipairs(mapped(prefix)) do want[m.key] = m.desc end
    return want
  end
  _G.groups = function(prefix)
    local want = {}
    for _, m in ipairs(mapped(prefix)) do
      local key = m.key:sub(1, 1) .. " ▸"
      want[key] = (want[key] or 0) + 1
    end
    for key, n in pairs(want) do want[key] = n .. (n == 1 and " mapping  →" or " mappings  →") end
    return want
  end
  _G.menu_is = function(want)
    vim.cmd.redraw()
    local pos, width = vim.fn.win_screenpos(0), vim.api.nvim_win_get_width(0)
    local b = vim.api.nvim_win_get_config(0).border and 1 or 0
    local rows, seen = {}, {}
    for i = 1, vim.api.nvim_win_get_height(0) do
      rows[i] = _G.drawn(pos[1] + b + i - 1, pos[2] + b, width)
    end
    for _, row in ipairs(rows) do
      for key, label in pairs(want) do
        if row:sub(1, #label + 4) == " " .. label .. "   " and vim.endswith(row, "   " .. key .. " ") then
          seen[key] = true
        end
      end
    end
    if vim.tbl_count(seen) ~= #rows or vim.tbl_count(want) ~= #rows or #rows < 3 then
      error(vim.inspect({ want = want, drawn = rows }), 0)
    end
    return true
  end]],
  note = "what is mapped under a prefix, and the rows the menu draws",
})
add({ keys = ":UI keys<CR>", note = ":UI keys: the mappings under <leader>" })
add({ wait = [[_G.float_text() ~= ""]], note = "a menu opens" })
add({
  expect = [[_G.float_text():find("b ▸", 1, true) ~= nil and _G.menu_is(_G.groups("<Space>"))]],
  note = "one row for every group: how many mappings, the marker, the key in its column",
})
add({ keys = "<Esc>" })
add({ wait = NO_FLOAT, note = "<Esc> closes it" })
add({
  keys = ":UI keys <C-r>=nr2char(60) .. 'leader>b'<CR><CR>",
  note = ":UI keys <leader>b: one prefix",
})
add({ wait = [[_G.float_text() ~= ""]] })
add({
  expect = [[_G.float_text():find("close every listed buffer", 1, true) ~= nil
    and _G.menu_is(_G.leaves("<Space>b"))]],
  note = "one row for every key: its whole description, the key in its column",
})
add({ keys = "<Esc>" })
add({ wait = NO_FLOAT })
add({
  keys = ":UI keys <C-r>=nr2char(60) .. 'leader>Q'<CR><CR>",
  note = "a prefix nothing is mapped under",
})
add({
  expect = [[]] .. NO_FLOAT .. [[ and _G.said("no mappings under <leader>Q", true)]],
  note = "no menu, a message instead",
})

-- :UI color: the colour picker, on a colour given or the default.
add({ keys = ":UI color #3366cc<CR>", note = ":UI color #3366cc: the colour picker on that colour" })
add({ wait = [[require("ui.colorpicker").current() ~= nil]], note = "the picker is open" })
add({
  expect = [[require("ui.colorpicker").current():lower() == "#3366cc"]],
  note = "on the colour given",
})
add({ keys = "q" })
add({ wait = [[require("ui.colorpicker").current() == nil and ]] .. NO_FLOAT, note = "q closes it" })
add({ lua = [[vim.cmd.enew()]], note = "an empty buffer" })
add({
  input = ":UI color #3366cc<CR><CR>",
  note = ":UI color #3366cc and <CR> at once: the colour is taken as it is",
})
add({
  wait = [[require("ui.colorpicker").current() == nil and ]]
    .. NO_FLOAT
    .. [[ and vim.api.nvim_get_current_line() ~= ""]],
})
add({
  expect = [[vim.api.nvim_get_current_line() == "#3366cc" and vim.fn.getreg('"') == "#3366cc"]],
  note = "exactly that colour is in the buffer, not the nearest cell of the grid",
})
add({ lua = [[vim.cmd("bwipeout!")]] })
add({ keys = ":UI color<CR>", note = ":UI color: without a colour" })
add({ wait = [[require("ui.colorpicker").current() ~= nil]], note = "it opens on its default" })
add({ keys = "q" })
add({ wait = [[require("ui.colorpicker").current() == nil]] })
add({ keys = ":UI color nope<CR>", note = "not a colour" })
add({
  expect = [[require("ui.colorpicker").current() == nil and _G.said("not a colour: nope", true)]],
  note = "is refused with a message",
})

-- Two windows on a long file, scrolled, with options of their own: what screenkey and zen must leave as it is.
add({
  lua = [[
  local lines = {}
  for i = 1, 200 do lines[i] = "line " .. i end
  vim.fn.writefile(lines, _G.fixture .. "/long.txt")
  vim.cmd.edit(vim.fn.fnameescape(_G.fixture .. "/long.txt"))
  vim.cmd("setlocal number signcolumn=yes foldcolumn=2 colorcolumn=80 list")
  vim.cmd("normal! 150Gzt")
  vim.cmd("vsplit | vertical resize 40 | setlocal nonumber relativenumber cursorline winbar=WB")
  vim.api.nvim_win_set_cursor(0, { 120, 3 })
  vim.cmd("normal! zt")
  vim.o.ruler, vim.o.showcmd = true, true
  vim.cmd.redraw()
  _G.before = _G.snapshot()]],
  note = "two windows on a scrolled file, each with options of its own",
})

-- :UI screenkey: the keystroke HUD.
add({ keys = ":UI screenkey<CR>", note = ":UI screenkey: on" })
add({
  expect = [[require("ui.screenkey").is_enabled() and _G.said("Screenkey enabled", true)]],
  note = "it is on",
})
add({ keys = "jk", note = "two keys" })
add({
  wait = [[(function()
    local s = require("ui.screenkey").surface()
    if not (s and s.bufnr and vim.api.nvim_buf_is_valid(s.bufnr)) then return false end
    local t = table.concat(vim.api.nvim_buf_get_lines(s.bufnr, 0, -1, false), " ")
    return t:find("j", 1, true) ~= nil and t:find("k", 1, true) ~= nil
  end)()]],
  note = "the HUD shows them",
})
add({ keys = ":UI screenkey<CR>", note = ":UI screenkey: off again" })
add({
  expect = [[not require("ui.screenkey").is_enabled() and require("ui.screenkey").surface() == nil
    and _G.said("Screenkey disabled", true)]],
  note = "it is off and the HUD is gone",
})
add({ keys = "kj", note = "the cursor back where it was" })
add({ lua = [[vim.fn.winrestview(_G.before[_G.before.win .. " view"])]] })
add({
  expect = [[_G.same_as(_G.before)]],
  note = "windows, views, buffers and every option are as before",
})

-- :UI zen: the distraction-free box.
add({ lua = [[_G.laststatus = vim.o.laststatus]] })
add({ keys = ":UI zen<CR>", note = ":UI zen: on" })
add({
  expect = [[require("ui.zen").is_open() and vim.api.nvim_get_current_win() == require("ui.zen").win()
    and vim.o.laststatus == 0]],
  note = "the zen box has the focus, the statusline is hidden",
})
add({ keys = ":UI zen<CR>", note = ":UI zen: off" })
add({
  expect = [[not require("ui.zen").is_open() and vim.o.laststatus == _G.laststatus and _G.said("Zen off", true)]],
  note = "the box is gone, the statusline is back",
})
add({
  expect = [[_G.same_as(_G.before)]],
  note = "windows, views, buffers and every option are as before",
})
add({ keys = ":UI zen<CR>", note = "zen once more" })
add({ keys = ":q<CR>", note = "left with :q instead of the command" })
add({ wait = [[not require("ui.zen").is_open() and ]] .. NO_FLOAT })
add({ expect = [[_G.same_as(_G.before)]], note = "again nothing is left" })
add({ lua = [[vim.cmd("only")]] })

-- :UI notify: toasts with a history.
add({ keys = ":UI notify<CR>", note = ":UI notify: toasts on" })
add({
  expect = [[require("ui.notify").is_enabled() and vim.notify == require("ui.notify").handler]],
  note = "vim.notify is the toast handler",
})
add({
  expect = [[#require("ui.notify").history() == 1
    and require("ui.notify").history()[1].msg:find("Notify toasts enabled", 1, true) ~= nil]],
  note = "its own message is the first one of the history",
})
add({
  lua = [[vim.notify("a plugin says hello", vim.log.levels.WARN, { title = "someone" })]],
  note = "a message of somebody else",
})
add({ wait = [[_G.on_screen("a plugin says hello")]], note = "its toast is on the screen" })
add({ keys = ":UI notify history<CR>", note = ":UI notify history" })
add({
  wait = [[_G.float_text():find("someone: a plugin says hello.*Notify toasts enabled") ~= nil]],
  note = "the history opens with both, the newest first",
})
add({ keys = "q" })
add({ wait = NO_FLOAT, note = "q closes it" })
add({ keys = ":UI notify clear<CR>", note = ":UI notify clear" })
add({
  expect = [[#require("ui.notify").history() == 1
    and require("ui.notify").history()[1].msg:find("Notification history cleared", 1, true) ~= nil]],
  note = "the history is empty but for the message saying so",
})
add({ keys = ":UI notify off<CR>", note = ":UI notify off" })
add({
  expect = [[not require("ui.notify").is_enabled() and vim.notify == _G.recorder
    and _G.said("Notify toasts disabled", true)]],
  note = "vim.notify is the one from before again",
})

-- :UI winpick: three windows, a letter jumps.
add({
  lua = [[vim.cmd("only | vsplit | split"); _G.origin = vim.api.nvim_get_current_win()]],
  note = "three windows",
})
add({
  lua = [=[
  -- window -> the letter over it, read from the screen
  _G.letters = function()
    local out = {}
    for _, f in ipairs(_G.floats(true)) do
      local pos, w = vim.fn.win_screenpos(f), vim.api.nvim_win_get_config(f).win
      local letter = w and vim.trim(_G.drawn(pos[1], pos[2], vim.api.nvim_win_get_width(f)))
      local at = w and vim.fn.win_screenpos(w)
      if w and #letter == 1 and pos[1] >= at[1] and pos[1] < at[1] + vim.api.nvim_win_get_height(w)
        and pos[2] >= at[2] and pos[2] < at[2] + vim.api.nvim_win_get_width(w) then
        out[w] = letter
      end
    end
    return out
  end
  _G.others = vim.tbl_filter(function(w) return w ~= _G.origin end, vim.api.nvim_tabpage_list_wins(0))
  _G.asked = function()
    local l = _G.letters()
    return #_G.others == 2 and l[_G.others[1]] ~= nil and l[_G.others[2]] ~= nil
      and l[_G.others[1]] ~= l[_G.others[2]] and vim.tbl_count(l) == 2
  end
  _G.before = _G.snapshot()]=],
})
for i = 1, 2 do
  add({
    input = ":UI winpick<CR>",
    note = ":UI winpick: the letters are shown, the pick waits for a key (queued keys reach its getchar)",
  })
  add({
    wait = "_G.asked()",
    note = "a letter over each of the two other windows, not the same one",
  })
  add({
    lua = ([[vim.api.nvim_input(_G.letters()[_G.others[%d] ]:lower())]]):format(i),
    note = "the letter of one of them",
  })
  add({
    wait = ([[#_G.floats(true) == 0 and vim.api.nvim_get_current_win() == _G.others[%d] ]]):format(
      i
    ),
    note = "the focus is in that window, the letters are gone",
  })
  add({ lua = [[vim.api.nvim_set_current_win(_G.origin)]] })
end
add({ input = ":UI winpick<CR>" })
add({ wait = "_G.asked()" })
add({ input = "<Esc>", note = "<Esc>: no pick" })
add({ wait = "#_G.floats(true) == 0", note = "the letters are gone" })
add({ expect = "_G.same_as(_G.before)", note = "nothing else changed" })
add({ lua = [[vim.cmd("only")]] })

-- :KitPreview: the live theme playground, a tab of its own.
add({ lua = [[_G.scheme, _G.bufs = vim.g.colors_name, vim.api.nvim_list_bufs()]] })
add({ keys = ":KitPreview<CR>", note = ":KitPreview: the playground" })
add({
  wait = [[#vim.api.nvim_list_tabpages() == 2 and vim.bo.filetype == "lua"]],
  note = "a new tab, the config in the left window",
})
add({
  lua = [[_G.preview_text = function()
    for _, w in ipairs(vim.api.nvim_tabpage_list_wins(0)) do
      local b = vim.api.nvim_win_get_buf(w)
      if b ~= vim.api.nvim_get_current_buf() then
        return table.concat(vim.api.nvim_buf_get_lines(b, 0, -1, false), "\n")
      end
    end
    return ""
  end]],
})
add({
  wait = [[_G.preview_text():find("border=rounded", 1, true) ~= nil]],
  note = "the preview on the right shows the rounded border",
})
-- Each preset with the corner its boxes are drawn with; `minimal` draws none.
local PRESETS = {
  { "minimal", "" },
  { "rounded", "╭" },
  { "solid", "┌" },
  { "double", "╔" },
  { "ascii", "+" },
  { "minimal", "" },
}
for i = 1, #PRESETS do
  local preset = PRESETS[i]
  add({ keys = "<Tab>", note = "<Tab>: " .. preset[1] })
  add({
    expect = ([[(function()
      vim.cmd.redraw()
      local corners = {}
      for _, c in ipairs({ "╭", "╔", "+", "┌" }) do
        if _G.drawn(4, 1, vim.o.columns):find(c, 1, true) then corners[#corners + 1] = c end
      end
      local got = { vim.api.nvim_get_current_line(), table.concat(corners) }
      return vim.deep_equal(got, { 'return "%s"', "%s" }) or error(vim.inspect(got), 0)
    end)()]]):format(preset[1], preset[2]),
    note = "the config names it, the boxes on the right are drawn with its border",
  })
end
add({ keys = "q", note = "q closes the playground" })
add({ wait = [[#vim.api.nvim_list_tabpages() == 1]], note = "its tab is gone" })
add({
  expect = NO_FLOAT .. [[ and #vim.api.nvim_list_wins() == 1 and vim.g.colors_name == _G.scheme
    and #vim.tbl_filter(function(b)
      return not vim.tbl_contains(_G.bufs, b)
        and table.concat(vim.api.nvim_buf_get_lines(b, 0, -1, false)) ~= ""
    end, vim.api.nvim_list_bufs()) == 0]],
  note = "and with it the config and the preview",
})

add({ expect = [[_G.text() == ""]], note = "no message is left that no step asked for" })

return {
  id = "ui.bindings-floats",
  title = "<leader>bq, :UI picker, keys, color, screenkey, zen, notify, winpick and :KitPreview open what they name and close cleanly",
  task = "ui.nvim/abnahme-runde-ui-nvim-im-echten-editor",
  engine = "rpc",
  sizes = { { rows = 30, cols = 120 } },
  steps = steps,
  limits = { wait = 20000 },
  judge = {
    "<leader>bq: the flash of the chips is long enough to be noticed before they close",
    "The theme picker, the keys menu, the colour picker, the notify history and the window letters read well",
  },
}
