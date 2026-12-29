---@module 'ui.util.state_file'
--- The persistence both small state files share (`ui.context.state`,
--- `ui.statusline.state`): a host-editable JSON object that outlives the code
--- that wrote it. What differs per file -- the keys it owns, its size cap, its
--- default location, how it validates a decoded table -- is a parameter of
--- `new`; the rest is written once here.
---
--- It needs `vim.json`, `vim.fn` and `ui.util.safe_write` (lib.nvim's atomic
--- write). A write that fails (a full disk) leaves the old file.
---
--- A missing, unreadable or malformed file reads as "nothing saved" and never
--- raises (this runs during startup). For one that is there and cannot be read,
--- `read` says so too: it still holds something, so a caller must not write over
--- it what it made from that "nothing" (it may be readable again by then).
--- `write`/`remove` only touch a path that is empty or already holds a state file of this module: the default location is
--- ours whatever it holds, a configured path only when it holds a JSON object
--- with just the keys the file owns.
---
--- Ours is not worthless: what lies at the default location and is no state file
--- (broken by hand, say), and a state file holding a value the module would drop
--- (`intact`), is copied beside itself first (`lib.nvim.fs.may_replace`:
--- `<path>.corrupt`, `.corrupt.2`, ...). One that cannot be read or copied is
--- neither replaced nor deleted.

local M = {}

---@alias Ui.StateFile.Kind
---| "absent"   # no file
---| "empty"    # a file with nothing in it
---| "table"    # a file holding a JSON object or array
---| "corrupt"  # a regular file that is too big, not JSON, or JSON but not a table
---| "unreadable" # there is something, or there may be, and it cannot be looked at now
---| "notfile"  # not a regular file: a directory, say

---@class Ui.StateFile.Spec
---@field default_path fun(): string   # the location that is ours whatever it holds
---@field own_keys table<string, true> # the keys `write` produces; any other key is somebody else's
---@field max_bytes integer            # a larger file is not ours and is not read into memory
---@field label string                 # names the file in messages: "ui.nvim <label> state file"
---@field hint? string                 # appended to the refusal messages
---@field intact? fun(decoded: table): boolean # false: a save would lose something, so copy it first

---@class Ui.StateFile
---@field read fun(path: string): table|nil, string|nil  # the second: why a file that is there cannot be read
---@field write fun(path: string, value: table): boolean, string|nil, string|nil  # ok, err, the copy of a broken file
---@field remove fun(path: string): boolean, string|nil, string|nil  # the same

