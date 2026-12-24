--- A "%" in text the statusline shows (a directory, a progress message) is
--- text, not a statusline item.

---@param expr string
---@return string
local function drawn(expr)
  return vim.api.nvim_eval_statusline(expr, { maxwidth = 1000 }).str
end

describe("statusline variant minimal", function()
  it("shows a working directory with a percent sign as it is called", function()
    local before = vim.fn.getcwd()
    local dir = vim.fn.tempname() .. "/100%fertig"
    vim.fn.mkdir(dir, "p")
    vim.cmd.cd(vim.fn.fnameescape(dir))
    local cwd = vim.fn.getcwd()
    local segment = require("ui.config.statusline.minimal").ui.statusline.modules.cwd()
    vim.cmd.cd(vim.fn.fnameescape(before))
    assert.is_truthy(cwd:find("100%fertig", 1, true))
    assert.equals(cwd, drawn(segment))
  end)
end)

describe("statusline module plugin_progress", function()
  it("shows a message with a percent sign", function()
    local style = require("lib.nvim.progress.styles.statusline")
    local running = style.start({ title = "[x]", text = "50% done" })
    local segment = require("ui.statusline.modules.plugin_progress")()
    style.finish(running)
    assert.is_truthy(drawn(segment):find("50% done", 1, true))
  end)
end)

describe("statusline modules that show another plugin's text", function()
  local names = { "main", "50% done", "a%{1+1}b", "%f%m" }

  after_each(function()
    for _, mod in ipairs({ "sessions.statusline", "sandbox.statusline", "filetree" }) do
      package.loaded[mod] = nil
    end
  end)

  it("session_status shows the name of a session as it is", function()
    for _, name in ipairs(names) do
      package.loaded["sessions.statusline"] = {
        component = function()
          return name .. " *"
        end,
      }
      assert.equals(name .. " *", drawn(require("ui.statusline.modules.session_status")()))
    end
  end)

  it("sandbox_ambient shows the name of an engine as it is", function()
    for _, name in ipairs(names) do
      package.loaded["sandbox.statusline"] = {
        status = function()
          return name .. " (2/5)"
        end,
      }
      assert.equals(name .. " (2/5)", drawn(require("ui.statusline.modules.sandbox_ambient")()))
    end
  end)

  it("filetree_cwd_mode shows the folder in the badge as it is, in both styles", function()
    for _, name in ipairs(names) do
      package.loaded["filetree"] = {
        feature = function()
          return {
            badge = function()
              return { text = "LOCK  " .. name, mode = "lock", hl = "Comment" }
            end,
          }
        end,
      }
      local render = require("ui.statusline.modules.filetree_cwd_mode")
      for _, badge_style in ipairs({ true, false }) do
        local shown = drawn(render({ badge_style = badge_style }))
        assert.is_truthy(shown:find("LOCK  " .. name .. " ", 1, true), shown)
      end
    end
  end)
end)
