---@module 'ui.statusline.modules.testing_verdict'
--- testing.nvim's own ready-made statusline component: the last test run of
--- the current buffer's project, e.g. "test: ✓ 42", "test: ✗ 3"
--- (docs/BINDINGS.md, "Statusline", in testing.nvim).
---
--- Renders empty when testing.nvim is not loaded, and empty again when the
--- project has no result. That plugin caches its reads and looks at the
--- result file every few seconds, so a run in a terminal shows up too; this
--- module adds one thing: it draws again on `User TestingRunDone`, which
--- testing.nvim fires when a run started from the editor has ended. A
--- testing.nvim without that event keeps the plain behaviour.

local Autocmd = require("lib.nvim.bindings.autocmd")

--- The autocommand is created on the first render, not on `require`: the
--- segment is opt-in, so nothing should run before a statusline asks for it.
local registered = false

---@return nil
local function ensure_autocmd()
  if registered then
    return
  end
  registered = true
  Autocmd.create("User", function()
    pcall(function()
      vim.cmd("redrawstatus!")
    end)
  end, {
    group = Autocmd.group("UiStatuslineTestingVerdict", true),
    pattern = "TestingRunDone",
    desc = "ui.statusline: testing_verdict draws again after a test run",
  })
end

---@return string
return function()
  ensure_autocmd()
  -- `package.loaded["testing"]` first: this render function runs on the very
  -- first statusline redraw too, and requiring the component on its own would
  -- pull testing.nvim in before it gets to load on its own lazy trigger (see
  -- the identical comment in filetree_cwd_mode's render).
  if package.loaded["testing"] == nil then
    return ""
  end
  local ok, statusline = pcall(require, "testing.statusline")
  if not ok or type(statusline) ~= "table" then
    return ""
  end
  local drawn, text = pcall(statusline.statusline)
  -- `%` is the statusline's escape character
  return drawn and type(text) == "string" and (text:gsub("%%", "%%%%")) or ""
end
