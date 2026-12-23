-- Live check: every kind of ui.slots, used as a person uses it (tasks ui.nvim/slots-live-check, points 2 and 3 of
-- the "Sichtpruefung ui.slots"): a file, URL, yank, cmd, lua and expand slot is run with `:UI slots <n>`, and the
-- panel's `K` shows the preview of a file and of a URL. The URL goes to a recording stand-in of the system opener
-- (`fakes`), so no browser opens. What stays for a person: the look of the other presets, light and dark theme,
-- and the neighbours (filetree, zen, several windows, a project switch).
return {
  id = "slots.kinds",
  feature = "ui.slots",
  title = "ui.slots: a file, URL, yank, cmd, lua and expand slot each do what they name; K previews a file and a URL",
  task = "ui.nvim/slots-live-check",
  engine = "rpc",
  fakes = { "xdg-open", "open", "rundll32" },
  sizes = { { rows = 30, cols = 100 } },
  files = {
    ["notes/a.md"] = { "# Alpha", "second line", "third line" },
    ["notes/b.md"] = { "ACR  Acronym", "LSP  Language Server Protocol" },
  },
  steps = {
    { lua = 'vim.opt.shortmess:append("I")' },
    {
      lua = [[
        _G.msgs = {}
        vim.notify = function(m) _G.msgs[#_G.msgs + 1] = tostring(m) end
        _G.said = function(p) for _, m in ipairs(_G.msgs) do if m:find(p, 1, true) then return true end end return false end
        local d = vim.g.testing_files
        require("ui").setup({ usrcmds = true, slots = { enabled = true, show = false, data_dir = d .. "/data",
          clipboard = { '"' }, preview = { mode = "key", delay = 0 }, slots = {
          [1] = { kind = "file", path = d .. "/notes/a.md", line = 2, label = "alpha" },
          [2] = { kind = "url", url = "https://example.test/page", label = "site" },
          [3] = { kind = "yank", text = "git rebase -i HEAD~3", label = "rebase" },
          [4] = { kind = "cmd", cmd = "let", args = "g:slot_cmd=7", label = "setvar" },
          [5] = { kind = "lua", fn = function(ctx) _G.lua_ctx = ctx end, label = "func" },
          [6] = { kind = "expand", path = d .. "/notes/b.md", title = "Acronyms", label = "acr" },
          [7] = { kind = "file", path = d .. "/notes/missing.md", label = "gone" },
        } } })]],
      note = "seven fixed slots, one of each kind (and a file that is not there)",
    },
    { keys = ":UI slots 1<CR>", note = "the file slot" },
    {
      expect = [[vim.api.nvim_buf_get_name(0):find("notes/a.md", 1, true) ~= nil and vim.api.nvim_win_get_cursor(0)[1] == 2]],
      note = "the file is open, the cursor on its line 2",
    },
    { keys = ":UI slots 2<CR>", note = "the URL slot" },
    {
      wait = [[(function()
        local calls = require("testing.fake_programs").read(vim.env.TESTING_FAKES) or {}
        for _, c in ipairs(calls) do
          for _, a in ipairs(c.argv or {}) do if a == "https://example.test/page" then return true end end
        end
        return false
      end)()]],
      note = "the address went to the system opener",
    },
    { keys = ":UI slots 3<CR>", note = "the yank slot" },
    {
      expect = [[vim.fn.getreg('"') == "git rebase -i HEAD~3"]],
      note = "the text is in the register",
    },
    { keys = ":UI slots 4<CR>", note = "the cmd slot" },
    { expect = [[vim.g.slot_cmd == 7]], note = "the Ex command ran with its argument" },
    { keys = ":UI slots 5<CR>", note = "the lua slot" },
    {
      expect = [[_G.lua_ctx ~= nil and _G.lua_ctx.n == 5]],
      note = "the function was called with its number",
    },
    { keys = ":UI slots 6<CR>", note = "the expand slot" },
    {
      wait = [[#vim.api.nvim_tabpage_list_wins(0) > 1 and (function()
        for _, w in ipairs(vim.api.nvim_tabpage_list_wins(0)) do
          if vim.api.nvim_win_get_config(w).relative ~= "" then
            local b = vim.api.nvim_win_get_buf(w)
            if table.concat(vim.api.nvim_buf_get_lines(b, 0, -1, false), "\n"):find("Language Server Protocol", 1, true) then
              return true
            end
          end
        end
      end)()]],
      note = "a float shows the look-up text",
    },
    { keys = ":UI slots 6<CR>", note = "the same slot again" },
    {
      wait = [[(function()
        for _, w in ipairs(vim.api.nvim_tabpage_list_wins(0)) do
          if vim.api.nvim_win_get_config(w).relative ~= "" then
            local b = vim.api.nvim_win_get_buf(w)
            if table.concat(vim.api.nvim_buf_get_lines(b, 0, -1, false), "\n"):find("Language Server Protocol", 1, true) then
              return false
            end
          end
        end
        return true
      end)()]],
      note = "folds the float in again",
    },
    { lua = [[_G.before = vim.api.nvim_buf_get_name(0); _G.msgs = {}]] },
    { keys = ":UI slots 7<CR>", note = "a file slot whose file is missing" },
    {
      expect = [[vim.api.nvim_buf_get_name(0) == _G.before and #_G.msgs > 0]],
      note = "is reported and nothing is opened or created",
    },
    {
      expect = [[vim.fn.filereadable(vim.g.testing_files .. "/notes/missing.md") == 0]],
      note = "the file was not created",
    },

    -- the panel and its preview
    { keys = ":UI slots panel<CR>", note = "the panel" },
    { wait = [[require("ui.slots.view.panel").is_open()]], note = "it is open" },
    { keys = "gg", note = "the first row" },
    { keys = "K", note = "K: the preview of the file slot" },
    {
      wait = [[require("ui.slots.view.preview").is_open()
        and table.concat(require("ui.slots.view.preview").lines(), "\n"):find("second line", 1, true) ~= nil]],
      note = "it shows the lines of the file",
    },
    {
      keys = "j",
      ignore_errmsg = true,
      note = "one row down: the URL slot (v:errmsg holds a pcall-ed E31 of a key unmap)",
    },
    {
      wait = [[require("ui.slots.view.preview").is_open()
        and table.concat(require("ui.slots.view.preview").lines(), "\n"):find("host: example.test", 1, true) ~= nil]],
      note = "on the URL slot the preview names the host (no request: fetch is off)",
    },
    { keys = "q" },
    { wait = [[not require("ui.slots.view.panel").is_open()]], note = "q closes the panel" },
    {
      expect = [[not require("ui.slots.view.preview").is_open()]],
      note = "and the preview with it",
    },
  },
  judge = {
    "The preview of a file and of a URL reads well beside the panel",
  },
  manual = {
    "The slots in the own config: a file, URL, yank, cmd and lua slot used once each in daily work",
  },
}
