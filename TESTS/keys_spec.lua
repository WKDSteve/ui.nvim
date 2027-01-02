-- See TESTS/config_spec.lua for what these suppressions cover and why.
---@diagnostic disable: need-check-nil, undefined-field, discard-returns

--- `ui.keys` -- the mappings under a prefix, as a tree and as a menu.

local keys = require("ui.keys")

describe("ui.keys", function()
  local hits = {}
  local PREFIX = "<leader>y"

  before_each(function()
    hits = {}
    vim.g.mapleader = " "
    vim.keymap.set("n", PREFIX .. "a", function()
      hits[#hits + 1] = "a"
    end, { desc = "Alpha" })
    vim.keymap.set("n", PREFIX .. "ba", function()
      hits[#hits + 1] = "ba"
    end, { desc = "Beta one" })
    vim.keymap.set("n", PREFIX .. "bb", function()
      hits[#hits + 1] = "bb"
    end, { desc = "Beta two" })
    vim.keymap.set("n", PREFIX .. "<C-x>", function()
      hits[#hits + 1] = "cx"
    end, { desc = "Control x" })
    vim.keymap.set("n", PREFIX .. "h", function() end, { desc = "which_key_ignore" })
    keys.setup({ groups = { [PREFIX .. "b"] = "Betas" } })
  end)

  after_each(function()
    for _, lhs in ipairs({ "a", "ba", "bb", "<C-x>", "h", "z" }) do
      pcall(vim.keymap.del, "n", PREFIX .. lhs)
    end
    pcall(vim.keymap.del, "n", PREFIX .. "z", { buffer = 0 })
    vim.cmd("silent! %bwipeout!")
  end)

  it("lists the mappings under a prefix, hidden ones excluded, sorted", function()
    local maps = keys.mappings(PREFIX)
    local rests = vim.tbl_map(function(m)
      return m.rest
    end, maps)
    assert.same({ "<C-X>", "a", "ba", "bb" }, rests)
    assert.equals("Alpha", maps[2].desc)
    assert.same({ "<C-X>" }, maps[1].tokens)
    assert.same({ "b", "a" }, maps[3].tokens)
  end)

  it("prefers a buffer-local mapping over the global one", function()
    vim.keymap.set("n", PREFIX .. "z", function() end, { desc = "global z" })
    vim.keymap.set("n", PREFIX .. "z", function() end, { desc = "local z", buffer = 0 })
    local maps = keys.mappings(PREFIX)
    local z
    for _, m in ipairs(maps) do
      if m.rest == "z" then
        z = m
      end
    end
    assert.equals("local z", z.desc)
    assert.is_true(z.buffer)
  end)

  it("builds leaves and named groups", function()
    local nodes = keys.tree(PREFIX)
    local by_token = {}
    for _, n in ipairs(nodes) do
      by_token[n.token] = n
    end
    assert.equals("Alpha", by_token["a"].label)
    assert.is_nil(by_token["a"].children)
    assert.equals("Betas", by_token["b"].label)
    assert.equals(2, #by_token["b"].children)
    assert.equals("Beta two", by_token["b"].children[2].label)
    assert.equals("Control x", by_token["<C-X>"].label)
  end)

  it("counts the mappings of a group without a name, one of them in the singular", function()
    local BARE = "<leader>Y"
    vim.keymap.set("n", BARE .. "oa", function() end, { desc = "only one" })
    vim.keymap.set("n", BARE .. "ta", function() end, { desc = "first" })
    vim.keymap.set("n", BARE .. "tb", function() end, { desc = "second" })
    local labels = {}
    for _, n in ipairs(keys.tree(BARE)) do
      labels[n.token] = n.label
    end
    for _, lhs in ipairs({ "oa", "ta", "tb" }) do
      vim.keymap.del("n", BARE .. lhs)
    end
    assert.same({ o = "1 mapping", t = "2 mappings" }, labels)
  end)

  it("opens a menu and a picked row runs the mapping", function()
    local surf = keys.open(PREFIX)
    assert.is_not_nil(surf)
    assert.is_true(vim.api.nvim_win_is_valid(surf.winid))
    surf:close()
    -- The runner behind a leaf feeds the raw keys.
    local nodes = keys.tree(PREFIX)
    local a
    for _, n in ipairs(nodes) do
      if n.token == "a" then
        a = n
      end
    end
    vim.api.nvim_feedkeys(a.mapping.raw, "mtx", false)
    assert.same({ "a" }, hits)
  end)

  it("cuts a long description instead of pushing the keys out of the window", function()
    vim.keymap.set("n", PREFIX .. "z", function() end, { desc = ("ä long one "):rep(30) })
    vim.keymap.set("n", PREFIX .. "ba", function() end, { desc = ("ä long one "):rep(30) })
    local surf = keys.open(PREFIX)
    local function check(keys_shown)
      local buf = vim.api.nvim_win_get_buf(surf.winid)
      local lines = vim.api.nvim_buf_get_lines(buf, 0, -1, false)
      local text = table.concat(lines, "\n")
      assert.is_not_nil(text:find("…", 1, true))
      for i, line in ipairs(lines) do
        assert.is_true(vim.fn.strdisplaywidth(line) <= vim.api.nvim_win_get_width(surf.winid))
        assert.is_true(vim.endswith(line, keys_shown[i]), line)
      end
    end
    check({ "<C-X> ", " a ", " b ▸ ", " z " })
    vim.api.nvim_feedkeys(vim.api.nvim_replace_termcodes("jj<CR>", true, false, true), "mx", false)
    vim.wait(5000, function()
      return vim.api.nvim_buf_get_lines(0, 0, 1, false)[1]:find("Back", 1, true) ~= nil
    end)
    surf = { winid = vim.api.nvim_get_current_win() }
    check({ "", "", " a ", " b " }) -- the row "Back" and the rule below it come first
    vim.api.nvim_win_close(surf.winid, true)
  end)

  it("returns nil for a prefix with nothing under it", function()
    assert.is_nil(keys.open("<leader>qqqq"))
  end)
end)

describe("ui.keys with a hidden buffer-local mapping", function()
  it("does not list the global mapping it covers", function()
    vim.keymap.set("n", "gzx", "<Nop>", { desc = "global" })
    vim.keymap.set("n", "gzx", "<Nop>", { desc = "which_key_ignore", buffer = true })
    local found = require("ui.keys").mappings("gz")
    vim.keymap.del("n", "gzx", { buffer = true })
    vim.keymap.del("n", "gzx")
    assert.same({}, found)
  end)
end)