---@param spec Ui.StateFile.Spec
---@return Ui.StateFile
function M.new(spec)
  local hint = spec.hint or ""

  ---@param path string
  ---@return Ui.StateFile.Kind kind
  ---@return table|nil decoded # the JSON content when `kind` is "table"
  ---@return string|nil err     # the reason when `kind` is "unreadable"
  local function inspect(path)
    local stat, stat_err, code = vim.uv.fs_stat(path)
    if not stat then
      -- Only "there is no such file" is absent: a denied one still holds its values.
      if code == "ENOENT" or code == "ENOTDIR" then
        return "absent"
      end
      return "unreadable", nil, tostring(stat_err)
    end
    if stat.type ~= "file" then
      return "notfile"
    end
    if stat.size == 0 then
      return "empty"
    end
    if stat.size > spec.max_bytes then
      return "corrupt"
    end
    local ok, lines = pcall(vim.fn.readfile, path)
    if not ok then
      return "unreadable", nil, tostring(lines)
    end
    local text = table.concat(lines, "\n")
    if text:match("^%s*$") then
      return "empty"
    end
    local decoded_ok, decoded = pcall(vim.json.decode, text)
    if not decoded_ok or type(decoded) ~= "table" then
      return "corrupt"
    end
    return "table", decoded
  end

  ---Whether `write` / `remove` may replace what `inspect` found at `path`.
  ---@param path string
  ---@param kind Ui.StateFile.Kind
  ---@param decoded table|nil
  ---@return boolean
  local function may_touch(path, kind, decoded)
    if kind == "absent" or kind == "empty" then
      return true
    end
    if kind == "notfile" then
      return false
    end
    if path == spec.default_path() then
      return true
    end
    if kind ~= "table" or decoded == nil then
      return false
    end
    for key in pairs(decoded) do
      if not spec.own_keys[key] then
        return false
      end
    end
    return true
  end

  ---@param path string
  ---@param err string|nil
  ---@return string
  local function unreadable(path, err)
    return ("%s cannot be read and is left as it is: %s"):format(path, tostring(err))
  end

  ---Whether nothing is lost when the file at `path` goes, after `may_touch` said
  ---it is ours. Anything but a state file is copied first.
  ---@param path string
  ---@return boolean safe
  ---@return string|nil err
  ---@return string|nil backup # the copy of a broken file
  local function keep(path)
    local found, may_replace = pcall(require, "lib.nvim.fs.may_replace")
    local function is_state(raw)
      if raw:match("^%s*$") then
        return true
      end
      if #raw > spec.max_bytes then
        return false
      end
      local ok, decoded = pcall(vim.json.decode, raw)
      if not ok or type(decoded) ~= "table" then
        return false
      end
      for key in pairs(decoded) do
        if not spec.own_keys[key] then
          return false
        end
      end
      return spec.intact == nil or spec.intact(decoded)
    end
    if found then
      local safe, backup, err = may_replace(path, is_state)
      if safe then
        return true, nil, backup
      end
      return false, ("%s is left as it is: %s"):format(path, tostring(err))
    end
    -- an older lib.nvim: only what needs no copy
    local fd = io.open(path, "rb")
    local raw = fd and fd:read("*a")
    if fd then
      fd:close()
    end
    local _, _, code = vim.uv.fs_lstat(path)
    if raw and is_state(raw) or code == "ENOENT" then
      return true
    end
    return false,
      ("%s is left as it is: no copy without lib.nvim.fs.may_replace, update lib.nvim"):format(path)
  end

  local file = {} -- Ui.StateFile, filled below

  ---@param path string
  ---@return table|nil # the decoded JSON object; nil: no file, unreadable, malformed or too big
  ---@return string|nil err # why a file that is there cannot be read
  function file.read(path)
    local kind, decoded, err = inspect(path)
    if kind ~= "table" then
      return nil, err
    end
    return decoded
  end

  ---@param path string
  ---@param value table
  ---@return boolean ok, string|nil err, string|nil backup
  function file.write(path, value)
    local kind, decoded, unread = inspect(path)
    if kind == "unreadable" then
      return false, unreadable(path, unread)
    end
    if not may_touch(path, kind, decoded) then
      return false,
        ("%s is not a ui.nvim %s state file, so it is not overwritten%s"):format(
          path,
          spec.label,
          hint
        )
    end
    local safe, why_not, backup = keep(path)
    if not safe then
      return false, why_not
    end
    local ok, err = pcall(function()
      vim.fn.mkdir(vim.fs.dirname(path), "p")
      local written, why = require("ui.util.safe_write")(path, vim.json.encode(value) .. "\n")
      if not written then
        error(("writing %s failed: %s"):format(path, why), 0)
      end
    end)
    if not ok then
      return false, tostring(err), backup
    end
    return true, nil, backup
  end

  ---Delete the file. A file that is not there is not an error; one that is not
  ---a state file of this module is left alone.
  ---@param path string
  ---@return boolean ok, string|nil err, string|nil backup
  function file.remove(path)
    local kind, decoded, unread = inspect(path)
    if kind == "unreadable" then
      return false, unreadable(path, unread)
    end
    if kind == "absent" then
      return true, nil
    end
    if not may_touch(path, kind, decoded) then
      return false,
        ("%s is not a ui.nvim %s state file, so it is not deleted%s"):format(path, spec.label, hint)
    end
    local safe, why_not, backup = keep(path)
    if not safe then
      return false, why_not
    end
    if vim.fn.delete(path) ~= 0 then
      return false, "could not delete " .. path, backup
    end
    return true, nil, backup
  end

  return file
end

return M
