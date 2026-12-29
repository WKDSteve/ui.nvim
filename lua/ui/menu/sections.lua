---@module 'ui.menu.sections'
--- The general (non-plugin) part of the menu: Code, Clipboard, File, Delete,
--- Tools. Built per open, so entries that depend on state (a Visual selection,
--- a named file) are resolved at open time, and a section whose every entry is
--- off takes its heading down with it.

local contextmenu = require("ui.contextmenu")
local selection = require("ui.menu.selection")
local icons = require("ui.menu.icons")
local notify = require("lib.nvim.notify").create("[ui.menu]")

local M = {}

---@param name string
---@return boolean
local function installed(name)
  return package.loaded[name] ~= nil or pcall(require, name)
end

---True when `plugin` (a lazy.nvim plugin name) is configured, without loading
---it -- see the sibling of the same name in `ui.menu.contributors` for why:
---gitsuite.nvim has no cheap "just the label" require, lazy.nvim loads the
---whole plugin on any require under it.
---@param plugin string
---@param module string
---@return boolean
local function plugin_present(plugin, module)
  if package.loaded[module] ~= nil then
    return true
  end
  local ok, lazy_config = pcall(require, "lazy.core.config")
  if ok and type(lazy_config.plugins) == "table" then
    return lazy_config.plugins[plugin] ~= nil
  end
  return installed(module)
end

--- Format through conform.nvim when it is installed, else through the LSP.
local function format_buffer()
  local ok, conform = pcall(require, "conform")
  if ok then
    conform.format({ lsp_fallback = true })
  else
    pcall(vim.lsp.buf.format)
  end
end

local function inspect_here()
  -- A closure, not `pcall(vim.cmd, ...)`: `vim.cmd` is a callable table, which
  -- LuaLS rejects as a `pcall` argument.
  pcall(function()
    vim.cmd("Inspect")
  end)
end

--- Reports a missing clipboard provider (a bare Linux without wl-copy, xclip or xsel): writing `+` does not
--- raise then, it just keeps nothing.
---@return boolean
local function has_clipboard()
  if vim.fn.has("clipboard") == 1 then
    return true
  end
  notify.error("Could not copy to the clipboard: no provider (see :h clipboard)")
  return false
end

--- `:%y+`, reporting instead of raising when there is no clipboard provider.
local function copy_all()
  if not has_clipboard() then
    vim.cmd("%y") -- the unnamed register still gets the text, as it did
    return
  end
  local ok, err = pcall(function()
    vim.cmd("%y+")
  end)
  if ok then
    notify.info("Copied entire buffer to clipboard")
  else
    notify.error("Could not copy: " .. tostring(err))
  end
end

---@param sel Ui.Menu.Selection|nil
local function copy_marked(sel)
  if selection.usable(sel) then
    ---@cast sel Ui.Menu.Selection
    local lines, regtype = selection.text(sel)
    vim.fn.setreg('"', lines, regtype)
    if not has_clipboard() then
      return
    end
    local ok, err = pcall(vim.fn.setreg, "+", lines, regtype)
    if ok then
      notify.info("Copied selection to clipboard")
    else
      notify.error("Could not copy: " .. tostring(err))
    end
  else
    copy_all()
  end
end

