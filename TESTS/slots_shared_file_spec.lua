-- See TESTS/config_spec.lua for what these suppressions cover and why.
---@diagnostic disable: need-check-nil, undefined-field, discard-returns

--- `ui.slots.store` -- a data file that something else writes too: a second
--- Neovim of the same project, or a sync tool. The other side is played by
--- writing the file directly.

local config = require("ui.slots.config")
local store = require("ui.slots.store")

describe("ui.slots.store, with a data file others write too", function()
  local dir, messages, original_notify

  local function data_file()
    return dir .. "/global.json"
  end

  --- What the file holds: the path of the slot per number.
  ---@return table<integer, string>
  local function on_disk()
    local text = table.concat(vim.fn.readfile(data_file()), "\n")
    local out = {}
    for _, slot in ipairs(vim.json.decode(text).slots) do
      out[slot.n] = slot.path
    end
    return out
  end

  --- The other side saves: exactly these slots.
  ---@param slots table<integer, string|table>
  local function elsewhere(slots)
    local list = {}
    for n, slot in pairs(slots) do
      slot = type(slot) == "table" and vim.deepcopy(slot) or { path = slot }
      slot.n, slot.kind = n, "file"
      list[#list + 1] = slot
    end
    local text = vim.json.encode({ format = "ui.slots", version = 1, slots = list })
    vim.fn.writefile({ text }, data_file())
  end

  --- What the store holds: the path of the slot per number.
  ---@return table<integer, string>
  local function in_memory()
    local out = {}
    for _, slot in ipairs(store.list()) do
      out[slot.n] = slot.path or slot.kind
    end
    return out
  end

  ---@param text string
  ---@return boolean
  local function said(text)
    vim.wait(200, function()
      return table.concat(messages, "\n"):find(text, 1, true) ~= nil
    end, 5)
    return table.concat(messages, "\n"):find(text, 1, true) ~= nil
  end

  --- An empty store on a throw-away folder. The delay is long: a case decides
  --- itself when the slots are written.
  ---@param opts table|nil
  local function fresh(opts)
    store.reset()
    config.setup(
      vim.tbl_extend(
        "force",
        { data_dir = dir, scope = "global", save_delay_ms = 60000 },
        opts or {}
      )
    )
    store.reload()
  end

  before_each(function()
    dir = vim.fn.tempname()
    vim.fn.mkdir(dir, "p")
    messages = {}
    original_notify = vim.notify
    vim.notify = function(msg)
      messages[#messages + 1] = msg
    end
    fresh()
    store.add({ kind = "file", path = "one" })
    store.add({ kind = "file", path = "two" })
    store.add({ kind = "file", path = "three" })
    assert.is_true(store.flush())
  end)

  after_each(function()
    vim.wait(20)
    store.reset()
    config.reset()
    vim.notify = original_notify
    vim.fn.delete(dir, "rf")
  end)

  describe("a slot changed elsewhere", function()
    it("that is new there stays when slots are written here", function()
      elsewhere({ "one", "two", "three", [7] = "theirs" })
      assert.is_true(store.set(1, { kind = "file", path = "mine" }))
      assert.is_true(store.flush())
      local want = { "mine", "two", "three", [7] = "theirs" }
      assert.same(want, on_disk())
      assert.same(want, in_memory())
    end)

    it("keeps its new content when another one is edited, moved or cleared here", function()
      for _, change in ipairs({
        function()
          store.update(1, { label = "x" })
        end,
        function()
          store.move(1, 9)
        end,
        function()
          store.clear(1)
        end,
      }) do
        elsewhere({ "one", "two", "three" })
        store.reload()
        elsewhere({ "one", "two", "theirs" })
        change()
        assert.is_true(store.flush())
        assert.equals("theirs", on_disk()[3])
        assert.equals("theirs", store.get(3).path)
      end
    end)

    it("stays deleted when it was deleted there", function()
      elsewhere({ "one", [3] = "three" })
      store.set(1, { kind = "file", path = "mine" })
      assert.is_true(store.flush())
      assert.same({ "mine", [3] = "three" }, on_disk())
      assert.is_nil(store.get(2))
    end)

    it("outlives a clear of all slots, which only knew the ones it showed", function()
      elsewhere({ "one", "two", "three", [7] = "theirs" })
      store.clear_all()
      assert.is_true(store.flush())
      assert.same({ [7] = "theirs" }, on_disk())
    end)
  end)

  it("does not bring back a slot that was deleted here", function()
    elsewhere({ "one", "two", "three", [7] = "theirs" })
    store.clear(2)
    assert.is_true(store.flush())
    assert.same({ "one", [3] = "three", [7] = "theirs" }, on_disk())
    store.set(1, { kind = "file", path = "again" })
    assert.is_true(store.flush())
    assert.is_nil(on_disk()[2])
    assert.is_nil(store.get(2))
  end)

  describe("the cursor position noted in a slot", function()
    it("does not bring back a slot that was deleted elsewhere", function()
      store.update(2, { line = 5, col = 1 })
      elsewhere({ "one", [3] = "three" })
      assert.is_true(store.flush())
      assert.same({ "one", [3] = "three" }, on_disk())
      assert.is_nil(store.get(2))
    end)

    it("does not undo what was changed in the slot elsewhere", function()
      store.update(2, { line = 5 })
      store.update(2, { col = 3 })
      store.update(3, { line = 5, col = 1 })
      elsewhere({ "one", { path = "two", label = "theirs", line = 9 }, "another file" })
      assert.is_true(store.flush())
      local two = store.get(2)
      assert.same({ "theirs", 5, 3 }, { two.label, two.line, two.col })
      assert.equals("another file", store.get(3).path)
      assert.is_nil(store.get(3).line)
    end)

    it("is part of a slot that was set here and wins with it", function()
      store.set(2, { kind = "file", path = "mine" })
      store.update(2, { line = 5, col = 1 })
      elsewhere({ "one", "theirs", "three" })
      assert.is_true(store.flush())
      assert.equals("mine", on_disk()[2])
      assert.equals(5, store.get(2).line)
    end)
  end)

  it("lets the later write win where both sides changed the same slot", function()
    elsewhere({ "one", "theirs", "three" })
    store.set(2, { kind = "file", path = "mine" })
    assert.is_true(store.flush())
    assert.same({ "one", "mine", "three" }, on_disk())
  end)

  it("writes no slot it would refuse to read, and does not copy the file for it", function()
    -- `file:` addresses are for setup() only; the store itself does not check that.
    store.set(4, { kind = "url", url = "file:///x" })
    for i = 1, 3 do
      store.set(1, { kind = "file", path = "mine" .. i })
      assert.is_true(store.flush())
    end
    assert.is_nil(table.concat(vim.fn.readfile(data_file())):find("file:", 1, true))
    local names = {}
    for name in vim.fs.dir(dir) do
      names[#names + 1] = name
    end
    assert.same({ "global.json" }, names)
  end)

  it("keeps all slots when the file is gone", function()
    vim.fn.delete(data_file())
    store.set(1, { kind = "file", path = "mine" })
    assert.is_true(store.flush())
    assert.same({ "mine", "two", "three" }, on_disk())
  end)

  it("does not write over a file that is no longer one of ours, and saves later", function()
    for _, text in ipairs({ "my own notes", '{"format":"other","slots":[]}', "" }) do
      vim.fn.writefile({ text }, data_file())
      store.set(1, { kind = "file", path = "mine" })
      messages = {}
      assert.is_false((store.flush()))
      assert.same({ text }, vim.fn.readfile(data_file()))
      assert.is_true(said("the slots are not saved: not a ui.slots data file"))
      assert.equals("mine", store.get(1).path)
    end
    elsewhere({ "one", "two", "three", "theirs" })
    assert.is_true(store.flush())
    assert.same({ "mine", "two", "three", "theirs" }, on_disk())
  end)

  it("tells the views, and only when something came from elsewhere", function()
    local events = {}
    store.on_change(function(event)
      events[#events + 1] = event
    end)
    store.set(1, { kind = "file", path = "mine" })
    store.flush()
    assert.same({ "set" }, events)
    elsewhere({ "mine", "two", "three", "four" })
    store.set(1, { kind = "file", path = "mine again" })
    store.flush()
    assert.same({ "set", "set", "merge" }, events)
  end)

  describe("a number both sides gave away", function()
    it("add() takes the next free one of the file as it is now", function()
      elsewhere({ "one", "two", "three", "theirs", [6] = "theirs too" })
      assert.equals(5, store.add({ kind = "file", path = "mine" }))
      assert.equals(7, store.add({ kind = "file", path = "mine too" }))
      assert.is_true(store.flush())
      assert.same({ "one", "two", "three", "theirs", "mine", "theirs too", "mine too" }, on_disk())
    end)

    it("moves the slot added here on when it was taken before the write, and says so", function()
      assert.equals(4, store.add({ kind = "file", path = "mine" }))
      elsewhere({ "one", "two", "three", "theirs", "theirs too" })
      assert.is_true(store.flush())
      local want = { "one", "two", "three", "theirs", "theirs too", "mine" }
      assert.same(want, on_disk())
      assert.same(want, in_memory())
      assert.is_true(said("slot 4 was taken elsewhere in the meantime, now slot 6"))
    end)

    it("add() answers with the number the slot really got when it is written at once", function()
      fresh({ save_delay_ms = 0 })
      local json = require("lib.nvim.fs.json")
      local original, reads = json.read, 0
      json.read = function(...)
        reads = reads + 1
        if reads == 2 then
          -- between the look for a free number and the write
          elsewhere({ "one", "two", "three", "theirs" })
        end
        return original(...)
      end
      local n = store.add({ kind = "file", path = "mine" })
      json.read = original
      assert.equals(5, n)
      assert.same({ "one", "two", "three", "theirs", "mine" }, on_disk())
    end)

    it("does not lose the other slot to a move onto its number", function()
      store.move(1, 4)
      elsewhere({ "one", "two", "three", "theirs" })
      assert.is_true(store.flush())
      assert.equals("theirs", on_disk()[4])
      assert.is_true(vim.tbl_contains(vim.tbl_values(on_disk()), "one"))
    end)

    it("does not delete the other slot for one that came and went here", function()
      store.set(4, { kind = "file", path = "mine" })
      store.clear(4)
      elsewhere({ "one", "two", "three", "theirs" })
      assert.is_true(store.flush())
      assert.equals("theirs", on_disk()[4])
    end)

    it("moves a slot of this session only out of the way too", function()
      store.set(4, { kind = "cmd", cmd = "echo" })
      elsewhere({ "one", "two", "three", "theirs" })
      store.set(1, { kind = "file", path = "mine" })
      assert.is_true(store.flush())
      assert.same({ "mine", "two", "three", "theirs", "cmd" }, in_memory())
      assert.same({ "mine", "two", "three", "theirs" }, on_disk())
    end)

    it("is no conflict when both put the same there", function()
      store.add({ kind = "file", path = "same" })
      elsewhere({ "one", "two", "three", "same" })
      assert.is_true(store.flush())
      assert.same({ "one", "two", "three", "same" }, on_disk())
    end)
  end)

  describe("a number the user picks", function()
    local slots = require("ui.slots")

    before_each(function()
      slots.reset()
      slots.setup({ enabled = true, data_dir = dir, scope = "global", save_delay_ms = 60000 })
    end)

    after_each(function()
      slots.reset()
    end)

    it("is refused by add(slot, n) when it was taken elsewhere", function()
      elsewhere({ "one", "two", "three", "theirs" })
      local n, err = slots.add({ kind = "file", path = "mine" }, 4)
      assert.is_nil(n)
      assert.equals("taken", err)
      assert.equals("theirs", store.get(4).path)
    end)

    it("is offered and checked by the editor against the file as it is", function()
      elsewhere({ "one", "two", "three", "theirs" })
      local sheet = require("ui.kit.sheet")
      local original, fields = sheet.open, nil
      sheet.open = function(opts)
        fields = opts.fields
        return {}
      end
      require("ui.slots.view.editor").open({ kind = "file" })
      sheet.open = original
      local number = fields[#fields]
      assert.equals("number", number.name)
      assert.equals("5", number.default)
      -- and one that is taken while the sheet is open
      elsewhere({ "one", "two", "three", "theirs", "theirs too" })
      assert.is_false((number.validate("5")))
      assert.is_true((number.validate("6")))
    end)
  end)

  describe("another Neovim that is saving right now", function()
    --- The lock `lib.nvim.fs.with_lock` puts beside the data file.
    local function lock_file()
      return vim.fs.joinpath(vim.uv.fs_realpath(dir), ".global.json.lock")
    end

    it("is waited for, and what it wrote is taken over", function()
      vim.fn.writefile({ "1", "theirs" }, lock_file())
      vim.defer_fn(function()
        elsewhere({ "one", "two", "three", "theirs" })
        vim.fn.delete(lock_file())
      end, 60)
      store.set(1, { kind = "file", path = "mine" })
      assert.is_true(store.flush())
      assert.same({ "mine", "two", "three", "theirs" }, on_disk())
      assert.equals(0, vim.fn.filereadable(lock_file()))
    end)

    it("does not keep the slots from being saved when it never ends", function()
      vim.fn.writefile({ "1", "theirs" }, lock_file())
      store.set(1, { kind = "file", path = "mine" })
      assert.is_true(store.flush())
      assert.equals("mine", on_disk()[1])
      assert.equals(1, vim.fn.filereadable(lock_file()), "the lock is not ours to delete")
    end)
  end)
end)
