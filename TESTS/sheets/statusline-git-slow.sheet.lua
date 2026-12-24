-- Feature sheet: the git segment of the statusline while git is slow, and in a linked worktree. A git held by the
-- sheet (fixtures/slow_git.lua) stands in for a big repository: while it lists the branches and while it checks one
-- out the user goes on typing, and "Switched to branch" comes only when the checkout is done. Then a file of a
-- linked worktree is opened with the cwd still in the main checkout: the menu copies the branch the segment shows,
-- and a switch happens there. The clipboard is a table of the sheet, gitsigns its buffer variables.
return {
  id = "statusline.git-slow",
  title = "The git segment with a slow git and in a worktree: the editor stays usable, the branch is the one shown",
  task = "ui.nvim/abnahme-runde-ui-nvim-im-echten-editor",
  engine = "rpc",
  requires = {
    { lua = [[vim.fn.has("win32") == 0]], reason = "the held git is a POSIX shell script" },
  },
  limits = { wait = 20000 },
  steps = {
    {
      lua = [[
      vim.opt.shortmess:append("I")
      vim.o.swapfile = false
      vim.o.laststatus = 2
      _G.clip = {}
      vim.g.clipboard = {
        name = "sheet",
        copy = {
          ["+"] = function(lines) _G.clip = lines end,
          ["*"] = function(lines) _G.clip = lines end,
        },
        paste = { ["+"] = function() return _G.clip end, ["*"] = function() return _G.clip end },
      }
      _G.msgs = {}
      vim.notify = function(msg) _G.msgs[#_G.msgs + 1] = tostring(msg) end
      _G.said = function(text) return table.concat(_G.msgs, "\n"):find(text, 1, true) ~= nil end
      _G.floating = function() return vim.api.nvim_win_get_config(0).relative ~= "" end
      local fixtures = vim.fn.getcwd() .. "/TESTS/sheets/fixtures/"
      dofile(fixtures .. "git_repo.lua")
      _G.repo.commit("first")
      _G.repo.branch("feature")
      _G.worktree = _G.repo.dir .. "-worktree"
      _G.repo.git({ "worktree", "add", "-q", "-b", "topic/x", _G.worktree })
      _G.head = function(dir)
        return vim.fn.readfile((dir or _G.repo.dir) .. "/.git/HEAD")[1]
      end
      dofile(fixtures .. "slow_git.lua")
      vim.cmd.cd(_G.repo.dir)
      vim.cmd.edit(_G.repo.dir .. "/file.txt")
      require("ui").setup({ vim_ui = true })
      require("ui.statusline.render").enable({
        order = { "git_clickable" },
        modules = { git_clickable = require("ui.statusline.modules.git_clickable") },
      })
      vim.b.gitsigns_head = "main"
      vim.b.gitsigns_status_dict = { head = "main", root = _G.repo.dir }
      vim.cmd.redrawstatus()]],
      note = "a repository with the branches main and feature and a worktree on topic/x; a git that can be held",
    },
    { lua = [[_G.slow.hold("for-each-ref")]], note = "listing the branches hangs from now on" },
    { input = "<LeftMouse><2,22>", note = "left click on the branch" },
    { wait = [[_G.slow.called("for-each-ref") == 1]], note = "git is at it" },
    { input = "otyped meanwhile<Esc>", note = "the user goes on typing" },
    {
      wait = [[vim.api.nvim_get_current_line() == "typed meanwhile" and vim.api.nvim_get_mode().mode == "n"]],
      note = "the text is in the buffer while git still hangs",
    },
    { expect = "not _G.floating()", note = "no picker yet" },
    { lua = [[vim.cmd("silent undo"); _G.slow.hold("checkout"); _G.slow.release("for-each-ref")]] },
    { wait = "_G.floating()", note = "git has answered: the branches are offered" },
    { keys = "f", note = "feature" },
    { wait = [[_G.slow.called("checkout") == 1]], note = "the checkout runs, and hangs" },
    { input = "otyped again<Esc>" },
    {
      wait = [[vim.api.nvim_get_current_line() == "typed again" and vim.api.nvim_get_mode().mode == "n"]],
      note = "the editor is usable here too",
    },
    {
      expect = [[_G.head() == "ref: refs/heads/main" and #_G.msgs == 0]],
      note = "still on main, and nothing claims otherwise",
    },
    { lua = [[vim.cmd("silent undo"); _G.slow.release("checkout")]] },
    { wait = [[_G.said("Switched to branch feature")]], note = "now it is said" },
    { expect = [[_G.head() == "ref: refs/heads/feature"]], note = "and true" },
    {
      lua = [[
      vim.cmd.edit(_G.worktree .. "/file.txt")
      vim.b.gitsigns_head = "topic/x"
      vim.b.gitsigns_status_dict = { head = "topic/x", root = _G.worktree }
      vim.cmd.redrawstatus()
      _G.msgs = {}]],
      note = "a file of the worktree, the cwd stays in the main checkout",
    },
    { hl = { row = 23, col = 4, group = "StatusLine" }, note = "the segment is drawn" },
    { input = "<RightMouse><4,22>", note = "right click on the branch" },
    { wait = "_G.floating()", note = "the segment's menu" },
    { keys = "j<CR>", note = "Copy branch name" },
    { wait = [[_G.said("Copied: topic/x")]], note = "the branch the segment shows" },
    { expect = [[vim.deep_equal(_G.clip, { "topic/x" })]], note = "is in the clipboard" },
    { lua = [[_G.repo.git({ "branch", "wanted" }); _G.msgs = {}]] },
    { input = "<LeftMouse><4,22>", note = "left click: switch the worktree" },
    { wait = "_G.floating()" },
    {
      expect = [[table.concat(vim.api.nvim_buf_get_lines(0, 0, -1, false)):find("current: topic/x", 1, true) ~= nil]],
      note = "it knows the worktree's branch as the current one",
    },
    { keys = "w", note = "wanted" },
    { wait = [[_G.said("Switched to branch wanted")]] },
    {
      expect = [[vim.trim(_G.repo.git({ "-C", _G.worktree, "symbolic-ref", "--short", "HEAD" })) == "wanted"
        and _G.head() == "ref: refs/heads/feature"]],
      note = "the worktree has switched, the main checkout has not",
    },
    {
      lua = [[
      vim.cmd.cd(_G.worktree)
      _G.clip, _G.msgs = {}, {}]],
      note = "the cwd in the worktree as well",
    },
    { input = "<RightMouse><4,22>" },
    { wait = "_G.floating()" },
    { keys = "j<CR>" },
    {
      wait = [[_G.said("Copied: wanted") and vim.deep_equal(_G.clip, { "wanted" })]],
      note = "the same there",
    },
  },
}
