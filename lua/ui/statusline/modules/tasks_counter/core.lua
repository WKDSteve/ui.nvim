---@module 'ui.statusline.modules.tasks_counter.core'
--- State, cache and rendering of the `tasks_counter` segment.
---
--- The statusline redraws on nearly every keystroke, so `render()` only ever
--- reads a table: it never touches a file, resolves a path or starts a job
--- itself. When the cached result is missing or older than `ttl_ms` it
--- *schedules* a refresh (so the filesystem work happens after the redraw,
--- not inside it) and keeps showing the old number until the new one lands.
--- The refresh reads through `vim.uv` callbacks and redraws the statusline
--- only if the numbers actually changed.
---
--- A result belongs to one (vault, area) pair. `DirChanged` drops it -- the
--- old project's count must never show next to the new project's name -- and
--- a generation counter makes a slow read that was started before the
--- change discard its own result instead of overwriting the new state.

local config = require("ui.statusline.modules.tasks_counter.config")
local source = require("ui.statusline.modules.tasks_counter.source")
local Autocmd = require("lib.nvim.bindings.autocmd")

local uv = vim.uv or vim.loop

local M = {}

---@class Ui.Tasks.State
---@field counts Ui.Tasks.Counts|nil # last result for the current project; nil = nothing to show
---@field loaded_at integer|nil # ms timestamp of the last finished refresh (also after a failed one)
---@field scheduled boolean # a refresh is queued or running
---@field gen integer # bumped by every invalidate/refresh; a late result from an older one is dropped
---@field vault string|nil # vault the cached result was read from (for the write watcher)
---@field area string|nil # area the cached result was read from (for `User TasksChanged`)
---@field reading boolean # a read has started and has not finished
---@field again boolean # something was written while that read ran: read once more after it
local state = {
  counts = nil,
  loaded_at = nil,
  scheduled = false,
  gen = 0,
  vault = nil,
  area = nil,
  reading = false,
  again = false,
}

---@return integer
local function now_ms()
  return math.floor(uv.hrtime() / 1e6)
end

---@param a Ui.Tasks.Counts|nil
---@param b Ui.Tasks.Counts|nil
---@return boolean
local function same(a, b)
  if a == nil or b == nil then
    return a == b
  end
  return a.total == b.total and a.urgent == b.urgent and a.blocked == b.blocked
end

---@return nil
local function redraw()
  pcall(function()
    vim.cmd("redrawstatus")
  end)
end

---@type fun()
local schedule_refresh

--- Resolve vault + area and read the numbers. Runs from `vim.schedule`, never
--- from inside a redraw, because resolving does a few `stat` calls.
---@return nil
function M.refresh()
  local cfg = config.get()
  state.gen = state.gen + 1
  local gen = state.gen
  state.scheduled = true
  state.reading, state.again = true, false

  local vault, area

  ---@param counts Ui.Tasks.Counts|nil
  local function finish(counts)
    if gen ~= state.gen then
      return
    end
    state.scheduled, state.reading = false, false
    state.loaded_at = now_ms()
    state.vault, state.area = vault, area
    local changed = not same(counts, state.counts)
    state.counts = counts
    if changed then
      redraw()
    end
    if state.again then
      state.loaded_at = nil
      schedule_refresh()
    end
  end

  vault = config.resolve_vault(cfg)
  area = vault and config.resolve_area(cfg) or nil
  if not vault or not area then
    vault, area = nil, nil
    return finish(nil)
  end

  local started = pcall(
    source.load,
    cfg.source,
    { vault = vault, area = area, max_files = cfg.max_files },
    function(tasks)
      -- luv callback (fast context): hop back before touching any state.
      vim.schedule(function()
        local counts = nil
        if type(tasks) == "table" then
          counts = source.tally(tasks, cfg.statuses, cfg.urgent_prio)
        end
        finish(counts)
      end)
    end
  )
  if not started then
    -- A read that cannot even start (libuv refuses the path) never calls back: without this the
    -- refresh would stay "scheduled" for good and the segment would stop updating.
    finish(nil)
  end
end

--- Queue a refresh unless one is already queued. Idempotent, cheap.
---@return nil
schedule_refresh = function()
  if state.scheduled then
    return
  end
  state.scheduled = true
  local gen = state.gen
  vim.schedule(function()
    -- An invalidate in between bumped `gen` and queued its own refresh.
    if gen == state.gen then
      M.refresh()
    end
  end)
end

--- Whether the autocmds below are registered. They are created on the first
--- render, not on `require`: the segment is opt-in, so nothing should run
--- before a statusline actually asks for it.
local registered = false

--- Forget the cached result (project switched, config changed) and queue a
--- fresh read. The old number is dropped, not kept: it may belong to another
--- project.
---@return nil
function M.invalidate()
  state.gen = state.gen + 1
  state.counts = nil
  state.loaded_at = nil
  state.scheduled, state.reading, state.again = false, false, false
  -- the old pair belongs to the project that was left: an event of the new one (`TasksChanged`) would be compared with
  -- it and dropped while the read for the new project is still in flight
  state.vault, state.area = nil, nil
  if registered then
    schedule_refresh()
  end
