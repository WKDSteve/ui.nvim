--- The folder Neovim is in was deleted by another program: `vim.uv.cwd()` is nil then, `getcwd()` is empty and
--- `vim.fs.root("")` raises. The statusline segments that ask for the cwd have to live with that.

---Run `fn` with a cwd whose folder is really gone.
---@param fn fun()
local function in_deleted_folder(fn)
  local before = vim.fn.getcwd()
  local dir = vim.fs.normalize(vim.fn.tempname())
  vim.fn.mkdir(dir, "p")
  vim.cmd.lcd(vim.fn.fnameescape(dir))
  vim.uv.fs_rmdir(dir)
  local ok, err = pcall(function()
    if vim.uv.cwd() then
      print("n/a  the folder an editor is in cannot be deleted here")
      return
    end
    fn()
  end)
  vim.cmd.lcd(vim.fn.fnameescape(before))
  pcall(vim.uv.fs_rmdir, dir)
  assert(ok, err)
end

describe("statusline in a deleted folder", function()
  it("draws the cwd segment of the default theme without a name", function()
    local columns = vim.o.columns
    vim.o.columns = 120
    local ok, err = pcall(in_deleted_folder, function()
      local segment = require("ui.statusline.themes.default").build("default").cwd()
      assert.is_truthy(segment:find("%#St_cwd_text#", 1, true), segment)
      local drawn = vim.api.nvim_eval_statusline(segment, { maxwidth = 200 }).str
      assert.is_truthy(drawn:find("󰉋", 1, true), drawn)
    end)
    vim.o.columns = columns
    assert(ok, err)
  end)

  it("has no area of its own for the tasks counter, a configured one stays", function()
    in_deleted_folder(function()
      local config = require("ui.statusline.modules.tasks_counter.config")
      assert.is_nil(config.resolve_area({ areas = {} }))
      assert.equals("fixed", config.resolve_area({ area = "fixed", areas = {} }))
    end)
  end)

  it("opens the menu of the git segment, for the repository of the buffer too", function()
    local clickable = require("ui.statusline.utils.clickable")
    local contextmenu = require("ui.contextmenu")
    local open, wrap, notify = contextmenu.open, clickable.wrap, vim.notify
    local handlers, opened, said = nil, 0, {}
    package.loaded["ui.statusline.modules.git_clickable"] = nil
    ---@diagnostic disable-next-line: duplicate-set-field
    clickable.wrap = function(render, on)
      handlers = on
      return wrap(render, on)
    end
    ---@diagnostic disable-next-line: duplicate-set-field
    contextmenu.open = function()
      opened = opened + 1
    end
    vim.notify = function(msg)
      said[#said + 1] = msg
    end
    local ok, err = pcall(in_deleted_folder, function()
      require("ui.statusline.modules.git_clickable")
      handlers.r()
      assert.equals(1, opened, vim.inspect(said))
      -- the segment shows the branch of a file elsewhere (gitsigns)
      vim.b.gitsigns_status_dict = { head = "main", root = vim.fn.tempname() }
      handlers.r()
      assert.equals(2, opened, vim.inspect(said))
    end)
    vim.b.gitsigns_status_dict = nil
    contextmenu.open, clickable.wrap, vim.notify = open, wrap, notify
    package.loaded["ui.statusline.modules.git_clickable"] = nil
    assert(ok, err)
  end)
end)
