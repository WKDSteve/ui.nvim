-- The statusline tooltip over `plugin_progress` as a person sees it (UX live checklist 2026-09-29, T9-1..T9-4, F-1,
-- T1-5; task ALL/blaetter-fuer-die-ux-live-checkliste-8-bloecke). A real pointer move (`nvim_input_mouse("move")`) onto
-- the global statusline opens the tooltip; after that the pointer rests:
-- * T9-1/T9-2: the tooltip shows the running operation's text and follows it about once a second without a move
-- * T9-3: a second operation is a line of its own
-- * T9-4/F-1: typing in Insert mode while the tooltip refreshes keeps the cursor in the buffer
-- * T1-5: after `:UI kit-preset hacker` the refreshed tooltip has the ASCII border and the green of the preset
-- The operations are lib.nvim.progress handles with the statusline style, as plugins make them.
return {
  id = "statusline.hover-live",
  title = "Statusline tooltip over plugin_progress: live text, one line per operation, no focus theft, hacker preset",
  task = "ALL/blaetter-fuer-die-ux-live-checkliste-8-bloecke",
  engine = "rpc",
  sizes = { { rows = 24, cols = 100 } },
  steps = {
    {
      lua = [[
      vim.opt.shortmess:append("I")
      vim.o.mouse = "a"
      vim.o.laststatus = 3
      vim.o.cmdheight = 1
      require("ui").setup({})
      require("ui.bindings.usrcmds").setup()
      local built = require("ui.statusline.themes.default").build("default")
      built.plugin_progress = require("ui.statusline.modules.plugin_progress") -- as docs/modules.md adds it
      require("ui.statusline.render").enable({ order = { "plugin_progress" }, modules = built })
      require("ui.statusline.hover").enable()
      local progress = require("lib.nvim.progress")
      _G.op = function(title)
        return progress.create({ title = title, style = "statusline", delay_ms = 0 })
      end
      _G.status = function()
        return vim.api.nvim_eval_statusline(vim.o.statusline, { winid = vim.api.nvim_get_current_win() }).str
      end
      -- the tooltip: the float of ui.statusline.hover (zindex 40, below every other kit surface)
      _G.tip_win = function()
        for _, w in ipairs(vim.api.nvim_list_wins()) do
          local c = vim.api.nvim_win_get_config(w)
          if c.relative ~= "" and c.zindex == 40 then return w end
        end
      end
      _G.tip = function()
        local w = _G.tip_win()
        if not w then return "" end
        return table.concat(vim.api.nvim_buf_get_lines(vim.api.nvim_win_get_buf(w), 0, -1, false), "\n")
      end
      _G.tip_lines = function()
        local w = _G.tip_win()
        return w and vim.api.nvim_buf_get_lines(vim.api.nvim_win_get_buf(w), 0, -1, false) or {}
      end
      vim.api.nvim_buf_set_lines(0, 0, -1, false, { "" })]],
      note = "a global statusline with only plugin_progress, hover on, the mouse on",
    },
    { lua = "_G.h1 = _G.op('[sheet]'); _G.h1:update({ text = 'indexing step one' })" },
    {
      wait = "_G.status():find('indexing step one', 1, true)",
      note = "the operation is on the statusline",
    },
    {
      lua = "vim.api.nvim_input_mouse('move', '', '', 0, vim.o.lines - vim.o.cmdheight - 1, 4)",
      note = "the pointer moves onto the statusline segment, then rests",
    },
    {
      wait = "_G.tip():find('indexing step one', 1, true)",
      timeout = 5000,
      note = "T9-1: the tooltip shows the running operation's text",
    },

    -- T9-2
    {
      lua = "_G.h1:update({ text = 'indexing step two' })",
      note = "the operation moves on, the pointer stays",
    },
    {
      wait = "_G.tip():find('indexing step two', 1, true)",
      timeout = 3000,
      note = "T9-2: the tooltip follows within about a second, without a pointer move",
    },

    -- T9-3
    {
      lua = "_G.h2 = _G.op('[other]'); _G.h2:update({ text = 'building' })",
      note = "a second operation starts",
    },
    {
      wait = "(function() local a, b for _, l in ipairs(_G.tip_lines()) do"
        .. " if l:find('indexing step two', 1, true) then a = l end"
        .. " if l:find('building', 1, true) then b = l end end"
        .. " return a ~= nil and b ~= nil and a ~= b end)()",
      timeout = 3000,
      note = "T9-3: each operation on a line of its own",
    },

    -- T9-4, F-1
    { lua = "_G.win_before = vim.api.nvim_get_current_win()" },
    { input = "i", note = "Insert mode in the buffer, the pointer still on the statusline" },
    { wait = "vim.api.nvim_get_mode().mode == 'i'" },
    { input = "hello", note = "typing" },
    {
      lua = "_G.h1:update({ text = 'indexing step three' })",
      note = "the tooltip refreshes while typing",
    },
    { wait = "_G.tip():find('indexing step three', 1, true)", timeout = 3000 },
    { input = " world" },
    {
      wait = "vim.api.nvim_get_current_line() == 'hello world'",
      timeout = 3000,
      note = "T9-4/F-1: every key went into the buffer",
    },
    {
      expect = "vim.api.nvim_get_current_win() == _G.win_before and vim.api.nvim_get_mode().mode == 'i'",
      note = "T9-4/F-1: the cursor stayed in the buffer's window, still in Insert mode",
    },
    { input = "<Esc>" },
    { wait = "vim.api.nvim_get_mode().mode == 'n'" },

    -- T1-5
    { keys = ":UI kit-preset hacker<CR>" },
    {
      lua = "_G.h1:update({ text = 'indexing step four' })",
      note = "the next refresh draws the tooltip anew",
    },
    { wait = "_G.tip():find('indexing step four', 1, true)", timeout = 3000 },
    {
      expect = "(function() local b = vim.api.nvim_win_get_config(_G.tip_win()).border"
        .. " local first = type(b) == 'table' and b[1] if type(first) == 'table' then first = first[1] end"
        .. " return first == '+' end)()",
      note = "T1-5: the tooltip's border is the preset's ASCII border",
    },
    {
      hl = { text = "indexing step four", fg = "#33ff66" },
      note = "T1-5: its text is drawn in the preset's green",
    },
  },
}
