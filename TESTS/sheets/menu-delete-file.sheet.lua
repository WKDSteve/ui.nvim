-- Feature sheet: "Delete File" of the editor's context menu. The user picks the row with the cursor, reads the question
-- and answers it with keys. The trash is a stand-in that moves into a folder of the fixture (or says that there is
-- none): the real one is never reached.

local function pick(note)
  return {
    { keys = "<F9>", note = note },
    { wait = "_G.float()", timeout = 5000, note = "the menu is open" },
    {
      lua = [[
      for _ = 1, vim.api.nvim_buf_line_count(0) do
        if vim.api.nvim_get_current_line():find("Delete File", 1, true) then break end
        vim.api.nvim_feedkeys("j", "mx", false)
      end]],
      note = "j until the cursor is on Delete File",
    },
    { expect = "vim.api.nvim_get_current_line():find('Delete File', 1, true) ~= nil" },
    { keys = "<CR>", note = "pick it" },
    { wait = "_G.shows('Send to trash?')", timeout = 5000, note = "it asks, and says trash" },
  }
end

local steps = {
  {
    lua = [[
    vim.opt.shortmess:append("I")
    vim.o.swapfile = false
    _G.dir = vim.fs.normalize(vim.fn.tempname())
    vim.fn.mkdir(_G.dir .. "/bin", "p")
    _G.no_trash = false
    require("lib.nvim.fs.trash").trash = function(path, cb)
      vim.schedule(function()
        if _G.no_trash then return cb(false, "no trash here", { ok = false, no_trash = "put back", path = path }) end
        cb(vim.uv.fs_rename(path, _G.dir .. "/bin/" .. vim.fs.basename(path)) == true)
      end)
    end
    function _G.float() return vim.api.nvim_win_get_config(0).relative ~= "" end
    function _G.shows(text)
      return _G.float() and table.concat(vim.api.nvim_buf_get_lines(0, 0, -1, false), "\n"):find(text, 1, true) ~= nil
    end
    function _G.there(name) return vim.fn.filereadable(_G.dir .. "/" .. name) == 1 end
    function _G.new(name)
      vim.fn.writefile({ "text" }, _G.dir .. "/" .. name)
      vim.cmd.edit(_G.dir .. "/" .. name)
      _G.buf = vim.api.nvim_get_current_buf()
    end
    require("ui.menu").setup({
      mouse = false, key = "<F9>", renderer = "kit", prewarm = false, entries = { delete_file = true },
    })
    _G.new("a.txt")]],
    note = "a file, the menu on a key with Delete File switched on, a trash of the fixture",
  },
  { keys = "ounsaved<Esc>", note = "a change that is not saved" },
}
local function add(list)
  for i = 1, #list do
    steps[#steps + 1] = list[i]
  end
end

add(pick("open the menu"))
add({
  {
    expect = "_G.shows('a.txt') and _G.shows('unsaved changes')",
    note = "it names the file and the unsaved changes",
  },
  { keys = "<CR>", note = "the focused answer" },
  { wait = "not _G.float()", timeout = 5000 },
  {
    expect = "_G.there('a.txt') and vim.api.nvim_get_current_buf() == _G.buf and vim.bo.modified",
    note = "is No: file, buffer and change are still there",
  },
})
add(pick("again"))
add({
  { keys = "y", note = "yes" },
  { wait = "not vim.bo[_G.buf].buflisted", timeout = 5000, note = "the buffer is closed" },
  {
    expect = "not _G.there('a.txt') and _G.there('bin/a.txt')",
    note = "the file lies in the trash",
  },

  { lua = "_G.no_trash = true; _G.new('b.txt')", note = "another file, where there is no trash" },
})
add(pick("open the menu"))
add({
  { keys = "y", note = "yes" },
  { wait = "_G.shows('for good')", timeout = 5000, note = "a new question: for good" },
  {
    expect = "_G.shows('no trash here') and _G.there('b.txt')",
    note = "with the reason, the file still in place",
  },
  {
    lua = "vim.wait(600)",
    note = "it takes no answer in its first half second (it comes unasked)",
  },
  { keys = "<CR>", note = "the focused answer" },
  { wait = "not _G.float()", timeout = 5000 },
  {
    expect = "_G.there('b.txt') and vim.bo[_G.buf].buflisted",
    note = "is Cancel: file and buffer stay",
  },
  { lua = "vim.cmd('silent! %bwipeout!'); vim.fn.delete(_G.dir, 'rf')", note = "clean up" },
})

return {
  id = "menu.delete-file",
  feature = "ui.context-menu",
  title = "Delete File of the context menu asks, sends to the trash, and never deletes for good without a new question",
  engine = "rpc",
  steps = steps,
}
