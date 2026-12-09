---@diagnostic disable: need-check-nil, undefined-field

--- Public Lua functions of `ui.notify` and `ui.context` that no command table lists are described
--- in docs/configuration.md, and the entry modules declare their class (`ui`, `ui.slots`), so the
--- docs and the annotations cannot silently fall behind the code again.

---@param rel string
---@return string
local function read(rel)
  local fd = assert(io.open(vim.fs.joinpath(vim.fn.getcwd(), rel), "rb"), "cannot open " .. rel)
  local text = fd:read("*a")
  fd:close()
  return (text:gsub("\r", ""))
end

describe("API drift", function()
  it("docs/configuration.md names the public functions", function()
    local doc = read("docs/configuration.md")
    local missing = {}
    for _, name in ipairs({
      "history_lines",
      "clear_history",
      "go_to_context",
      "describe_overrides",
      "is_saved",
      "state_path",
    }) do
      assert.is_function(
        require("ui.notify")[name] or require("ui.context")[name],
        name .. " is gone: drop it from this list"
      )
      if not doc:find(name .. "(", 1, true) then
        missing[#missing + 1] = name
      end
    end
    assert.are.equal("", table.concat(missing, ", "))
  end)

  it("the entry modules declare a class for M", function()
    for rel, class in pairs({
      ["lua/ui/init.lua"] = "Ui",
      ["lua/ui/slots/init.lua"] = "Ui.Slots",
    }) do
      assert.is_truthy(
        read(rel):find("\n---@class " .. class .. "\nlocal M = {}\n", 1, true),
        rel .. " lacks `---@class " .. class .. "` before `local M = {}`"
      )
    end
  end)
end)
