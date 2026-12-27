---@module 'ui.statusline.modules.diagnostics_clickable'
--- The catalog's plain `diagnostics` segment (`ui.statusline.utils.primitives
--- .diagnostics`), wrapped so a left click jumps to the next diagnostic in
--- the current buffer and shows its message -- `vim.diagnostic.jump()`, the
--- same jump `]d` already runs, just reachable by mouse too.

local primitives = require("ui.statusline.utils.primitives")
local clickable = require("ui.statusline.utils.clickable")

--- Jump and show the message in a window at the cursor.
---
--- `float = true` of `vim.diagnostic.jump` is deprecated since 0.12, and Neovim 0.13 warns about it. Its successor
--- `on_jump` is unknown to 0.11, which ignores it without a word: no window, and nothing on the function tells the two
--- apart. So the window is opened here, after the jump, the same way in every version. `on_jump` is passed all the same,
--- empty: it keeps the one from the user's `vim.diagnostic.config({ jump = ... })` from running next to it, as `float`
--- did.
---@return nil
local function jump_to_next()
  -- With a statusline per window the segment counts that window's buffer, and a click on it does not focus the window.
  if vim.o.laststatus ~= 3 then
    local clicked = vim.fn.getmousepos().winid
    if clicked ~= 0 and vim.api.nvim_win_is_valid(clicked) then
      if not pcall(vim.api.nvim_set_current_win, clicked) then
        return
      end
    end
  end
  local target = vim.diagnostic.jump({ count = 1, on_jump = function() end })
  if not target then
    return
  end
  local win = vim.api.nvim_get_current_win()
  -- scheduled, as Neovim does it: the CursorMoved of the jump would close the window again
  vim.schedule(function()
    if vim.api.nvim_win_is_valid(win) then
      vim.diagnostic.open_float({
        bufnr = vim.api.nvim_win_get_buf(win),
        scope = "cursor",
        focus = false,
      })
    end
  end)
end

return clickable.wrap(primitives.diagnostics, {
  l = jump_to_next,
  -- Neither button was ever claimed for this module's own purposes, so both
  -- fall to the generic "manage this module" menu every plain segment gets
  -- automatically (ui.statusline.render's generic wrap) -- reached here
  -- explicitly since a module with its own click protocol never falls into
  -- that generic path.
  r = function()
    require("ui.statusline.menu").open("diagnostics_clickable")
  end,
  dbl = function()
    require("ui.statusline.menu").open("diagnostics_clickable")
  end,
})
