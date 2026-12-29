---@module 'ui.statusline.modules.git_clickable'
--- The catalog's plain `git` segment (`ui.statusline.utils.primitives.git`),
--- wrapped with two mouse actions: a left click switches branches, a right
--- click opens a context menu with the same switch plus two read-only
--- actions. Neither needs gitsigns or any git plugin beyond a `git`
--- executable on `$PATH` -- gitsigns.nvim is what `primitives.git()`'s own
--- rendered text needs, not this module's clicks.
---
--- Branch listing/checkout go through `lib.nvim.git` (GS-15) instead of a
--- raw `vim.fn.systemlist`: the original had no `-C`/`opts.dir` support, and
--- `systemlist` folds a failed command's stderr into its output, so every
--- failure notification here quoted git's own diagnosis. Every git call
--- here is `lib.nvim.git.run_async` (it reports stderr too, so a failed
--- checkout still names git's real reason) -- a click never blocks the
--- editor; the current branch for the right-click menu comes from
--- `.git/HEAD` without any process.
---
--- Left click delegates to `gitsuite.features.branch.switch()` when
--- gitsuite.nvim is loaded (its own picker: pickers.nvim when available,
--- `vim.ui.select` otherwise, plus the `GitsuiteBranchSwitched` event other
--- plugins hook) -- soft, via `ui.util.soft_require`, never a hard
--- dependency (K-5c: the two plugins would otherwise reference each other,
--- ui.nvim -> gitsuite and gitsuite -> ui.contextmenu). Without gitsuite
--- this module keeps its own bare `vim.ui.select` picker, unchanged.

local git = require("lib.nvim.git")
local soft = require("ui.util.soft_require")
local primitives = require("ui.statusline.utils.primitives")
local clickable = require("ui.statusline.utils.clickable")
local notify = require("lib.nvim.notify").create("[ui.statusline.modules.git_clickable]")

--- The top directory of the repository the cwd is in; `nil` outside of one, and when the folder of the cwd was
--- deleted (`getcwd()` is empty then, which `vim.fs.root` raises for).
---@return string|nil
local function cwd_root()
  local cwd = vim.fn.getcwd()
  return cwd ~= "" and vim.fs.root(cwd, ".git") or nil
end

--- The top directory of the repository the clicked segment names, when that is
--- not the one of the cwd; `nil` when the cwd is right. The segment shows the
--- branch of the buffer (gitsigns), and a file of another repository or of a
--- linked worktree is open often enough: a click must act on what it shows.
--- Also when that folder is gone by now: git then says so, while the cwd would
--- be another repository.
---@return string|nil
local function shown_dir()
  local win = vim.o.laststatus == 3 and 0 or vim.fn.getmousepos().winid
  if win ~= 0 and not vim.api.nvim_win_is_valid(win) then
    win = 0
  end
  local status = vim.b[vim.api.nvim_win_get_buf(win)].gitsigns_status_dict
  local root = type(status) == "table" and status.root or nil
  if type(root) ~= "string" or root == "" then
    return nil
  end
  local here = cwd_root()
  if here and vim.uv.fs_realpath(here) == vim.uv.fs_realpath(root) then
    return nil
  end
  return root
end

--- The branch HEAD points at, read from `<gitdir>/HEAD` instead of asking a
--- `git symbolic-ref` process (~100 ms of a frozen editor per right click on
--- Windows). `nil` for a detached HEAD, a HEAD outside `refs/heads/`, or no
--- repository above the cwd -- the cases `symbolic-ref --short` reports
--- nothing for as well. A linked worktree or submodule has a `.git` *file*
--- naming the real git directory.
---@param dir string|nil  the top directory of the repository; nil: the one the cwd is in
---@return string|nil
local function head_branch(dir)
  local top = dir or cwd_root()
  if not top then
    return nil
  end
  local dotgit = top .. "/.git"
  local gitdir = dotgit
  if vim.fn.isdirectory(dotgit) == 0 then
    local fd = io.open(dotgit, "rb")
    if not fd then
      return nil
    end
    local text = fd:read("*a") or ""
    fd:close()
    local target = text:match("^gitdir:%s*(.-)%s*$")
    if not target or target == "" then
      return nil
    end
    gitdir = (target:match("^/") or target:match("^%a:[/\\]")) and target or (top .. "/" .. target)
  end
  local fd = io.open(gitdir .. "/HEAD", "rb")
  if not fd then
    return nil
  end
  local head = fd:read("*a") or ""
  fd:close()
  local branch = head:match("^ref:%s*refs/heads/(.-)%s*$")
  return (branch and branch ~= "") and branch or nil
end

--- The pending branch listing of the latest left click. A second click
--- before the first listing came back stops it: only the newest click may
--- open a picker (an older answer arriving late would stack a second one).
---@type { stop: fun() }|nil
local pending_list = nil
local list_generation = 0

--- Every local branch and the current one, from ONE asynchronous
--- `git for-each-ref` (`%(HEAD)` marks the checked-out branch with `*`) --
--- the editor stays responsive while git runs. `on_done(nil, err)` when git
--- itself failed (not a repository, git not on `$PATH`); an empty list when
--- the repository has no commits yet.
---@param dir string|nil  the cwd when nil
---@param on_done fun(branches: string[]|nil, current: string|nil, err: string|nil)
---@return nil
local function list_branches_async(dir, on_done)
  if pending_list then
    pcall(pending_list.stop)
  end
  list_generation = list_generation + 1
  local generation = list_generation
  pending_list = git.run_async(
    {
      "for-each-ref",
      "--sort=-creatordate",
      "--format=%(HEAD)%(refname:strip=2)",
      "refs/heads/",
    },
    dir and { dir = dir } or nil,
    function(res)
      if generation ~= list_generation then
        return
      end
      pending_list = nil
      if res.code ~= 0 then
        on_done(nil, nil, vim.trim(res.stderr or ""))
        return
      end
      local branches, current = {}, nil
      for line in vim.gsplit(res.stdout or "", "\n", { plain = true, trimempty = true }) do
        local mark, name = line:sub(1, 1), vim.trim(line:sub(2))
        if name ~= "" then
          branches[#branches + 1] = name
          if mark == "*" then
            current = name
          end
        end
      end
      on_done(branches, current, nil)
    end
  )
end

--- `git checkout <name>`, asynchronous: the result (with git's own stderr on
--- failure) arrives as a notification once git is done.
---@param name string
---@param dir string|nil  the cwd when nil
---@return nil
local function checkout(name, dir)
  if name == "" or name:sub(1, 1) == "-" then
    notify.error(("git checkout: invalid revision %s"):format(vim.inspect(name)))
    return
  end
  -- The `--`: a branch that is gone by now must not be taken for a file of that name, which git would then restore.
  git.run_async({ "checkout", name, "--" }, dir and { dir = dir } or nil, function(res)
    if res.code ~= 0 then
      local why = vim.trim(res.stderr or "")
      if why == "" then
        why = ("exit code %d"):format(res.code)
      end
      notify.error(("git checkout %s failed: %s"):format(name, why))
      return
    end
    notify.info("Switched to branch " .. name)
  end)
end

--- The bare fallback picker: a plain `vim.ui.select` over every local
--- branch. No preview, no fly-out -- `checkout` is a real filesystem/index
--- operation, not something to fire speculatively per row the way the theme
--- picker's `:colorscheme` preview can.
---
--- Opens once the asynchronous branch listing is back; nothing here blocks
--- the editor (`testing perf`, sheet statusline.git-branch: the synchronous
--- listing plus `symbolic-ref` and `checkout` froze it for ~400 ms per
--- switch).
---
--- Used only when gitsuite.nvim is not loaded -- see `switch_branch` below.
---@param dir string|nil  the cwd when nil
---@return nil
local function select_and_checkout(dir)
  list_branches_async(dir, function(branches, current, err)
    if not branches then
      local detail = (err and err ~= "") and (": " .. err) or ""
      notify.warn("No git branches found (not a git repo, or git not on $PATH)" .. detail)
      return
    end
    if #branches == 0 then
      notify.warn("No git branches found (repository has no commits yet)")
      return
    end

    vim.ui.select(branches, {
      prompt = "Switch branch" .. (current and (" (current: " .. current .. ")") or ""),
    }, function(choice)
      if choice and choice ~= current then
        checkout(choice, dir)
      end
    end)
  end)
end

--- Left click / context-menu "Switch branch": `gitsuite.features.branch.switch()`
--- when gitsuite.nvim is loaded, `select_and_checkout` above otherwise --
--- also for a repository that is not the one of the cwd, the only one
--- gitsuite's switch knows.
---@param dir string|nil  the cwd when nil
---@return nil
local function switch_branch(dir)
  local gitsuite_branch = dir == nil and soft.try("gitsuite.features.branch")
  if gitsuite_branch then
    gitsuite_branch.switch()
    return
  end
  select_and_checkout(dir)
end

--- Right click: the same switch, plus copy-branch-name and a details popup
--- -- `ui.contextmenu`, this plugin's own builder API and the one every
--- sibling migrated to, rather than a bespoke float.
---
--- Required here rather than at module load: this file is pulled in on the
--- first statusline redraw, and `ui.contextmenu` reaches `ui.kit.menu`
--- behind it -- no reason to pay for the kit unless someone right-clicks.
---
--- It used to require `lib.nvim.contextmenu`, the pre-migration copy. That
--- was not only the wrong module but the wrong *behaviour*: the lib copy has
--- no `set_enabled`, so a host that had switched the menu off with
--- `ui.setup({ menu = false })` still got one here.
---@return nil
local function open_context_menu()
  local contextmenu = require("ui.contextmenu")

  -- Only the name of the current branch, read from `.git/HEAD` (no process):
  -- the list is the switcher's business, and the menu must open at once.
  local dir = shown_dir()
  local current = head_branch(dir)
  local items = {}
  contextmenu.group(
    items,
    contextmenu.entry(true, "Switch branch", function()
      switch_branch(dir)
    end),
    contextmenu.entry(current ~= nil, "Copy branch name", function()
      -- Without a provider (a bare Linux) writing `+` keeps nothing and raises nothing.
      if vim.fn.has("clipboard") ~= 1 then
        vim.fn.setreg('"', current)
        notify.error(
          "No clipboard provider (see :h clipboard); in the unnamed register: " .. current
        )
        return
      end
      vim.fn.setreg("+", current)
      notify.info("Copied: " .. current)
    end),
    contextmenu.entry(true, "Details", function()
      git.run_async({ "status", "--short", "--branch" }, dir and { dir = dir } or nil, function(res)
        local text = vim.trim(res.stdout or "")
        if res.code ~= 0 then
          text = vim.trim(text .. "\n" .. (res.stderr or ""))
        end
        notify.info(text)
      end)
    end)
  )

  contextmenu.open(items)
end

-- No `dbl` handler: Neovim's click protocol calls this function once per
-- physical click, `clicks` naming which one it was, NOT once per completed
-- gesture -- the first click of a double click still fires with clicks == 1
-- before the second one arrives with clicks == 2 (the exact "warn if you
-- map both <LeftMouse> and <2-LeftMouse>" gotcha, here in the statusline
-- click protocol's own numbering rather than a keymap). A `dbl` here would
-- have opened `ui.statusline.menu` on top of the branch switcher
-- (this module's own `l`) just opened for that same gesture's first click.
-- Right click already reaches a menu (this module's own, below) without
-- that collision, so double click is left to just run `l` again --
-- redundant with a plain second click, but never two floats fighting over
-- the same gesture.
return clickable.wrap(primitives.git, {
  l = function()
    switch_branch(shown_dir())
  end,
  r = open_context_menu,
})
