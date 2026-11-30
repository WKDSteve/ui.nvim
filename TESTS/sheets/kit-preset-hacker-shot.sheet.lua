-- The `hacker` kit preset as a picture for a reviewer (UX live checklist 2026-09-29, T1-2 and the look of T1-3; task
-- ALL/blaetter-fuer-die-ux-live-checkliste-8-bloecke): `:UI kit-preset hacker` typed, then a toast, a confirm dialog
-- and the tabline with two tabs on one screen. What a machine can say is checked (the ASCII border, the green on
-- black of the palette, the tabline style); whether it looks right stays with the reviewer (`judge`), on the picture
-- TESTS/sheets/out/kit.preset-hacker-shot.hacker.100x24.png. Without node, playwright-core or a browser the picture
-- step is skipped and the sheet ends as a skip.
return {
  id = "kit.preset-hacker-shot",
  title = "kit preset hacker: toast, confirm dialog and tabline on one picture",
  task = "ALL/blaetter-fuer-die-ux-live-checkliste-8-bloecke",
  engine = "rpc",
  sizes = { { rows = 24, cols = 100 } },
  steps = {
    {
      lua = [[
      vim.opt.shortmess:append("I")
      require("ui").setup({ all = true })
      local assembled = require("ui.config").setup()
      require("ui.tabline.render").enable(assembled.ui.tabline)
      require("ui.bindings.usrcmds").setup()
      vim.cmd("file first.txt")
      vim.cmd("tabnew second.txt")
      vim.api.nvim_buf_set_lines(0, 0, -1, false, { "Matrix green on black, ASCII corners." })]],
      note = "ui.nvim with its tabline, two tabs",
    },
    { keys = ":UI kit-preset hacker<CR>", note = "T1-2: the preset, typed" },
    {
      expect = "require('ui.kit.theme').default() == 'hacker'"
        .. " and require('ui.tabline.render').current().style == 'hacker'",
      note = "T1-3: the kit and the tabline switched",
    },
    {
      lua = [[require("ui.kit.toast").open({ title = "build", message = "Compiled 42 files in 1.3 s" })]],
      note = "a toast",
    },
    {
      lua = [[require("ui.kit").confirm({ question = "Push 3 commits to origin/main?",
        choices = { "Yes", "No" }, default = 1, on_answer = function() end })]],
      note = "a confirm dialog",
    },
    { steady = 1000, timeout = 10000, note = "everything is drawn" },
    {
      expect = "(function() local n = 0 for _, w in ipairs(vim.api.nvim_list_wins()) do"
        .. " local c = vim.api.nvim_win_get_config(w)"
        .. " if c.relative ~= '' and type(c.border) == 'table' then"
        .. " local first = c.border[1] if type(first) == 'table' then first = first[1] end"
        .. " if first ~= '+' then return false end n = n + 1 end end return n >= 2 end)()",
      note = "T1-2: toast and dialog (every bordered float) have the ASCII corner",
    },
    {
      hl = { text = "Compiled 42 files", fg = "#33ff66", bg = "#060a06" },
      note = "T1-2: the toast is green on black",
    },
    { hl = { text = "Push 3 commits", fg = "#33ff66" }, note = "T1-2: so is the dialog" },
    { shot = "hacker", note = "the picture for the reviewer" },
  },
  judge = {
    "T1-2: toast and dialog read as matrix green on black, with ASCII box corners (+ - |)",
    "T1-3: the tabline's chips are square, in the same green style",
  },
}
