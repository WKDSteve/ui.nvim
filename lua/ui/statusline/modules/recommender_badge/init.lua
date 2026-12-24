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

---@return string
return function()
  -- `setup()` of the plugin leaves the component alone, so that nobody without
  -- a badge pays for it; the helper never pulls the plugin itself in.
  local statusline =
    require("ui.statusline.utils.component").get("recommender", "recommender.statusline")
  if not statusline then
    return ""
  end
  return statusline.status() or ""
end
