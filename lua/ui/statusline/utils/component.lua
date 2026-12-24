---@module 'ui.statusline.utils.component'
--- The ready-made statusline component of a sibling plugin, once that plugin
--- is loaded -- never before: a segment runs on the very first statusline
--- redraw too, and a `require` of anything of the plugin would pull it in
--- before it gets to load on its own lazy trigger.
---
--- For a plugin that does not load its component itself. Only for a component
--- that is cheap to load and to draw, and starts nothing: whoever has the
--- segment in the statusline gets it without another word.

local M = {}

---Per component the plugin table for which loading it failed: that is not
---tried again on every redraw, only once the plugin itself is loaded anew.
---@type table<string, table>
local failed_for = {}

---The component, or nil as long as the plugin is not loaded.
---@param plugin string # The plugin's public module, the one with `setup()`.
---@param name string # The module of the component.
---@return table|nil
function M.get(plugin, name)
  local component = package.loaded[name]
  if type(component) == "table" then
    return component
  end
  local owner = package.loaded[plugin]
  -- something that is not a table: being loaded right now
  if component ~= nil or type(owner) ~= "table" or owner == failed_for[name] then
    return nil
  end
  local ok, loaded = pcall(require, name)
  if ok and type(loaded) == "table" then
    return loaded
  end
  failed_for[name] = owner
  -- LuaJIT leaves a mark there after an error, and a later `require` of the
  -- repaired file would only say "loop or previous error"
  package.loaded[name] = nil
  return nil
end

return M
