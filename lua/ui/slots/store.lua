---@module 'ui.slots.store'
-- handrolled-ok: one event channel with id-based unsubscribe and per-listener pcall; too small for lib.nvim.hooks
--- The slot table: which number holds which action, which slots are fixed, and
--- how the rest is kept on disk. No windows, no keymaps; the views and the
--- commands sit on top and subscribe to `on_change`.
---
--- Two kinds of slot:
---
---   * **fixed** -- from `setup({ slots = { [3] = ... } })`. They keep their
---     number, may carry any kind (`cmd`, `lua` included), are never written
---     and cannot be changed or cleared through the store.
---   * **dynamic** -- everything added at runtime. They are written to
---     `stdpath("data")/ui/slots/<scope>.json`, one file per scope (`global`,
---     or one per project root), but only when their kind is persistable.
---
--- There is no upper bound on the number. `add()` takes the lowest free
--- positive number, a cleared slot leaves a gap, and `list()` holds only
--- occupied slots in ascending order.
---
--- The data file is treated as untrusted input: a size cap before reading, the
--- format marker checked, every entry validated, strings capped, and entries of
--- a kind that is not persistable dropped (reported once) -- a file that was
--- copied or edited elsewhere can never introduce a `cmd` or `lua` slot. A file
--- at the path that is not ours is never overwritten: persistence for that
--- scope is switched off and the reason reported once.
---
--- The file is shared: another Neovim of the same project, or a sync tool, may
--- have changed it since it was read. `flush()` reads it again first and writes
--- only what was changed HERE over it (`S.seen`, `S.changed`): a slot that came,
--- changed or went elsewhere is taken over, one that was deleted here stays
--- deleted, and where both sides changed the same slot the later write wins.
---
--- Writes are batched over `save_delay_ms`, go through `ui.util.safe_write`
--- (lib.nvim: temp file, then rename; in place where a rename will not do), and `flush()`
--- runs on `VimLeavePre` (wired by `ui.slots`) and before the scope changes. A failed write is reported and
--- the slots stay dirty, so the next change tries again; nothing here claims
--- "saved" before the write succeeded.

require("ui.slots.@types")

local config = require("ui.slots.config")

local uv = vim.uv or vim.loop

local M = {}

local FORMAT = "ui.slots"
local VERSION = 1
-- Larger numbers are never produced by `add()`; a data file naming one is
-- corrupt or hostile and the entry is dropped.
local MAX_N = config.MAX_N
-- How long a save waits for another Neovim that is saving the same file.
local LOCK_WAIT_MS = 1000
-- Above 2^53 a double no longer holds every integer, and lib.nvim's JSON
-- encoder refuses such a number up to 2^64 (above that it is a float again).
-- One of them would fail the write of all slots.
local EXACT_MAX, INTEGER_MAX = 2 ^ 53, 2 ^ 64

---@class Ui.Slots.Store.State
---@field fixed table<integer, Ui.Slots.Slot>
---@field dynamic table<integer, Ui.Slots.Slot>
---@field path string|nil            # data file of the loaded scope; nil when not persisted
---@field root string|nil            # project root of the loaded scope (nil for "global")
---@field blocked string|nil         # why persistence is off for this scope
---@field dirty boolean
---@field gen integer                # bumped on every scope change; discards an overtaken save
---@field save Lib.Debounce.Handle|nil   # the batching debounce of `touch()`
---@field save_ms integer|nil        # the window `save` was built with
---@field listeners table<integer, fun(event: string, n: integer|nil)>
---@field next_listener integer
---@field reported table<string, boolean>
---@field seen table<integer, Ui.Slots.Slot>  # the slots of the data file as last read or written
---@field changed table<integer, true|table>  # numbers changed here since then; a table is the patch of `update()`
---@field moved table<integer, integer>  # number given up for another slot -> number instead, during one `set()`
---@field refused table<integer, true>  # slots the encoder refused, told once
local S = {
  fixed = {},
  dynamic = {},
  path = nil,
  root = nil,
  blocked = nil,
  dirty = false,
  gen = 0,
  save = nil,
  save_ms = nil,
  listeners = {},
  next_listener = 1,
  reported = {},
  seen = {},
  changed = {},
  moved = {},
  refused = {},
}

---@param msg string
---@param level integer|nil
local function say(msg, level)
  vim.schedule(function()
    vim.notify("[ui.slots] " .. msg, level or vim.log.levels.WARN)
  end)
