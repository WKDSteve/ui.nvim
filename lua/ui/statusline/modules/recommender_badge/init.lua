---@module 'ui.statusline.modules.recommender_badge'
--- recommender.nvim's own ready-made statusline component: how many alias
--- suggestions are open for the current buffer, e.g.
--- "3 alias suggestions open for this file"
--- (docs/statusline.md in recommender.nvim).
---
--- Renders empty when recommender.nvim is not installed, and empty again
--- when the buffer has nothing to suggest -- recommender.nvim's own
--- `status()` already returns "" for both cases, caches its analysis per
--- buffer against `changedtick`, and never raises, so this is a thin
--- require rather than a reimplementation.
---
--- It used to be the reimplementation: 79 lines here reaching into
--- `recommender.config` and `recommender.analyzers.*`, which would have
--- broken silently the moment either was renamed. Moved into the plugin
--- that owns the data (cross-feature report, finding E), the same shape
--- `sandbox_ambient` and `session_status` already had.

---The `recommender` module for which loading the component failed: that is not
---tried again on every redraw, only once the plugin itself is loaded anew.
---@type table|nil
local failed_for = nil

---The component, or nil as long as recommender.nvim is not loaded.
---
---`package.loaded["recommender"]` decides, not a `require`: this runs on the
---very first statusline redraw too, and a `require` of anything of the plugin
---would pull it in before it gets to load on its own lazy trigger (see the
---identical comment in filetree_cwd_mode's render function). Once the plugin
---is there, the component is fetched here, because nothing else does:
---`setup()` leaves it alone, so that nobody without a badge pays for it. It
---is one small file; the analysis it does is cached per change of the buffer.
---@return table|nil
local function component()
  local statusline = package.loaded["recommender.statusline"]
  if type(statusline) == "table" then
    return statusline
  end
  local plugin = package.loaded["recommender"]
  -- something that is not a table: being loaded right now
  if statusline ~= nil or type(plugin) ~= "table" or plugin == failed_for then
    return nil
  end
  local ok, loaded = pcall(require, "recommender.statusline")
  if ok and type(loaded) == "table" then
    return loaded
  end
  failed_for = plugin
  -- LuaJIT leaves a mark there after an error, and a later `require` of the
  -- repaired file would only say "loop or previous error"
  package.loaded["recommender.statusline"] = nil
  return nil
end

---@return string
return function()
  local statusline = component()
  if not statusline then
    return ""
  end
  return statusline.status() or ""
end
