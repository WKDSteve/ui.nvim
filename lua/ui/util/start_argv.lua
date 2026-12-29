---@module 'ui.util.start_argv'
--- The argv of a program this plugin starts, never one of the current folder.
---
--- Windows looks for a bare program name in the current folder before $PATH, and so do `jobstart` and
--- `vim.system` (`vim.ui.open` with it): a cloned project that holds a `cmd.exe` would have it started.
--- `lib.nvim.cross.executable` answers with the program of $PATH; a name with a folder in it, and every name
--- on another system, stay as they are. With a lib.nvim that does not have that yet, the argv is used as it is.

---@param argv string[]
---@return string[]
return function(argv)
  local ok, executable = pcall(require, "lib.nvim.cross.executable")
  if ok and type(executable.argv) == "function" then
    return executable.argv(argv)
  end
  return argv
end