end

--- Report a message once per distinct text for the life of the process.
---@param msg string
---@param level integer|nil
local function say_once(msg, level)
  if S.reported[msg] then
    return
  end
  S.reported[msg] = true
  say(msg, level)
end

---@param event string
---@param n integer|nil
local function emit(event, n)
  S.rev = (S.rev or 0) + 1
  if event == "reload" then
    S.reloads = (S.reloads or 0) + 1
  end
  for _, fn in pairs(S.listeners) do
    pcall(fn, event, n)
  end
end

---@param n number
---@return boolean
local function too_large(n)
  local size = math.abs(n)
  return size > EXACT_MAX and size <= INTEGER_MAX
end

--- The keys of an object in a JSON file are text. A table with number keys that
--- is no list without a gap gets them as text here: some versions of lib.nvim's
--- encoder take such a table for a broken list and refuse it. When a number and
--- a text key would meet (`[1]` and `["1"]`), the table stays as it is.
---@param t table
---@return table
---@return string|nil clash  # the key two entries would share
local function text_keys(t)
  if vim.islist(t) then
    return t
  end
  local encode = require("lib.nvim.json").encode
  local out = {}
  for k, v in pairs(t) do
    local name = type(k) == "number" and encode(k) or k
    if out[name] ~= nil then
      return t, tostring(name)
    end
    out[name] = v
  end
  return out
end

--- The first table in `v` whose number keys `clean()` could not turn into text,
--- as a message; nil when there is none.
---@param v any
---@param name string
---@return string|nil
local function key_clash(v, name)
  if type(v) ~= "table" then
    return nil
  end
  local _, key = text_keys(v)
  if key then
    return ('two keys of %s are written as "%s"'):format(name, key)
  end
  for k, x in pairs(v) do
    local problem = key_clash(x, name .. "." .. tostring(k))
    if problem then
      return problem
    end
  end
  return nil
end

