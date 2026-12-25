-- Not a spec: `dofile` it. Whether a child Neovim stands at something that eats the next key.

---@param chan integer  # RPC channel of the child
---@return boolean waits  # the rest of a command, a prompt, or the native popup menu
---@return string mode
return function(chan)
  local mode = vim.rpcrequest(chan, "nvim_get_mode")
  -- Since Neovim 0.13 the native menu of a right click and the hit-enter prompt are not `blocking`
  -- any more; both report a mode that begins with "r".
  return mode.blocking or mode.mode:sub(1, 1) == "r", mode.mode
end
