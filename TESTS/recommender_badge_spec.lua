-- See TESTS/config_spec.lua for what these suppressions cover and why.
---@diagnostic disable: need-check-nil, undefined-field, discard-returns

--- `ui.statusline.modules.recommender_badge` -- a thin require of
--- recommender.nvim's own ready-made `recommender.statusline.status()`.
---
--- It used to be 79 lines reaching into `recommender.config` and
--- `recommender.analyzers.*`, and this spec used to assert the wording and
--- the per-buffer caching by injecting fakes for both. Logic and tests
--- moved into recommender.nvim (cross-feature report, finding E), where
--- they run against the real analyzer instead of a stub of it. What
--- remains here is the adapter contract -- the same shape
--- `sandbox_ambient_spec` and `session_status_spec` check.
---
--- recommender.nvim is not on this suite's runtimepath, so the "installed"
--- cases inject a fake module.

local recommender_badge = require("ui.statusline.modules.recommender_badge")

local COMPONENT = "recommender.statusline"

local function uninstall()
  package.loaded["recommender"] = nil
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

local function badge_of_three()
  return {
    status = function()
      return " 3 alias suggestions open for this file "
    end,
  }
end

describe("ui.statusline.modules.recommender_badge", function()
  after_each(uninstall)

  it("renders empty when recommender.nvim is not installed", function()
    uninstall()
    assert.equals("", recommender_badge())
  end)

  it("does not pull the plugin in before it is loaded", function()
    local seen = installed(badge_of_three)
    assert.equals("", recommender_badge())
    assert.equals(0, seen.loads)
    assert.is_nil(package.loaded[COMPONENT])
    assert.is_nil(package.loaded["recommender"])
  end)

  it("appears once the plugin is loaded, although nothing else loads the component", function()
    local seen = installed(badge_of_three)
    package.loaded["recommender"] = { setup = function() end }
    for _ = 1, 20 do
      assert.equals(" 3 alias suggestions open for this file ", recommender_badge())
    end
    assert.equals(1, seen.loads)
  end)

  it("tries a component that cannot be loaded once, not on every redraw", function()
    local seen = installed(function()
      error("broken")
    end)
    package.loaded["recommender"] = { setup = function() end }
    for _ = 1, 20 do
      assert.equals("", recommender_badge())
    end
    assert.equals(1, seen.loads)

    -- the plugin loaded anew (after an update, say): one more try
    local again = installed(badge_of_three)
    package.loaded["recommender"] = { setup = function() end }
    assert.equals(" 3 alias suggestions open for this file ", recommender_badge())
    assert.equals(1, again.loads)
  end)

  it("renders empty when there is nothing to suggest", function()
    package.loaded["recommender.statusline"] = {
      status = function()
        return ""
      end,
    }
    assert.equals("", recommender_badge())
  end)

  it("passes recommender.nvim's own badge through unchanged", function()
    package.loaded["recommender.statusline"] = {
      status = function()
        return " 3 alias suggestions open for this file "
      end,
    }
    assert.equals(" 3 alias suggestions open for this file ", recommender_badge())
  end)

  -- The adapter must not assume the sibling returns a string: a plugin
  -- mid-refactor returning nil should leave the statusline alone rather
  -- than concatenating nil into it.
  it("renders empty when the sibling returns nothing", function()
    package.loaded["recommender.statusline"] = {
      status = function()
        return nil
      end,
    }
    assert.equals("", recommender_badge())
  end)
end)
