---@module 'ui.util.safe_write'
--- Replace the content of a file so that a crash, a full disk or a failed step
--- leaves the old content, never a half-written or an empty file.
---
--- This is `lib.nvim.fs.write.atomic`, which knows when a rename is the wrong
--- tool. What follows below serves a lib.nvim from before it did (one without
--- `lib.nvim.fs.write.in_place`): its atomic write (a temp file beside the
--- target, then a rename) is used where that is enough. Elsewhere the file is
--- written in place and its old content put back when that fails:
---
---   * a file with several hard links (a rename would leave the other names with
---     the old content) and a link that points to nothing yet (a rename would
---     replace the link; a link to a file is followed by the atomic write);
---   * a folder that takes no new file, or a rename the system refuses, as Windows
---     does while another program holds the file open;
---   * no lib.nvim.
---
--- A write-protected file stays as it is: a rename would replace it all the same.

local uv = vim.uv or vim.loop

--- Write all of `text` from the start of `fd` and cut the file off behind it.
---@param fd integer
---@param text string
---@return boolean ok
---@return string|nil err
local function fill(fd, text)
  local written, err = uv.fs_write(fd, text, 0)
  if written ~= #text then
    return false, tostring(err or "the disk took only a part")
  end
  local cut, cut_err = uv.fs_ftruncate(fd, #text)
  if not cut then
    return false, tostring(cut_err)
  end
  pcall(uv.fs_fsync, fd)
  return true
end

---@param path string
---@return string|nil content
---@return string|nil err
local function slurp(path)
  local fd, err = uv.fs_open(path, "r", 438)
  if not fd then
    return nil, err
  end
  local st = uv.fs_fstat(fd)
  local content, read_err = uv.fs_read(fd, st and st.size or 0, 0)
  uv.fs_close(fd)
  if not content or not st or #content ~= st.size then
    return nil, read_err or "could not be read whole"
  end
  return content
end

--- Write in place; the old content comes back when it fails.
---@param path string
---@param text string
---@return boolean ok
---@return string|nil err
local function in_place(path, text)
  local old
  if uv.fs_stat(path) then
    local content, read_err = slurp(path)
    if not content then
      return false, "the old content cannot be read: " .. tostring(read_err)
    end
    old = content
  end
  local entry = uv.fs_lstat(path)
  -- "r+" does not empty the file: its old bytes are there until new ones replace them.
  local fd, open_err = uv.fs_open(path, old and "r+" or "w", 420) -- 0644, less the umask
  if not fd then
    return false, "open failed: " .. tostring(open_err)
  end
  local ok, err = fill(fd, text)
  local restored = true
  if not ok and old then
    restored = fill(fd, old)
  end
  local closed, close_err = uv.fs_close(fd)
  if ok and closed then
    return true
  end
  if not old and not entry then
    pcall(uv.fs_unlink, path)
  end
  return false,
    ("write failed: %s%s"):format(
      tostring(err or close_err),
      restored and "" or " (and the old content could not be put back)"
    )
end

---@param path string    # its folder exists
---@param text string    # written byte for byte
---@return boolean ok
---@return string|nil err
return function(path, text)
  local has_lib, atomic = pcall(require, "lib.nvim.fs.write.atomic")
  if has_lib and pcall(require, "lib.nvim.fs.write.in_place") then
    return atomic(path, text)
  end
  local st = uv.fs_stat(path)
  if st then
    if not uv.fs_access(path, "W") then
      return false, "the file is write-protected: " .. path
    end
    if (st.nlink or 1) > 1 then
      return in_place(path, text)
    end
  elseif uv.fs_lstat(path) then
    return in_place(path, text)
  end
  if not has_lib then
    return in_place(path, text)
  end
  local ok, err = atomic(path, text)
  if ok then
    return true
  end
  -- Not after "write failed": the disk is full, and the old file is whole.
  if type(err) == "string" and (err:find("^open failed") or err:find("^rename failed")) then
    return in_place(path, text)
  end
  return false, err
end