local function paste_clipboard()
  local ok, text = pcall(vim.fn.getreg, "+")
  if not ok or type(text) ~= "string" or text == "" then
    notify.info("System clipboard is empty")
    return
  end
  local lines = vim.split(text, "\n", { plain = true })
  -- Whole lines end in a line break: that is the end of the last line, not one more.
  if #lines > 1 and lines[#lines] == "" then
    lines[#lines] = nil
  end
  vim.api.nvim_put(lines, "l", true, true)
end

--- Write the buffer, reporting instead of raising (unnamed, read-only, ...).
local function save_buffer()
  local ok, err = pcall(function()
    vim.cmd("write")
  end)
  if ok then
    notify.info("Saved " .. vim.fn.fnamemodify(vim.api.nvim_buf_get_name(0), ":t"))
  else
    notify.error("Could not save: " .. tostring(err))
  end
end

local function save_all()
  -- `silent! wall` would swallow every failure and still report success:
  -- write buffer by buffer instead, and say how many did not go through.
  local saved, failed = 0, 0
  for _, b in ipairs(vim.api.nvim_list_bufs()) do
    if
      vim.api.nvim_buf_is_loaded(b)
      and vim.bo[b].modified
      and vim.bo[b].buftype == ""
      and vim.api.nvim_buf_get_name(b) ~= ""
    then
      local ok = pcall(vim.api.nvim_buf_call, b, function()
        vim.cmd("write")
      end)
      if ok then
        saved = saved + 1
      else
        failed = failed + 1
      end
    end
  end
  if failed > 0 then
    notify.error(("Saved %d, could not save %d buffer(s)"):format(saved, failed))
  else
    notify.info(saved == 0 and "Nothing to save" or ("Saved %d buffer(s)"):format(saved))
  end
end

---@param sel Ui.Menu.Selection|nil
local function delete_marked(sel)
  if selection.usable(sel) then
    ---@cast sel Ui.Menu.Selection
    selection.delete(sel)
    notify.info("Deleted selection")
  else
    notify.warn("No selection to delete")
  end
end

local function delete_all()
  -- The buffer the question is about: the window may show another one by the time of the answer.
  local buf = vim.api.nvim_get_current_buf()
  require("ui.kit").confirm({
    question = "Delete all content in buffer?",
    on_answer = function(yes)
      if not yes then
        return
      end
      if not vim.api.nvim_buf_is_valid(buf) then
        notify.warn("The buffer is gone, nothing deleted")
        return
      end
      vim.api.nvim_buf_call(buf, function()
        vim.cmd("%d")
      end)
      notify.info("Buffer cleared")
    end,
  })
end

--- Take the buffer of a deleted file away. One that was written to while the trash program ran stays: `:w` brings the
--- file back.
---@param buf integer
---@param tick integer  its changedtick when the deletion was agreed to
---@param said string
local function close_deleted(buf, tick, said)
  if not vim.api.nvim_buf_is_valid(buf) then
    notify.info(said)
  elseif vim.api.nvim_buf_get_changedtick(buf) ~= tick then
    notify.warn(said .. "; buffer kept open: it was edited during the delete")
  else
    local ok, err = pcall(vim.cmd.bdelete, { args = { buf }, bang = true })
    if ok then
      notify.info(said)
    else
      notify.warn(said .. "; buffer could not be closed: " .. tostring(err))
    end
  end
end

--- Send the file to the trash. Never deleted for good without a question of its own that says so.
local function delete_file()
  local buf = vim.api.nvim_get_current_buf()
  local filepath = vim.api.nvim_buf_get_name(buf)
  if filepath == "" then
    notify.warn("Buffer has no associated file")
    return
  end
  local trash = require("lib.nvim.fs.trash")
  local dialog = require("lib.nvim.ui.dialog")
  local filename = vim.fn.fnamemodify(filepath, ":t")
  local id = trash.identity(filepath)
  if not id or id.type == "directory" then
    notify.warn("There is no file to delete: " .. filename)
    return
  end

  --- What the question is about, and what would be lost with it.
  ---@param lines string[]
  ---@param question string
  ---@return string
  local function ask_text(lines, question)
    if vim.api.nvim_buf_is_valid(buf) and vim.bo[buf].modified then
      lines[#lines + 1] = "The buffer has unsaved changes, they are lost."
    end
    lines[#lines + 1] = question
    return table.concat(lines, "\n")
  end

  ---@return integer
  local function tick_now()
    return vim.api.nvim_buf_is_valid(buf) and vim.api.nvim_buf_get_changedtick(buf) or 0
  end

  ---@param err string|nil
  ---@param result Lib.Fs.Trash.Result|nil
  local function without_trash(err, result)
    local why = result and result.no_trash
    -- Gone, replaced or written to meanwhile, or the program may be at it still: nothing to ask about. A link is only
    -- deleted for good where the trash itself said that it has none for it.
    if
      (result and result.late)
      or not trash.is_same(filepath, id)
      or not (why or id.type == "file")
    then
      notify.error(("Failed to delete file: %s (%s)"):format(filename, err or "unknown error"))
      return
    end
    if #vim.api.nvim_list_uis() == 0 then
      notify.error(("Failed to delete file: %s (%s)"):format(filename, err or "unknown error"))
      return
    end
    dialog.typed(
      ask_text({
        filename,
        "It could not be sent to the trash: " .. (err or "unknown error"),
        "Still in place.",
      }, "Delete for good? This cannot be undone."),
      "delete",
      function(yes)
        if not yes then
          return
        end
        local tick = tick_now()
        trash.for_good(filepath, why or "put back", id, function(gone)
          if gone.ok then
            close_deleted(buf, tick, "File permanently deleted: " .. filename)
          else
            notify.error(
              ("Failed to delete file: %s (%s)"):format(filename, gone.err or "unknown error")
            )
          end
        end)
      end
    )
  end

  dialog.confirm({
    title = " Trash ",
    question = ask_text({ filename }, "Send to trash?"),
    default = 2,
    on_answer = function(yes)
      if not yes then
        return
      end
      if not trash.is_same(filepath, id) then
        notify.error("Not deleted, the file has changed since the question: " .. filename)
        return
      end
      local tick = tick_now()
      local started, start_err = pcall(trash.trash, filepath, function(ok, err, result)
        if ok then
          close_deleted(buf, tick, "File sent to trash: " .. filename)
        else
          without_trash(err, result)
        end
      end)
      if not started then
        without_trash(tostring(start_err))
      end
    end,
  })
end

--- 'shell' as an argument list, split as `:terminal` does it: at the blanks outside double quotes. Handed over as a
--- string, `jobstart` runs `<shell> <shellcmdflag> <shell>`, and Git Bash under Windows, where Neovim leaves the flags
--- of cmd.exe in place, ends at once with "/s: No such file or directory".
---@return string[]
local function shell_argv()
  local rest = vim.o.shell
  if vim.fn.executable(rest) == 1 then
    return { rest }
  end
  local argv = {}
  while true do
    local word, after = rest:match('^%s*"([^"]*)"(.*)$')
    if not word then
      word, after = rest:match("^%s*(%S+)(.*)$")
    end
    if not word then
      return argv
    end
    argv[#argv + 1] = word
    rest = after
  end
end

--- A terminal in the current file's directory. `cwd` is passed to `jobstart`
--- rather than interpolated into a `cd <dir>; $SHELL` string: the directory
--- comes from a buffer name, and a path may contain shell metacharacters.
local function open_terminal()
  local bufname = vim.api.nvim_buf_get_name(0)
  local cwd = vim.uv.cwd() or "."
  local dir = bufname ~= "" and vim.fn.fnamemodify(bufname, ":h") or cwd
  if vim.fn.isdirectory(dir) == 0 then
    dir = cwd
  end
  -- `enew` fails on a modified buffer that cannot be hidden; that is a report,
  -- not a traceback out of a menu callback.
  local ok_new, err_new = pcall(function()
    vim.cmd("enew")
  end)
  if not ok_new then
    notify.error("could not open a new buffer: " .. tostring(err_new))
    return
  end
  local argv = require("ui.util.start_argv")(shell_argv())
  local ok, job = pcall(vim.fn.jobstart, argv, { term = true, cwd = dir })
  if not ok or type(job) ~= "number" or job <= 0 then
    -- `bwipeout`, not `bdelete`: the latter leaves the empty buffer listed.
    pcall(function()
      vim.cmd("bwipeout!")
    end)
    local why = tostring(job)
    -- a shell that is not on $PATH, by the name the user gave it
    local has_plain, plain = pcall(require, "lib.nvim.cross.executable.plain")
    if has_plain then
      why = plain(why)
    end
    notify.error("could not open a terminal in " .. dir .. ": " .. why)
  end
end

local function open_color_picker()
  local ok, picker = pcall(require, "ui.colorpicker")
  if ok and picker and picker.open then
    pcall(picker.open)
  end
end

local function open_unicode_table()
  local ok, unicode = pcall(require, "emojis.unicode")
  if not ok then
    notify.warn("emojis.nvim not available")
    return
  end
  unicode.table_open()
end

--- Build the general sections for the current buffer/mode.
---@param cfg Ui.Menu.Opts
---@param mouse? boolean  anchor "Git Actions"' own popup the same way this
---  menu was opened (default true, matching `<RightMouse>`)
---@return Ui.ContextMenu.Item[]
function M.build(cfg, mouse)
  local out = {}
  local sec, on, hints = cfg.sections or {}, cfg.entries or {}, cfg.hints or {}
  -- Resolved now, while Visual mode (if any) is still live: the entries act
  -- on this snapshot, never on the mode at click time.
  local sel = selection.snapshot()

  ---@param key string
  ---@param label string
  ---@param fn function
  ---@param section string
  ---@return Ui.ContextMenu.Item|nil
  local function e(key, label, fn, section)
    if sec[section] == false then
      return nil
    end
    return contextmenu.entry(on[key], label, fn, hints[key], { icon = icons[key] })
  end

  contextmenu.group(
    out,
    contextmenu.heading("Code"),
    e("format", "Format Buffer", format_buffer, "code"),
    e("code_actions", "Code Actions", vim.lsp.buf.code_action, "code"),
    e("inspect", "Inspect", inspect_here, "code")
  )

  contextmenu.group(
    out,
    contextmenu.heading("Clipboard"),
    e("copy_all", "Copy All (Buffer)", copy_all, "clipboard"),
    e("copy_marked", "Copy Marked/Selected", function()
      copy_marked(sel)
    end, "clipboard"),
    e("paste", "Paste Content", paste_clipboard, "clipboard")
  )

  contextmenu.group(
    out,
    contextmenu.heading("File"),
    e("save", "Save", save_buffer, "file"),
    e("save_all", "Save All", save_all, "file")
  )

  contextmenu.group(
    out,
    contextmenu.heading("Delete"),
    e("delete_marked", "Delete Marked/Selected", function()
      delete_marked(sel)
    end, "delete"),
    e("delete_all", "Delete All (Clear Buffer)", delete_all, "delete"),
    e("delete_file", "Delete File", delete_file, "delete")
  )

  -- Git sits in Tools rather than in a section of its own: a named section
  -- holding a single entry is a frame around one row. Its items are
  -- gitsuite.nvim's own; absent or opted out (`integrations.git`) -> no row.
  --
  -- Shown as one plain entry from a static label, not a submenu built here:
  -- gitsuite.nvim has no `event` trigger of its own that would normally have
  -- loaded it before this menu opens (only `cmd`/a `BufReadPost`/`BufNewFile`
  -- that a file-less start never fires), and `installed()`'s own `require`
  -- probe would force lazy.nvim to load the whole plugin just to draw this
  -- row. `plugin_present` answers without loading it; the real items() --
  -- and the plugin behind it -- are required only once this entry is picked.
  local git_row
  if
    sec.tools ~= false
    and on.git
    and plugin_present("gitsuite.nvim", "gitsuite.integrations.menu")
  then
    git_row = contextmenu.entry(true, "Git Actions", function()
      local ok, git_menu = pcall(require, "gitsuite.integrations.menu")
      if not ok or type(git_menu.items) ~= "function" then
        notify.warn("Git Actions: not available")
        return
      end
      local ok_items, git_items = pcall(git_menu.items)
      if not (ok_items and type(git_items) == "table" and #git_items > 0) then
        notify.warn("Git Actions: nothing to show")
        return
      end
      contextmenu.open(git_items, { mouse = mouse ~= false, title = "Git Actions" })
    end, nil, { icon = icons.git })
  end

  contextmenu.group(
    out,
    contextmenu.heading("Tools"),
    e("terminal", "Open in terminal", open_terminal, "tools"),
    e("color_picker", "Color Picker", open_color_picker, "tools"),
    (sec.tools ~= false and on.unicode_table and installed("emojis.unicode"))
        and contextmenu.entry(true, "Unicode Table", open_unicode_table, hints.unicode_table, {
          icon = icons.unicode_table,
        })
      or nil,
    git_row
  )

  return out
end

return M
