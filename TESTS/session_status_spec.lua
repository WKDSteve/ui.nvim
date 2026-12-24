-- See TESTS/config_spec.lua for what these suppressions cover and why.
---@diagnostic disable: need-check-nil, undefined-field, discard-returns

--- `ui.statusline.modules.session_status` -- a thin require of sessions.nvim's
--- own ready-made `sessions.statusline.component()`. sessions.nvim is not on
--- this suite's runtimepath (a soft dependency, same contract as
--- recommender_badge/github_stats_badge), so the "installed" tests inject a
--- fake `sessions.statusline` module.

local session_status = require("ui.statusline.modules.session_status")

local COMPONENT = "sessions.statusline"

local function uninstall()
  package.loaded["sessions"] = nil
  package.loaded[COMPONENT] = nil
  package.preload[COMPONENT] = nil
end

---Put the component where `require` finds it; the count of its loads.
---@param load fun(): any
---@return { loads: integer }
local function installed(load)
  local seen = { loads = 0 }
  package.preload[COMPONENT] = function()
    seen.loads = seen.loads + 1
    return load()
  end
  return seen
end

local function session_main()
  return {
    component = function()
      return "main *"
    end,
  }
end

describe("ui.statusline.modules.session_status", function()
  after_each(uninstall)

  it("renders empty when sessions.nvim is not installed", function()
    uninstall()
    assert.equals("", session_status())
  end)

  it("does not pull the plugin in before it is loaded", function()
    local seen = installed(session_main)
    assert.equals("", session_status())
    assert.equals(0, seen.loads)
    assert.is_nil(package.loaded[COMPONENT])
    assert.is_nil(package.loaded["sessions"])
  end)

  it("appears once the plugin is loaded, although nothing else loads the component", function()
    local seen = installed(session_main)
    package.loaded["sessions"] = { setup = function() end }
    for _ = 1, 20 do
      assert.equals("main *", session_status())
    end
    assert.equals(1, seen.loads)
  end)

  it("tries a component that cannot be loaded once, not on every redraw", function()
    local seen = installed(function()
      error("broken")
    end)
    package.loaded["sessions"] = { setup = function() end }
    for _ = 1, 20 do
      assert.equals("", session_status())
    end
    assert.equals(1, seen.loads)
  end)

  it("renders empty when no session is active", function()
    package.loaded["sessions.statusline"] = {
      component = function()
        return ""
      end,
    }

    local out = session_status()

    uninstall()
    assert.equals("", out)
  end)

  it("passes sessions.nvim's own component text through unchanged", function()
    package.loaded["sessions.statusline"] = {
      component = function()
        return "main *"
      end,
    }

    local out = session_status()

    uninstall()
    assert.equals("main *", out)
  end)
end)