end

--- Mark the cached result stale but keep showing it, so the number does not
--- blink out while the new one is being read (a vault file was saved). A read
--- that is under way may have seen the old file: one more follows it.
---@return nil
function M.touch()
  state.loaded_at = nil
  state.again = state.reading
  if registered then
    schedule_refresh()
  end
end

--- Whether the saved `file` lies below `vault`, as they are written or without the links on the way: with the working
--- directory in a linked vault (on macOS every path below `/tmp` or `/var` is one) the name of a buffer is the one the
--- link leads to.
---@param file string  full name of a file that exists
---@param vault string
---@return boolean
local function in_vault(file, vault)
  local function below(f, dir)
    f = vim.fs.normalize(f, { expand_env = false }):lower()
    dir = vim.fs.normalize(dir, { expand_env = false }):lower()
    return vim.startswith(f, dir .. "/")
  end
  if below(file, vault) then
    return true
  end
  local real_file, real_vault = uv.fs_realpath(file), uv.fs_realpath(vault)
  return real_file ~= nil and real_vault ~= nil and below(real_file, real_vault)
end

---@return nil
local function ensure_autocmds()
  if registered then
    return
  end
  registered = true

  local group = Autocmd.group("UiStatuslineTasksCounter", true)

  Autocmd.create("DirChanged", function()
    M.invalidate()
  end, {
    group = group,
    desc = "ui.statusline: tasks_counter drops its count when the project changes",
  })

  -- Re-read right after a Markdown file inside the vault is saved, so
  -- `:MyPlugins task done` (or a hand edit) shows without waiting for the
  -- TTL. The path test is a plain prefix compare on already-known state.
  Autocmd.create("BufWritePost", function(args)
    local cfg = config.get()
    local vault = state.vault
    if not cfg.watch_writes or not args.match then
      return
    end
    if not vault then
      -- a read is in flight (the project just changed): it may have seen the file before this save
      if state.reading then
        M.touch()
      end
      return
    end
    -- `match` is the full name; `file` is relative to the cwd when the file was opened that way
    if in_vault(args.match, vault) then
      M.touch()
    end
  end, {
    group = group,
    pattern = "*.md",
    desc = "ui.statusline: tasks_counter re-reads after a vault Markdown file is saved",
  })

  -- tasks.nvim writes its files without a buffer, so no BufWritePost: it says
  -- `{ vault, areas, slugs }` after an index changed. One event, one read;
  -- another vault or other areas are none of this segment's business.
  Autocmd.create("User", function(args)
    if not config.get().watch_writes then
      return
    end
    local data = type(args.data) == "table" and args.data or {}
    if state.vault and type(data.vault) == "string" then
      if vim.fs.normalize(data.vault):lower() ~= vim.fs.normalize(state.vault):lower() then
        return
      end
      -- without regard to case, like the vault: on Windows the folder of the cwd may be spelled differently
      local area = tostring(state.area):lower()
      local mine = type(data.areas) ~= "table"
      for _, name in ipairs(mine and {} or data.areas) do
        mine = mine or tostring(name):lower() == area
      end
      if not mine then
        return
      end
    end
    M.touch()
  end, {
    group = group,
    pattern = "TasksChanged",
    desc = "ui.statusline: tasks_counter re-reads after tasks.nvim changed the area",
  })
end

---@param n integer
---@param label string
---@param hl string
---@return string
local function chunk(n, label, hl)
  return ("%#" .. hl .. "#" .. label .. n .. " ")
end

--- The statusline text. Pure reads of `state`; see the module header.
---@return string
function M.render()
  ensure_autocmds()
  local cfg = config.get()

  if state.loaded_at == nil or (now_ms() - state.loaded_at) >= cfg.ttl_ms then
    schedule_refresh()
  end

  local counts = state.counts
  if not counts or (counts.total == 0 and cfg.hide_zero) then
    return ""
  end

  -- `%` is the statusline's escape character: a host-supplied prefix must
  -- not be able to open a format item.
  local out = " %#St_TasksCounter#" .. (cfg.prefix:gsub("%%", "%%%%")) .. counts.total .. " "
  if cfg.breakdown then
    if counts.urgent > 0 then
      out = out .. chunk(counts.urgent, "P1:", "St_TasksUrgent")
    end
    if counts.blocked > 0 then
      out = out .. chunk(counts.blocked, "B:", "St_TasksBlocked")
    end
  end
  return out
end

--- A copy of the cached state, for specs and `:checkhealth`.
---@return { counts: Ui.Tasks.Counts|nil, loaded_at: integer|nil, scheduled: boolean, vault: string|nil }
function M.snapshot()
  return {
    counts = state.counts and vim.deepcopy(state.counts) or nil,
    loaded_at = state.loaded_at,
    scheduled = state.scheduled,
    vault = state.vault,
  }
end

--- Back to the cold state, as before the first render. Specs only.
---@return nil
function M._reset()
  state.gen = state.gen + 1
  state.counts = nil
  state.loaded_at = nil
  state.scheduled, state.reading, state.again = false, false, false
  state.vault, state.area = nil, nil
end

return M
