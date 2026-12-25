---@module 'ui.util.safe_write'
--- Replace the content of a file so that a crash, a full disk or a failed step
--- leaves the old content, never a half-written or an empty file.
---
--- This is `lib.nvim.fs.write.atomic`: a temp file beside the target, then a
--- rename, and in place where a rename is the wrong tool (several hard links, a
--- link, a folder that takes no new file, a rename the system refuses). A
--- write-protected file stays as it is. It needs lib.nvim `bcea7f5c` or newer;
--- an older one only renames, and `:checkhealth ui` says so.
---
--- A failure is returned, never raised, also when lib.nvim cannot be loaded.

---@param path string    # its folder exists
---@param text string    # written byte for byte
---@return boolean ok
---@return string|nil err
return function(path, text)
  local ok, atomic = pcall(require, "lib.nvim.fs.write.atomic")
  if not ok then
    return false, "lib.nvim is not on the runtimepath"
  end
  return atomic(path, text)
end
