-- Feature sheet: the git segment of the statusline with the real gitsigns.nvim, which gives it its text. A file of a
-- repository is opened and nothing else is done: the branch comes by itself, a change of the file is counted, and
-- after a click on another branch the segment names that one. Without gitsigns.nvim on the machine this is a skip.
return {
  id = "statusline.git-gitsigns",
  title = "The git segment with gitsigns.nvim: the branch shows by itself and follows a switch",
  task = "ui.nvim/abnahme-runde-ui-nvim-im-echten-editor",
  engine = "rpc",
  requires = {
    {
      lua = [[dofile("TESTS/sheets/_plugins.lua").has("gitsigns.nvim")]],
      reason = "gitsigns.nvim is not there",
    },
  },
  limits = { wait = 20000 },
  steps = {
    {
      lua = [[
      vim.opt.shortmess:append("I")
      vim.o.swapfile = false
      vim.o.laststatus = 2
      local root = vim.fn.getcwd()
      dofile(root .. "/TESTS/sheets/_plugins.lua").add("gitsigns.nvim")
      dofile(root .. "/TESTS/sheets/fixtures/git_repo.lua")]],
      note = "gitsigns on the runtimepath and a repository",
    },
    {
      lua = [[_G.repo.commit("first")]],
      note = "a step of its own: git is slow on a busy machine",
    },
    { lua = [[_G.repo.branch("feature")]] },
    {
      lua = [[
      _G.bar = function()
        local out = {}
        for col = 1, vim.o.columns do out[col] = vim.fn.screenstring(vim.o.lines - 1, col) end
        return table.concat(out)
      end
      require("ui").setup({ vim_ui = true })
      require("gitsigns").setup({})
      require("ui.statusline.render").enable({
        order = { "git_clickable" },
        modules = { git_clickable = require("ui.statusline.modules.git_clickable") },
      })
      vim.cmd.cd(_G.repo.dir)]],
      note = "gitsigns and the statusline as a config sets them up",
    },
    { expect = [[not _G.bar():find("main", 1, true)]], note = "no file, no branch" },
    { input = ":edit file.txt<CR>", note = "open a file, nothing more" },
    { wait = [[_G.bar():find(" main", 1, true) ~= nil]], note = "the branch is on the screen" },
    { input = "omore<Esc>", note = "a new line" },
    { wait = [[_G.bar():find(" main .* 1") ~= nil]], note = "one added line is counted" },
    { input = "u" },
    { input = "<LeftMouse><4,22>", note = "left click on the branch" },
    { wait = [[vim.api.nvim_win_get_config(0).relative ~= ""]], note = "the branches" },
    { keys = "f", note = "feature" },
    {
      wait = [[_G.bar():find(" feature", 1, true) ~= nil]],
      note = "the segment names the new branch",
    },
  },
}
