-- Live check: the ui.slots bar beside what else is on the screen (ui.nvim/slots-live-check): the real own tree of
-- filetree.nvim, `:UI zen`, three windows, and a second project. The bar covers neither the tree nor another float, it is
-- away while zen is on and back in its place afterwards, and it shows the slots of the project Neovim is in.
-- No feature: filetree.nvim is no dependency.
return {
  id = "slots.neighbours",
  title = "ui.slots: the bar beside filetree.nvim, in zen, with three windows and after a change of project",
  task = "ui.nvim/slots-live-check",
  engine = "rpc",
  sizes = { { rows = 32, cols = 130 } },
  requires = {
    {
      lua = [[dofile(vim.fn.getcwd() .. "/TESTS/sheets/_plugins.lua").has("filetree.nvim")]],
      reason = "filetree.nvim is not beside this repository",
    },
  },
  steps = {
    {
      lua = [[dofile(vim.fn.getcwd() .. "/TESTS/sheets/_plugins.lua").add("filetree.nvim")
      vim.opt.shortmess:append("I")
      vim.o.swapfile = false
      vim.g.have_nerd_font = false
      _G.base = vim.fn.tempname()
      vim.fn.mkdir(_G.base, "p")
      _G.base = vim.fs.normalize(vim.uv.fs_realpath(_G.base))
      for _, rel in ipairs({ "one/README.md", "one/TODO.md", "two/OTHER.md" }) do
        local path = _G.base .. "/" .. rel
        vim.fn.mkdir(vim.fs.dirname(path) .. "/.git", "p")
        vim.fn.writefile(vim.fn["repeat"]({ ("x"):rep(120) }, 40), path)
      end
      vim.cmd.cd(vim.fn.fnameescape(_G.base .. "/one"))
      vim.cmd.edit("README.md")
      require("ui").setup({ usrcmds = true, zen = true, slots = { enabled = true, show = true } })
      require("filetree").setup({
        adapter = "native",
        deps_popup = false,
        native = { width = 30 },
        features = { session = { enabled = false }, close_on_open = { enabled = false } },
      })

      ---The screen as it is drawn, one string per row.
      local function screen()
        vim.cmd.redraw()
        local rows = {}
        for r = 1, vim.o.lines do
          local cells = {}
          for c = 1, vim.o.columns do cells[c] = vim.fn.screenstring(r, c) end
          rows[r] = table.concat(cells)
        end
        return rows
      end
      ---The names on the chips that are on the screen, in order: what ends with the right side of a chip at the edge.
      _G.chips = function()
        local out = {}
        for _, row in ipairs(screen()) do
          out[#out + 1] = row:match("(%u+%.md)%s*│$")
        end
        return table.concat(out, " ")
      end
      ---Nothing is left of a chip or of the line beside the tree, not even a corner.
      _G.bare = function()
        return not table.concat(screen()):find("│", 1, true)
      end
      ---{ top, left, bottom, right } of every float and of the tree, by name.
      _G.boxes = function()
        local out = {}
        for _, win in ipairs(vim.api.nvim_tabpage_list_wins(0)) do
          local cfg = vim.api.nvim_win_get_config(win)
          local ft = vim.bo[vim.api.nvim_win_get_buf(win)].filetype
          if not cfg.hide and (cfg.relative ~= "" or win == require("filetree").adapter().get_winid()) then
            local at = vim.api.nvim_win_get_position(win)
            out[#out + 1] = {
              top = at[1], left = at[2], ft = ft,
              bottom = at[1] + vim.api.nvim_win_get_height(win) - 1,
              right = at[2] + vim.api.nvim_win_get_width(win) - 1,
            }
          end
        end
        return out
      end
      ---No two of them share a cell; the error names the two that do.
      _G.apart = function()
        local b = _G.boxes()
        for i = 1, #b do
          for k = i + 1, #b do
            if b[i].left <= b[k].right and b[k].left <= b[i].right and b[i].top <= b[k].bottom and b[k].top <= b[i].bottom then
              error(vim.inspect({ b[i], b[k] }), 0)
            end
          end
        end
        return true
      end
      ---The tree as the screen shows it.
      _G.tree_shows = function(text)
        for _, row in ipairs(screen()) do
          if vim.fn.strcharpart(row, 0, 30):find(text, 1, true) then return true end
        end
        return false
      end]],
      note = "two projects, the bar on, the own tree of filetree.nvim",
    },
    { keys = ":UI slots add<CR>" },
    { keys = ":edit TODO.md<CR>" },
    { keys = ":UI slots add<CR>", note = "two slots in the first project" },
    { wait = [[_G.chips() == "README.md TODO.md"]], timeout = 5000 },

    { lua = [[require("filetree").adapter().open_cwd()]], note = "the tree" },
    { wait = [[_G.tree_shows("README.md") and _G.tree_shows("TODO.md")]], timeout = 5000 },
    {
      expect = [[#_G.boxes() == 2 and _G.apart()]],
      note = "the tree and the bar: nothing overlaps",
    },
    { expect = [[_G.chips() == "README.md TODO.md"]] },
    { lua = [[_G.before = _G.boxes()]] },

    { keys = "<C-w>l" },
    { keys = ":UI zen<CR>", note = "zen" },
    { wait = [[_G.bare()]], timeout = 5000, note = "neither bar nor tree" },
    { keys = ":UI slots move 1 3<CR>", note = "the bar is drawn anew underneath" },
    { steady = 300 },
    { expect = [[_G.bare()]], note = "and does not come up through it" },
    { keys = ":UI slots move 3 1<CR>" },
    { keys = ":UI zen<CR>", note = "and out of it" },
    { wait = [[_G.chips() == "README.md TODO.md" and _G.tree_shows("TODO.md")]], timeout = 5000 },
    { expect = [[vim.deep_equal(_G.boxes(), _G.before)]], note = "everything is where it was" },

    { keys = ":vsplit<CR>" },
    { keys = ":split<CR>", note = "three windows beside the tree" },
    { wait = [[_G.chips() == "README.md TODO.md"]], timeout = 5000 },
    { expect = [[vim.deep_equal(_G.boxes(), _G.before)]], note = "the bar did not jump" },
    { keys = "<C-w>w<C-w>w<C-w>w<C-w>w" },
    { expect = [[vim.deep_equal(_G.boxes(), _G.before)]], note = "nor while the focus goes round" },

    {
      lua = [[vim.cmd.cd(vim.fn.fnameescape(_G.base .. "/two"))]],
      note = "a second project, without slots",
    },
    { wait = [[_G.chips() == ""]], timeout = 5000, note = "the slots of the first are gone" },
    { lua = [[vim.cmd.wincmd("l") vim.cmd.edit(vim.fn.fnameescape(_G.base .. "/two/OTHER.md"))]] },
    { keys = ":UI slots add<CR>" },
    { wait = [[_G.chips() == "OTHER.md"]], timeout = 5000, note = "its own one" },
    { expect = [[_G.apart()]] },
    { lua = [[vim.cmd.cd(vim.fn.fnameescape(_G.base .. "/one"))]], note = "back" },
    {
      wait = [[_G.chips() == "README.md TODO.md"]],
      timeout = 5000,
      note = "the two of the first project",
    },
    { expect = [[_G.apart()]] },
  },
}
