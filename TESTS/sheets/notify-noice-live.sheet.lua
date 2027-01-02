-- Live check with the REAL noice.nvim (ui.nvim/ui-notify-neben-noice-noice-meldet-einen-fehler-ueber-das): it checks
-- every second that `vim.notify` is still its function. `:UI notify on` beside it raises no error of noice, the message
-- is a toast of this plugin; after `:UI notify off` noice shows the messages again. No feature: noice.nvim is no
-- dependency, a reported skip without it.
return {
  id = "notify.noice-live",
  title = "ui.notify: on and off beside the real noice.nvim, without an error of it",
  task = "ui.nvim/ui-notify-neben-noice-noice-meldet-einen-fehler-ueber-das",
  engine = "rpc",
  sizes = { { rows = 30, cols = 120 } },
  requires = {
    {
      lua = [[dofile(vim.fn.getcwd() .. "/TESTS/sheets/_plugins.lua").has("nui.nvim", "noice.nvim")]],
      reason = "noice.nvim or nui.nvim is not installed",
    },
  },
  steps = {
    {
      lua = [[dofile(vim.fn.getcwd() .. "/TESTS/sheets/_plugins.lua").add("nui.nvim", "noice.nvim")
      vim.opt.shortmess:append("I")
      vim.g.have_nerd_font = false
      require("ui").setup({ usrcmds = true })
      -- the messages in noice's own small view: no other notification plugin is needed
      require("noice").setup({ notify = { view = "mini" }, messages = { enabled = false }, cmdline = { enabled = false },
        popupmenu = { enabled = false }, lsp = { progress = { enabled = false } } })
      ---What noice was given so far, joined.
      function _G.noice_has()
        local out = {}
        for _, m in ipairs(require("noice.message.manager").get({}, { history = true })) do
          out[#out + 1] = m:content()
        end
        return table.concat(out, "\n")
      end
      ---Nowhere, neither at noice nor in the history of ui.notify, is there an error of noice's check.
      function _G.quiet()
        local said = _G.noice_has() .. "\n" .. table.concat(require("ui.notify").history_lines(), "\n")
        return not said:find("overwritten", 1, true) or error(said, 0)
      end
      ---Whether `text` stands somewhere on the drawn screen.
      function _G.on_screen(text)
        vim.cmd.redraw()
        for row = 1, vim.o.lines do
          local cells = {}
          for col = 1, vim.o.columns do cells[col] = vim.fn.screenstring(row, col) end
          if table.concat(cells):find(text, 1, true) then return true end
        end
        return false
      end]],
      note = "noice handles vim.notify",
    },
    { wait = [[vim.notify == require("noice.source.notify").notify]], timeout = 5000 },
    { lua = [[vim.notify("before")]] },
    { wait = [[_G.noice_has():find("before", 1, true) ~= nil]], timeout = 5000 },

    { keys = ":UI notify on<CR>" },
    { lua = [[vim.notify("between")]] },
    { expect = [[_G.on_screen("between") and not _G.noice_has():find("between", 1, true)]], note = "a toast, not noice" },
    { lua = "vim.wait(2500)", note = "noice has checked twice" },
    { expect = "_G.quiet()", note = "and has nothing to say" },

    { keys = ":UI notify off<CR>" },
    { lua = [[vim.notify("after")]] },
    { wait = [[_G.noice_has():find("after", 1, true) ~= nil]], timeout = 5000, note = "noice shows them again" },
    { lua = "vim.wait(1500)" },
    { expect = "_G.quiet()" },
  },
}