--- A value is safe to write as JSON when it is a string, a finite number that
--- is not `too_large`, a boolean, or a table of such (no functions, no cycles).
--- Returns the cleaned copy, or nil when the value cannot be kept.
---@param v any
---@param depth integer
---@param name? string    # where `v` sits, for `lost`
---@param lost? string[]  # collects the places of the numbers that were too large
---@return any
local function clean(v, depth, name, lost)
  local t = type(v)
  if t == "string" or t == "boolean" then
    return v
  elseif t == "number" then
    if v ~= v or v == math.huge or v == -math.huge then
      return nil
    end
    if too_large(v) then
      if lost then
        lost[#lost + 1] = name
      end
      return nil
    end
    return v
  elseif t == "table" and depth < 8 then
    -- A JSON null decodes to lib.lua.null.NULL, an empty table with a
    -- metatable: it is "no value", not an empty table.
    if getmetatable(v) ~= nil then
      return nil
    end
    local out = {}
    for k, x in pairs(v) do
      local kind = type(k)
      if kind == "number" and k ~= math.huge and k ~= -math.huge and too_large(k) then
        if lost then
          lost[#lost + 1] = ("%s, a key"):format(name or "?")
        end
      elseif kind == "string" or kind == "number" then
        local c = clean(x, depth + 1, lost and ("%s.%s"):format(name, tostring(k)), lost)
        if c ~= nil then
          out[k] = c
        end
      end
    end
    return (text_keys(out))
  end
  return nil
end

--- One line about the numbers `clean()` left out: the first place and how many.
---@param lost string[]
---@return string
local function lost_text(lost)
  table.sort(lost)
  -- A place is built from the file's own keys: one line, and not longer.
  local first = lost[1]:gsub("%c", " ")
  if #first > 100 then
    first = first:sub(1, 100) .. "…"
  end
  local more = #lost > 1 and (" and %d more"):format(#lost - 1) or ""
  return ("%s%s (a number beyond 2^53 is not exact)"):format(first, more)
end

--- The first string in `v` (nested tables included) that is longer than `max`,
--- as a message; nil when none is. Read and write side use the same rule, so
--- nothing is saved that a restart would drop.
---@param v any
---@param max integer
---@param name string
---@param depth integer
---@return string|nil
local function long_field(v, max, name, depth)
  if type(v) == "string" then
    if #v > max then
      return ("field '%s' is longer than %d bytes"):format(name, max)
    end
  elseif type(v) == "table" and depth < 8 then
    for k, x in pairs(v) do
      local problem = long_field(x, max, name .. "." .. tostring(k), depth + 1)
      if problem then
        return problem
      end
    end
  end
  return nil
end

---@param kind string
---@return boolean
local function persistable(kind)
  if vim.tbl_contains(config.get().persistable_kinds, kind) then
    return true
  end
  -- A kind registered by a host can ask for it itself (`persist = true`).
  return require("ui.slots.kinds.registry").persists(kind)
end

--- Shallow-validate a slot table handed to `set`/`add`.
---@param slot any
---@return boolean ok
---@return string|nil err
local function check_slot(slot)
  if type(slot) ~= "table" then
    return false, "a slot is a table"
  end
  if type(slot.kind) ~= "string" or slot.kind == "" then
    return false, "a slot needs a kind"
  end
  return true
end

--- A slot that would be saved must be readable again: same limit as `read_entry`.
---@param slot table
---@return string|nil
local function check_limits(slot)
  if not persistable(slot.kind) then
    return nil
  end
  return long_field(slot, config.get().max_string_len, "slot", 0)
end

---@param n any
---@return boolean
local function valid_n(n)
  return type(n) == "number" and n >= 1 and n <= MAX_N and n == math.floor(n)
end

--- A slot as the outside sees it: a copy, with its number and `fixed` flag.
---@param n integer
---@param slot table
---@param fixed boolean
---@return Ui.Slots.Slot
local function present(n, slot, fixed)
  local copy = vim.deepcopy(slot)
  copy.n = n
  copy.fixed = fixed or nil
  return copy
end

-- Persistence -----------------------------------------------------------

---@return string
local function data_dir()
  local custom = config.get().data_dir
  if type(custom) == "string" and custom ~= "" then
    -- normalize() expands "~" and environment variables; mkdir/writefile do not.
    -- Absolute, so a pending write cannot land in another directory after a :cd.
    -- Once: a "$" that is still there is part of a name.
    local absolute = vim.fn.fnamemodify(vim.fs.normalize(custom), ":p")
    return vim.fs.normalize(absolute, { expand_env = false })
  end
  return vim.fs.joinpath(vim.fn.stdpath("data"), "ui", "slots")
end

--- Data file and root of the scope that applies right now.
---@return string path
---@return string|nil root
local function scope_path()
  if config.get().scope == "global" then
    return vim.fs.joinpath(data_dir(), "global.json"), nil
  end
  local root = require("lib.nvim.fs.project_key")()
  local key = vim.fn.sha256(root):sub(1, 16)
  return vim.fs.joinpath(data_dir(), "project-" .. key .. ".json"), root
end

--- Cleaned copy of one persisted entry, or nil plus the reason.
---@param entry any
---@param lost? string[]  # collects the places of the numbers that were too large
---@return Ui.Slots.Slot|nil
---@return string|nil reason
local function read_entry(entry, lost)
  if type(entry) ~= "table" then
    return nil, "not a table"
  end
  if not valid_n(entry.n) then
    return nil, "bad number " .. vim.inspect(entry.n)
  end
  if type(entry.kind) ~= "string" or entry.kind == "" then
    return nil, ("slot %d has no kind"):format(entry.n)
  end
  if not persistable(entry.kind) then
    return nil,
      ("slot %d is of kind '%s', which a data file may not hold"):format(entry.n, entry.kind)
  end
  local slot = {}
  for k, v in pairs(entry) do
    if type(k) == "string" and k ~= "fixed" then
      local c = clean(v, 0, lost and ("slot %d %s"):format(entry.n, k), lost)
      if c ~= nil then
        slot[k] = c
      end
    end
  end
  local problem = long_field(slot, config.get().max_string_len, "slot", 0)
  if problem then
    return nil, ("slot %d: %s"):format(entry.n, problem)
  end
  slot.n = entry.n
  local outside = require("ui.slots.kinds.registry").outside_setup(slot)
  if outside then
    return nil, ("slot %d: %s"):format(entry.n, outside)
  end
  return slot
end

--- The slots a decoded data file holds, by number. What cannot be read is left
--- out and reported, and the file is copied before it is saved again.
---@param data table
---@param path string
---@return table<integer, Ui.Slots.Slot>
local function read_slots(data, path)
  -- One message for all the entries that were dropped: a message per entry
  -- (each with its own number) would be a notification per entry from a file
  -- that has thousands.
  local found = {}
  local dropped, first_reason = 0, nil
  local lost = {}
  for _, entry in ipairs(data.slots) do
    local slot, reason = read_entry(entry, lost)
    if slot then
      if S.fixed[slot.n] then
        -- Not written back either: the file is copied before it is saved again.
        S.backup_due = true
        say_once(("slot %d is fixed in setup(); the saved one is ignored"):format(slot.n))
      else
        found[slot.n] = slot
      end
    else
      dropped = dropped + 1
      first_reason = first_reason or reason
    end
  end
  if #lost > 0 then
    S.backup_due = true
    say_once(
      ("left out of %s: %s; the file is copied before it is saved again"):format(
        path,
        lost_text(lost)
      )
    )
  end
  if dropped > 0 then
    -- What was not read is not written back: the next save would leave it out.
    S.backup_due = true
    -- The reason is built from the file's own text: one line, and not longer.
    local why = tostring(first_reason):gsub("%c", " ")
    if #why > 200 then
      why = why:sub(1, 200) .. "…"
    end
    say_once(
      ("dropped %d entr%s of %s (first: %s); the file is copied before it is saved again"):format(
        dropped,
        dropped == 1 and "y" or "ies",
        path,
        why
      )
    )
  end
  return found
end

--- Read a data file: its slots, nil and nil when there is no file, nil plus the
--- reason when it is not one to read (and so not one to write over).
---@param path string
---@return table<integer, Ui.Slots.Slot>|nil slots
---@return string|nil refused
local function read_file(path)
  local st = uv.fs_stat(path)
  if not st then
    return nil, nil
  end
  if st.type ~= "file" then
    return nil, "the data path is not a file: " .. path
  end
  local max_kb = config.get().max_file_kb
  if st.size > max_kb * 1024 then
    return nil, ("the data file is larger than %d KB, not read: %s"):format(max_kb, path)
  end
  local data, err = require("lib.nvim.fs.json").read(path)
  if type(data) ~= "table" or data.format ~= FORMAT or type(data.slots) ~= "table" then
    return nil,
      ("not a ui.slots data file (%s), left untouched: %s"):format(
        err or "wrong format marker",
        path
      )
  end
  return read_slots(data, path), nil
end

--- Read the data file of the current scope into `S.dynamic`.
local function load_file()
  S.dynamic, S.blocked, S.path, S.root = {}, nil, nil, nil
  S.seen, S.changed, S.moved, S.refused = {}, {}, {}, {}
  if not config.get().persist then
    return
  end
  S.path, S.root = scope_path()
  if uv.fs_stat(S.path) then
    S.backup_due = false
  end
  local slots, refused = read_file(S.path)
  if refused then
    S.blocked = refused
    say_once(refused)
    return
  end
  S.dynamic = slots or {}
  S.seen = vim.deepcopy(S.dynamic)
end

--- `slot` with the fields of `patch` in it; `vim.NIL` removes one.
---@param slot table
---@param patch table
---@return table
local function patched(slot, patch)
  local out = vim.deepcopy(slot)
  for k, v in pairs(patch) do
    if k ~= "n" and k ~= "fixed" then
      if v == vim.NIL then
        out[k] = nil
      else
        out[k] = vim.deepcopy(v)
      end
    end
  end
  return out
end

---@param a table
---@param b table
---@return boolean
local function same_slot(a, b)
  a, b = clean(a, 0), clean(b, 0)
  a.n, b.n = nil, nil
  return vim.deep_equal(a, b)
end

--- Take over what changed in the data file since it was last read or written.
--- Only the numbers that were not changed here: those are written over it. A
--- slot that was put here on a number the file has given away since moves on to
--- the next free one (`S.moved`), and that is said.
---@return boolean merged  # the slots in memory are not what they were
---@return string|nil refused  # the file is not one to write over
local function merge_file()
  local disk, refused = read_file(S.path)
  if not disk then
    return false, refused
  end
  local numbers = {}
  for n in pairs(disk) do
    numbers[n] = true
  end
  for n in pairs(S.seen) do
    numbers[n] = true
  end
  local merged = false
  local homeless = {}
  for n in pairs(numbers) do
    local came = disk[n] ~= nil and S.seen[n] == nil
    if came and S.dynamic[n] and not same_slot(S.dynamic[n], disk[n]) then
      -- Two new slots on one number: the one in the file has it.
      homeless[#homeless + 1] = { n = n, slot = S.dynamic[n], changed = S.changed[n] }
      S.changed[n] = nil
    elseif came and not S.dynamic[n] then
      -- Added and cleared here before it was ever written: nothing of the file was meant.
      S.changed[n] = nil
    end
    local patch = S.changed[n]
    if type(patch) == "table" and not vim.deep_equal(disk[n], S.seen[n]) then
      -- `update()` notes where the cursor was: it brings back no slot that was
      -- deleted elsewhere, and says nothing about one that is another now.
      local now, old = disk[n], S.dynamic[n]
      S.changed[n] = nil
      if now and now.kind == old.kind and now.path == old.path then
        S.dynamic[n] = patched(now, patch)
        S.changed[n] = patch
        merged = true
      end
    end
    if not S.changed[n] and not vim.deep_equal(disk[n], S.seen[n]) then
      S.dynamic[n] = vim.deepcopy(disk[n])
      merged = true
    end
  end
  S.seen = disk
  table.sort(homeless, function(a, b)
    return a.n < b.n
  end)
  for _, lost in ipairs(homeless) do
    local n = M.next_free()
    S.dynamic[n], S.changed[n], S.moved[lost.n] = lost.slot, lost.changed, n
    local label = require("ui.slots.kinds.registry").render(present(n, lost.slot, false)).label
    say(("slot %d was taken elsewhere in the meantime, now slot %d: %s"):format(lost.n, n, label))
  end
  return merged
end

--- What the file keeps for slot `n` while the encoder refuses it: the entry it
--- already has, when that is an earlier state of the same slot.
---@param n integer
---@param slot table
---@return table|nil
local function saved_before(n, slot)
  local old = S.seen[n]
  if not old then
    return nil
  end
  for _, field in ipairs({ "kind", "path", "url" }) do
    if old[field] ~= slot[field] then
      return nil
    end
  end
  local entry = clean(old, 0)
  entry.n = n
  return require("lib.nvim.json").encode(entry) and entry or nil
end

--- The serialisable form of the dynamic slots. A slot the encoder refuses is
--- left out and told once: it must not keep the others from being saved.
---@return table
---@return table<integer, true> refused
local function snapshot()
  local encode = require("lib.nvim.json").encode
  local refused = {}
  for n in pairs(S.refused) do
    if not S.dynamic[n] then
      S.refused[n] = nil
    end
  end
  local numbers = vim.tbl_keys(S.dynamic)
  table.sort(numbers)
  local list = {}
  local lost = {}
  for _, n in ipairs(numbers) do
    local slot = S.dynamic[n]
    if persistable(slot.kind) then
      local c = clean(slot, 0, ("slot %d"):format(n), lost)
      if c then
        c.n = n
      end
      -- Nothing is written that the next start would drop.
      if c and read_entry(c) then
        local why = key_clash(c, "the slot")
        if not why then
          local encoded, encode_err = encode(c)
          why = not encoded and tostring(encode_err) or nil
        end
        if not why then
          S.refused[n] = nil
        else
          refused[n] = true
          c = saved_before(n, c)
          if not S.refused[n] then
            S.refused[n] = true
            say(
              ("slot %d is not saved%s: %s"):format(
                n,
                c and ", the file keeps its earlier state" or "",
                why
              ),
              vim.log.levels.ERROR
            )
          end
        end
        list[#list + 1] = c
      end
    end
  end
  if #lost > 0 then
    say_once("not saved: " .. lost_text(lost))
  end
  return { format = FORMAT, version = VERSION, root = S.root, slots = list }, refused
end

--- Moves with every change of the slots: whoever worked something out from the
--- list can tell whether it is still the list it saw.
---@return integer
function M.revision()
  return S.rev or 0
end

--- How many times the list was loaded again (another project, `reload()`): the
--- slot numbers from before are not those of the list that is there now.
---@return integer
function M.reload_count()
  return S.reloads or 0
end

--- Read, merge and write the data file. Runs under the lock of `M.flush()`.
---@return boolean ok
---@return string|nil err
---@return boolean merged
local function save_file()
  local merged, refused = merge_file()
  if refused then
    -- Still dirty: the next change looks at the file again.
    say("the slots are not saved: " .. refused, vim.log.levels.ERROR)
    return false, refused, false
  end
  if S.backup_due then
    S.backup_due = false
    if uv.fs_stat(S.path) then
      S.backup_n = (S.backup_n or 0) + 1
      -- The process id in the name, and no overwriting: another Neovim in the
      -- same project may save in the same second.
      local backup = ("%s.dropped-%s-%d-%d"):format(
        S.path,
        os.date("%Y%m%d-%H%M%S"),
        vim.fn.getpid(),
        S.backup_n
      )
      local flags = { excl = true } ---@type table
      local copied, copy_err = uv.fs_copyfile(S.path, backup, flags)
      if copied then
        say("the old file, with the entries that were not read, is kept as " .. backup)
      else
        -- Without the copy the entries would be gone: nothing is written, and the
        -- next change tries again.
        S.backup_due = true
        say(
          "could not copy "
            .. S.path
            .. " before saving it, so it is not saved: "
            .. tostring(copy_err)
        )
        return false, tostring(copy_err), merged
      end
    end
  end

  local snap, left_out = snapshot()
  local limit = config.get().max_file_kb * 1024
  local encoded, encode_err = require("lib.nvim.json").encode(snap)
  if not encoded then
    say("could not save the slots: " .. tostring(encode_err), vim.log.levels.ERROR)
    return false, encode_err, merged
  end
  if #encoded > limit then
    -- What would not be read back is not written: the next start would block.
    local msg = ("the slots take more than %d KB and are not saved"):format(
      config.get().max_file_kb
    )
    say(msg, vim.log.levels.ERROR)
    return false, msg, merged
  end

  local ok, err = require("ui.util.safe_write")(S.path, encoded .. "\n")
  if not ok then
    -- Every failure is told, not only the first: staying silent here is
    -- what lets someone keep adding slots that never reach the disk.
    say("could not save the slots: " .. tostring(err), vim.log.levels.ERROR)
    return false, err, merged
  end
  S.dirty = false
  -- A refused slot is still newer here than in the file.
  local unsaved = {}
  for n in pairs(left_out) do
    unsaved[n] = S.changed[n]
  end
  S.changed = unsaved
  -- Read back from what was written: that is how the next look at the file sees it.
  S.seen = read_slots(vim.json.decode(encoded), S.path)
  return true, nil, merged
end

--- Write the dynamic slots now. Returns false plus a reason when nothing was
--- written (persistence off, blocked, or the write failed).
---@return boolean ok
---@return string|nil err
function M.flush()
  if S.save then
    S.save.cancel()
  end
  if not S.dirty then
    return true
  end
  if not S.path or S.blocked then
    S.dirty = false
    return false, S.blocked or "persistence is off"
  end

  local ok_mk, mk_err = pcall(vim.fn.mkdir, vim.fs.dirname(S.path), "p")
  if not ok_mk then
    say("could not create " .. vim.fs.dirname(S.path) .. ": " .. tostring(mk_err))
    return false, tostring(mk_err)
  end

  -- Two Neovims that close together must not both read before either writes. A
  -- lock that cannot be had is no reason to lose the slots: then without it.
  local ran = false
  local function save()
    ran = true
    return save_file()
  end
  ---@type boolean|nil, string|nil, any
  local ok, err, merged = require("lib.nvim.fs.with_lock")(S.path, save, { wait_ms = LOCK_WAIT_MS })
  if not ran then
    ok, err, merged = save()
  end
  if merged then
    emit("merge", nil)
  end
  return ok == true, err
end

--- A change happened: mark dirty and (re)start the batching timer.
---@param numbers integer[]  # the slots that changed
---@param how? true|table      # the patch, when that is all that changed (default: the whole slot)
local function touch(numbers, how)
  if not S.path or not config.get().persist then
    return
  end
  for _, n in ipairs(numbers) do
    S.changed[n] = how or true
  end
  -- Dirty even when blocked: `flush()` must say "not written" instead of
  -- claiming success for a change that cannot reach the disk.
  S.dirty = true
  if S.blocked then
    say_once("not saved while the data file is not read: " .. S.blocked)
    return
  end
  local delay = config.get().save_delay_ms
  if delay <= 0 then
    M.flush()
    return
  end
  -- The window is fixed at creation: rebuilt when the configured delay changes.
  if not S.save or S.save_ms ~= delay then
    if S.save then
      S.save.cancel()
    end
    S.save = require("lib.nvim.debounce").new(function(gen)
      -- A scope change flushed already; an overtaken save must not write the
      -- new scope's state under the old one's expectations.
      if gen == S.gen then
        M.flush()
      end
    end, delay)
    S.save_ms = delay
  end
  S.save.call(S.gen)
end

-- Reading ---------------------------------------------------------------

--- The slot with number `n`, or nil.
---@param n integer
---@return Ui.Slots.Slot|nil
function M.get(n)
  if S.fixed[n] then
    return present(n, S.fixed[n], true)
  end
  if S.dynamic[n] then
    return present(n, S.dynamic[n], false)
  end
  return nil
end

--- Every occupied slot, ascending by number.
---@return Ui.Slots.Slot[]
function M.list()
  local numbers = {}
  for n in pairs(S.fixed) do
    numbers[#numbers + 1] = n
  end
  for n in pairs(S.dynamic) do
    if not S.fixed[n] then
      numbers[#numbers + 1] = n
    end
  end
  table.sort(numbers)
  local out = {}
  for _, n in ipairs(numbers) do
    out[#out + 1] = M.get(n)
  end
  return out
end

---@return integer
function M.count()
  return #M.list()
end

--- The lowest positive number no slot holds.
---@return integer
function M.next_free()
  local n = 1
  while S.fixed[n] or S.dynamic[n] do
    n = n + 1
  end
  return n
end

--- Why persistence is off for the loaded scope, or nil.
---@return string|nil
function M.blocked_reason()
  return S.blocked
end

--- Path of the loaded scope's data file, or nil when nothing is persisted.
---@return string|nil
function M.path()
  return S.path
end

-- Changing --------------------------------------------------------------

--- Put `slot` at number `n`. Fails for a fixed slot.
---@param n integer
---@param slot table
---@return boolean ok
---@return string|nil err
function M.set(n, slot)
  if not valid_n(n) then
    return false, "slot numbers are positive whole numbers"
  end
  local ok, err = check_slot(slot)
  if not ok then
    return false, err
  end
  if S.fixed[n] then
    return false, ("slot %d is fixed in setup()"):format(n)
  end
  local copy = vim.deepcopy(slot)
  copy.n, copy.fixed = nil, nil
  local limit_err = check_limits(copy)
  if limit_err then
    return false, limit_err
  end
  S.dynamic[n] = copy
  S.moved = {}
  touch({ n })
  emit("set", S.moved[n] or n)
  return true
end

--- Look at the data file again: what another Neovim saved since is taken over.
--- For whoever is about to pick a number.
function M.refresh()
  if S.path and not S.blocked and config.get().persist and (merge_file()) then
    emit("merge", nil)
  end
end

--- Take the lowest free number for `slot`, in the data file as it is now.
---@param slot table
---@return integer|nil n
---@return string|nil err
function M.add(slot)
  local ok, err = check_slot(slot)
  if not ok then
    return nil, err
  end
  M.refresh()
  local n = M.next_free()
  local set_ok, set_err = M.set(n, slot)
  if not set_ok then
    return nil, set_err
  end
  return S.moved[n] or n
end

--- Merge `patch` into slot `n`. `vim.NIL` as a value removes that field (a Lua
--- `nil` cannot be told apart from "not given" inside a table).
---@param n integer
---@param patch table
---@return boolean ok
---@return string|nil err
function M.update(n, patch)
  if S.fixed[n] then
    return false, ("slot %d is fixed in setup()"):format(n)
  end
  local slot = S.dynamic[n]
  if not slot then
    return false, ("slot %d is empty"):format(n)
  end
  local next_slot = patched(slot, patch)
  local ok, err = check_slot(next_slot)
  if not ok then
    return false, err
  end
  local limit_err = check_limits(next_slot)
  if limit_err then
    return false, limit_err
  end
  S.dynamic[n] = next_slot
  -- A slot that was set as a whole since the last write stays that; patches add up.
  local before = S.changed[n]
  if before ~= true then
    before = vim.tbl_extend("force", before or {}, patch)
  end
  touch({ n }, before)
  emit("set", n)
  return true
end

--- Empty slot `n`. Fails for a fixed slot, and for a slot that is not there.
---@param n integer
---@return boolean ok
---@return string|nil err
function M.clear(n)
  if S.fixed[n] then
    return false, ("slot %d is fixed in setup()"):format(n)
  end
  if not S.dynamic[n] then
    return false, ("slot %d is empty"):format(n)
  end
  S.dynamic[n] = nil
  touch({ n })
  emit("clear", n)
  return true
end

--- Empty every dynamic slot; the fixed ones stay.
---@return integer removed
function M.clear_all()
  local removed = vim.tbl_count(S.dynamic)
  if removed == 0 then
    return 0
  end
  local numbers = vim.tbl_keys(S.dynamic)
  S.dynamic = {}
  touch(numbers)
  emit("clear_all", nil)
  return removed
end

--- Move slot `from` to number `to`; when `to` is occupied the two swap.
--- Neither number may be a fixed slot.
---@param from integer
---@param to integer
---@return boolean ok
---@return string|nil err
function M.move(from, to)
  if not valid_n(to) then
    return false, "slot numbers are positive whole numbers"
  end
  if S.fixed[from] or S.fixed[to] then
    return false, "a fixed slot cannot be moved"
  end
  local a = S.dynamic[from]
  if not a then
    return false, ("slot %d is empty"):format(from)
  end
  if from == to then
    return true
  end
  S.dynamic[to], S.dynamic[from] = a, S.dynamic[to]
  touch({ from, to })
  emit("move", to)
  return true
end

--- Subscribe to changes. `fn(event, n)` runs after each mutation (event is
--- "set", "clear", "clear_all", "move", "reload", or "merge": changes of the data
--- file from elsewhere were taken over). Returns an id for `off()`.
---@param fn fun(event: string, n: integer|nil)
---@return integer id
function M.on_change(fn)
  local id = S.next_listener
  S.next_listener = id + 1
  S.listeners[id] = fn
  return id
end

---@param id integer
function M.off(id)
  S.listeners[id] = nil
end

-- Lifecycle -------------------------------------------------------------

--- Install the fixed slots of the current config and read the data file of the
--- current scope. Pending changes of the previous scope are written first.
--- Call it from `setup()` and again whenever the scope may have changed
--- (`DirChanged` for the `project` scope).
function M.reload()
  local flushed = M.flush()
  S.gen = S.gen + 1

  local cfg = config.get()
  S.fixed = {}
  for n, slot in pairs(cfg.slots) do
    if valid_n(n) and type(slot) == "table" and type(slot.kind) == "string" then
      local copy = vim.deepcopy(slot)
      copy.n, copy.fixed = nil, nil
      S.fixed[n] = copy
    else
      say_once(("setup(): slots[%s] is not a valid slot and is ignored"):format(vim.inspect(n)))
    end
  end

  -- A write that failed must not be followed by a read that replaces the
  -- unsaved slots: when the scope is the same file, keep what is in memory
  -- and stay dirty so the next change retries.
  if not flushed and S.dirty and cfg.persist and S.path and S.path == (scope_path()) then
    emit("reload", nil)
    return
  end
  if not flushed and S.dirty then
    say("changes to the slots of the previous scope could not be saved and are lost")
  end

  -- Slots of a kind that never reaches a file (`cmd`, `lua`) were added by the
  -- host in this session: they belong to the session, not to a project, so a
  -- change of project must not make them vanish.
  local carry = {}
  for n, slot in pairs(S.dynamic) do
    if not persistable(slot.kind) then
      carry[n] = slot
    end
  end

  S.dirty = false
  load_file()

  for n, slot in pairs(carry) do
    if S.fixed[n] or S.dynamic[n] then
      -- What is saved wins: writing over it would lose it from the file.
      say(
        ("slot %d (%s, this session only) was replaced by the one saved for this project"):format(
          n,
          slot.kind
        )
      )
    else
      S.dynamic[n] = slot
    end
  end
  emit("reload", nil)
end

--- Would `reload()` read another data file than the one that is loaded? False
--- when nothing is persisted, and for a change of directory inside one project.
---@return boolean
function M.scope_changed()
  if not config.get().persist then
    return false
  end
  return (scope_path()) ~= S.path
end

--- Forget everything and stop the timer (tests, and a host disabling the
--- feature). Pending changes are NOT written.
function M.reset()
  if S.save then
    S.save.cancel()
    S.save, S.save_ms = nil, nil
  end
  S.fixed, S.dynamic = {}, {}
  S.path, S.root, S.blocked = nil, nil, nil
  S.dirty = false
  S.gen = S.gen + 1
  S.listeners, S.reported = {}, {}
  S.seen, S.changed, S.moved, S.refused = {}, {}, {}, {}
end

return M
