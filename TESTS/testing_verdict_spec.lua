-- See TESTS/config_spec.lua for what these suppressions cover and why.
---@diagnostic disable: need-check-nil, undefined-field, discard-returns

--- `ui.statusline.modules.testing_verdict` -- a thin require of testing.nvim's
--- own `testing.statusline.statusline()` plus a redraw on its event.
--- testing.nvim's plugin module is not loaded in this suite, so the
--- "installed" tests inject fakes of `testing` and `testing.statusline`.

local MODULE = "ui.statusline.modules.testing_verdict"
local GROUP = "UiStatuslineTestingVerdict"

describe(MODULE, function()
  local saved, render, preload

  ---@param statusline table|nil
  local function install(statusline)
    package.loaded["testing"] = {}
    package.loaded["testing.statusline"] = statusline
  end

  before_each(function()
    saved = { package.loaded["testing"], package.loaded["testing.statusline"] }
    preload = package.preload["testing.statusline"]
    package.loaded["testing"], package.loaded["testing.statusline"] = nil, nil
    package.loaded[MODULE] = nil
    render = require(MODULE)
  end)

  after_each(function()
    package.loaded["testing"], package.loaded["testing.statusline"] = saved[1], saved[2]
    package.preload["testing.statusline"] = preload
    pcall(vim.api.nvim_del_augroup_by_name, GROUP)
    package.loaded[MODULE] = nil
  end)

  it("renders empty without testing.nvim, and does not load it", function()
    local loaded = false
    package.preload["testing.statusline"] = function()
      loaded = true
      return {}
    end
    assert.equals("", render())
    assert.is_false(loaded)
  end)

  it("passes the component's text through, with % escaped", function()
    install({
      statusline = function()
        return "test: ✗ 3"
      end,
    })
    assert.equals("test: ✗ 3", render())
    package.loaded["testing.statusline"].statusline = function()
      return "50%"
    end
    assert.equals("50%%", render())
  end)

  it("renders empty when the component raises, says nothing, or is an older one", function()
    install({
      statusline = function()
        error("broken")
      end,
    })
    assert.equals("", render())
    package.loaded["testing.statusline"].statusline = function() end
    assert.equals("", render())
    package.loaded["testing.statusline"] = {}
    assert.equals("", render())
  end)

  it("draws again on User TestingRunDone, from the first render on", function()
    assert.is_false((pcall(vim.api.nvim_get_autocmds, { group = GROUP })))
    render()
    render()
    assert.equals(1, #vim.api.nvim_get_autocmds({ group = GROUP, event = "User" }))

    local draws = 0
    local real_cmd = vim.cmd
    ---@diagnostic disable-next-line: assign-type-mismatch
    vim.cmd = function(cmd)
      draws = draws + (cmd == "redrawstatus!" and 1 or 0)
    end
    local ok, err = pcall(vim.api.nvim_exec_autocmds, "User", {
      pattern = "TestingRunDone",
      data = { root = "/p", kind = "run", verdict = "green", ms = 1 },
    })
    vim.cmd = real_cmd
    assert.is_true(ok, tostring(err))
    assert.equals(1, draws)
  end)

  it("is in the statusline catalog", function()
    local found
    for _, entry in ipairs(require("ui.statusline.catalog")) do
      found = entry.key == "testing_verdict" and entry or found
    end
    assert.equals("testing.nvim", found.requires)
    assert.is_false(found.builtin)
  end)
end)
