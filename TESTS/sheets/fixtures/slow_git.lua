-- TESTS/sheets/fixtures/slow_git.lua -- a `git` first on PATH that a sheet can hold (statusline-git-slow.sheet.lua).
-- Not a sheet; a step runs it with `dofile`. The script writes the subcommand of every call to a log and, while the
-- file `hold.<subcommand>` exists, waits before it hands over to the real git: a git as slow as in a big repository,
-- for exactly as long as the sheet looks. It looks for the subcommand among the arguments (`lib.nvim.git` puts
-- options in front of it) and stops waiting when the editor is gone. POSIX sh; the sheet is a skip on Windows.
--
-- Sets `_G.slow`: `hold(verb)`, `release(verb)`, `called(verb)` (how often).

-- luacheck: globals vim

local real = vim.fn.exepath("git")
local dir = vim.fs.normalize(vim.fn.tempname())
vim.fn.mkdir(dir, "p")
vim.fn.writefile({
  "#!/bin/sh",
  "verb=",
  'for arg in "$@"; do',
  '  case "$arg" in for-each-ref|checkout|status) verb=$arg; break ;; esac',
  "done",
  ("echo \"$verb\" >> '%s/log'"):format(dir),
  ('while [ -n "$verb" ] && [ -e \'%s/hold.\'"$verb" ] && kill -0 %d 2>/dev/null; do sleep 0.05; done'):format(
    dir,
    vim.fn.getpid()
  ),
  ("exec '%s' \"$@\""):format(real),
}, dir .. "/git")
vim.fn.setfperm(dir .. "/git", "rwx------")
vim.env.PATH = dir .. ":" .. vim.env.PATH

_G.slow = {
  hold = function(verb)
    vim.fn.writefile({}, dir .. "/hold." .. verb)
  end,
  release = function(verb)
    vim.fn.delete(dir .. "/hold." .. verb)
  end,
  called = function(verb)
    if vim.fn.filereadable(dir .. "/log") == 0 then
      return 0
    end
    return #vim.tbl_filter(function(line)
      return line == verb
    end, vim.fn.readfile(dir .. "/log"))
  end,
}
