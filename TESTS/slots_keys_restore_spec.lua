--- The keys of `ui.slots` when it is switched off: what the user had mapped
--- before, or mapped since, is still there.

local slots = require("ui.slots")

---@param lhs string
---@return string|nil
local function desc_of(lhs)
  return vim.fn.maparg(lhs, "n", false, true).desc
end

describe("ui.slots keys after disable()", function()
  after_each(function()
    slots.disable()
    for n = 1, 3 do
      pcall(vim.keymap.del, "n", "gs" .. n)
    end
  end)

  it("gives a replaced mapping back and leaves a newer one alone", function()
    vim.keymap.set("n", "gs1", "<Nop>", { desc = "before" })
    slots.setup({ enabled = true, persist = false, keys = { apply = "gs%d" } })
    assert.equals("ui.slots: apply slot 1", desc_of("gs1"))
    vim.keymap.set("n", "gs2", "<Nop>", { desc = "since" })
    slots.disable()
    assert.equals("before", desc_of("gs1"))
    assert.equals("since", desc_of("gs2"))
    assert.is_nil(desc_of("gs3"))
  end)

  it("removes a key that was given twice", function()
    slots.setup({ enabled = true, persist = false, keys = { apply = "gs%d", add = "gs1" } })
    slots.disable()
    assert.is_nil(desc_of("gs1"))
  end)
end)
