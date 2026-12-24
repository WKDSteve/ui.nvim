-- Feature sheet: the idle_git_log segment of the statusline in a real repository. The user edits a file of a
-- repository with three commits and stops typing: once the editor is idle (`updatetime`, `CursorHold`) the
-- segment reads the last commits with `git log` and shows them. git runs for real in a throwaway repository
-- (TESTS/sheets/fixtures/git_repo.lua). A key hides them again, and
-- with the editor idle once more they are back. Read from the drawn screen.
return {
  id = "statusline.idle-git-log",
  feature = "ui.statusline-idle-git-log",
  title = "The idle git log: the last commits show in the statusline while the editor is idle",
  task = "ui.nvim/abnahme-runde-ui-nvim-im-echten-editor",
  engine = "rpc",
  steps = {
    {
      lua = [[
      vim.opt.shortmess:append("I")
      vim.o.swapfile = false
      vim.o.laststatus = 2
      dofile(vim.fn.getcwd() .. "/TESTS/sheets/fixtures/git_repo.lua")]],
      note = "a repository; one step per commit, a call may take 10 s and git is slow on a busy machine",
    },
    { lua = [[_G.repo.commit("Add the parser")]] },
    { lua = [[_G.repo.commit("Add tests")]] },
    { lua = [[_G.repo.commit("Fix the parser")]] },
    {
      lua = [[
      vim.cmd.edit(_G.repo.dir .. "/file.txt")
      _G.stl = function()
        local out = {}
        for col = 1, vim.o.columns do out[col] = vim.fn.screenstring(vim.o.lines - 1, col) end
        return table.concat(out)
      end]],
      note = "a file of a repository with three commits",
    },
    {
      lua = [[
      require("ui.statusline.render").enable({
        order = { "idle_git_log" },
        modules = {
          idle_git_log = function()
            return require("ui.statusline.modules.idle_git_log")({ max_count = 2 })
          end,
        },
      })
      vim.cmd.redrawstatus()]],
      note = "the statusline with the idle git log, two commits, as docs/modules.md wires it",
    },
    { keys = "j", note = "a key: the editor is active" },
    { expect = "not _G.stl():find('Fix the parser', 1, true)", note = "nothing while active" },
    { lua = "vim.o.updatetime = 200", note = "a short idle time" },
    {
      wait = "_G.stl():find('Fix the parser', 1, true) ~= nil",
      timeout = 20000,
      note = "idle: the newest commit shows",
    },
    { expect = "_G.stl():find('Add tests', 1, true) ~= nil", note = "and the one before" },
    {
      expect = "not _G.stl():find('Add the parser', 1, true)",
      note = "max_count = 2: the third is not shown",
    },
    {
      lua = "vim.o.updatetime = 60000",
      note = "from here on the editor does not get idle again by itself",
    },
    { input = "l", note = "a key" },
    { wait = "not _G.stl():find('the parser', 1, true)", note = "hides them" },
    { expect = "not _G.stl():find('Add tests', 1, true)", note = "all of them" },
    { lua = "vim.o.updatetime = 200" },
    { input = "h", note = "another key, then nothing" },
    {
      wait = "_G.stl():find('Fix the parser', 1, true) ~= nil",
      timeout = 20000,
      note = "idle again: they are back",
    },
  },
}
