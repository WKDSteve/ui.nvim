---@diagnostic disable: need-check-nil, undefined-field, duplicate-set-field

--- "Delete File" of `ui.menu`: into the trash after a question, never for good without another one, and the buffer only
--- goes when the file is gone. The trash is a stand-in: nothing here reaches the real one.

local menu = require("ui.menu")
local trash = require("lib.nvim.fs.trash")
local dialog = require("lib.nvim.ui.dialog")

local function entry()
  for _, it in ipairs(menu.items(vim.api.nvim_get_current_buf())) do
    if it.name and it.name:find("Delete File", 1, true) then
      return it
    end
  end
end

describe("ui.menu Delete File", function()
  local real, dir, file, buf, first, home, confirms, typed, sent, said

  before_each(function()
    menu.setup({ mouse = false, key = false, entries = { delete_file = true } })
    first = vim.api.nvim_get_current_buf()
    home = vim.api.nvim_create_buf(true, false)
    vim.api.nvim_set_current_buf(home)
    vim.api.nvim_buf_set_lines(home, 0, -1, false, { "home" })
    vim.bo[home].modified = false
    dir = vim.fs.normalize(vim.fn.tempname())
    vim.fn.mkdir(dir, "p")
    file = dir .. "/doc.txt"
    vim.fn.writefile({ "text" }, file)
    vim.cmd.edit(vim.fn.fnameescape(file))
    buf = vim.api.nvim_get_current_buf()
    confirms, typed, sent, said = {}, {}, {}, {}
    real = {
      trash = trash.trash,
      confirm = dialog.confirm,
      typed = dialog.typed,
      notify = vim.notify,
      uis = vim.api.nvim_list_uis,
    }
    trash.trash = function(path, cb)
      sent[#sent + 1] = { path = path, cb = cb }
    end
    dialog.confirm = function(opts)
      confirms[#confirms + 1] = opts
    end
    dialog.typed = function(question, word, cb)
      typed[#typed + 1] = { question = question, word = word, cb = cb }
    end
    vim.notify = function(msg)
      said[#said + 1] = tostring(msg)
    end
    vim.api.nvim_list_uis = function()
      return { {} }
    end
  end)

  after_each(function()
    trash.trash, dialog.confirm, dialog.typed = real.trash, real.confirm, real.typed
    vim.notify, vim.api.nvim_list_uis = real.notify, real.uis
    vim.api.nvim_set_current_buf(first)
    for _, b in ipairs({ buf, home }) do
      if vim.api.nvim_buf_is_valid(b) then
        vim.api.nvim_buf_delete(b, { force = true })
      end
    end
    vim.fn.delete(dir, "rf")
    menu.setup({ mouse = false, key = false })
  end)

  local function listed()
    return vim.api.nvim_buf_is_valid(buf) and vim.bo[buf].buflisted
  end
  local function heard(text)
    return table.concat(said, "\n"):find(text, 1, true) ~= nil
  end

  it("asks with No first, and a no leaves everything", function()
    entry().cmd()
    assert.are.equal(1, #confirms)
    assert.are.equal(2, confirms[1].default)
    assert.is_truthy(confirms[1].question:find("doc.txt", 1, true))
    assert.is_truthy(confirms[1].question:find("Send to trash?", 1, true))
    assert.is_nil(confirms[1].question:find("unsaved", 1, true))
    confirms[1].on_answer(false)
    assert.are.equal(0, #sent)
    assert.are.equal(1, vim.fn.filereadable(file))
    assert.is_true(listed())
  end)

  it("names unsaved changes, and closes the buffer only once the file is in the trash", function()
    vim.api.nvim_buf_set_lines(buf, 0, -1, false, { "unsaved" })
    entry().cmd()
    assert.is_truthy(confirms[1].question:find("unsaved changes", 1, true))
    confirms[1].on_answer(true)
    -- by real path: the buffer name has a symlinked temp folder resolved (macOS: /tmp is /private/tmp)
    assert.are.equal(vim.uv.fs_realpath(file), vim.uv.fs_realpath(sent[1].path))
    assert.is_true(listed())
    vim.fn.delete(file)
    sent[1].cb(true)
    assert.is_false(listed())
    assert.is_true(heard("File sent to trash: doc.txt"))
  end)

  it("takes the buffer the question was about, not the one shown by then", function()
    entry().cmd()
    confirms[1].on_answer(true)
    vim.api.nvim_set_current_buf(home)
    sent[1].cb(true)
    assert.is_false(listed())
    assert.are.equal(home, vim.api.nvim_get_current_buf())
  end)

  it("keeps a buffer that was edited while the trash program ran", function()
    entry().cmd()
    confirms[1].on_answer(true)
    vim.api.nvim_buf_set_lines(buf, 0, -1, false, { "typed meanwhile" })
    sent[1].cb(true)
    assert.is_true(listed())
    assert.is_true(heard("buffer kept open"))
  end)

  it("without a trash asks again, and a no keeps file and buffer", function()
    vim.bo[buf].modified = true
    entry().cmd()
    confirms[1].on_answer(true)
    sent[1].cb(false, "no trash on this drive", { ok = false, no_trash = "put back" })
    assert.are.equal(1, vim.fn.filereadable(file))
    assert.are.equal(1, #typed)
    assert.are.equal("delete", typed[1].word)
    for _, text in ipairs({ "no trash on this drive", "unsaved changes", "for good" }) do
      assert.is_truthy(typed[1].question:find(text, 1, true), text)
    end
    typed[1].cb(false)
    assert.are.equal(1, vim.fn.filereadable(file))
    assert.is_true(listed())
  end)

  it("deletes for good after the second yes", function()
    entry().cmd()
    confirms[1].on_answer(true)
    sent[1].cb(false, "gio: not supported")
    typed[1].cb(true)
    vim.wait(1000, function()
      return heard("File permanently deleted")
    end, 5)
    assert.are.equal(0, vim.fn.filereadable(file))
    assert.is_false(listed())
  end)

  it("does not touch a file that is another one by the time of an answer", function()
    entry().cmd()
    vim.fn.writefile({ "somebody else's, longer" }, file)
    confirms[1].on_answer(true)
    assert.are.equal(0, #sent)
    assert.is_true(heard("has changed since the question"))

    entry().cmd()
    confirms[2].on_answer(true)
    sent[1].cb(false, "no trash", { ok = false, no_trash = "put back" })
    vim.fn.writefile({ "again somebody else's, longer still" }, file)
    typed[1].cb(true)
    vim.wait(1000, function()
      return heard("not what the question was about")
    end, 5)
    assert.are.equal(1, vim.fn.filereadable(file))
    assert.is_true(listed())
  end)

  it("does not ask for good where nobody can answer, or while the program may still run", function()
    entry().cmd()
    confirms[1].on_answer(true)
    sent[1].cb(false, "timeout", { ok = false, late = true })
    vim.api.nvim_list_uis = function()
      return {}
    end
    sent[1].cb(false, "no trash", { ok = false, no_trash = "put back" })
    assert.are.equal(0, #typed)
    assert.are.equal(1, vim.fn.filereadable(file))
    assert.is_true(listed())
  end)
end)
