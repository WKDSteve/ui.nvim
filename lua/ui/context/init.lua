---@module 'ui.context'
--- Sticky code context: the lines that *enclose* the top of the window,
--- pinned over its first rows while the body scrolls beneath them -- the
--- `function outer()` / `if cond then` / `for ...` you are inside, when the
--- line that says so has scrolled off. nvim-treesitter-context's job, on the
--- frame side of this plugin: one float per window, the same width, drawn
--- over the window's own first rows.
---
--- How the context is found: the first visible line's innermost Tree-sitter
--- node, walked up through its ancestors. Every ancestor that *starts above
--- the top line* and whose node type names a scope (`function`, `class`,
--- `if_statement`, `for`, ... -- `cfg.node_types`, matched by Lua pattern so
--- one list covers every grammar's spelling) contributes its first source
--- line, outermost first. That is a heuristic, not a per-language query
--- file, and it is the trade this module makes: no query to keep per
--- grammar, at the price of an occasional scope a query would have named
--- differently. `cfg.node_types` is the knob, `cfg.exclude_node_types` its
--- veto: a type is a scope when it matches the first and not the second, except
--- that a `node_types` entry anchored at both ends (`^if_expression$`) names one
--- exact type the excludes cannot veto -- how a single member of an excluded
--- family (`_expression$`) is taken back. docs/configuration.md lists what the
--- shipped patterns pin per language.
---
--- How it is drawn: a scratch buffer holding the context lines verbatim,
--- with the same parser started on it so keywords keep their colours, in a
--- non-focusable float at `row 0` of the window. The gutter is reproduced by
--- width (`textoff`) and, with `'number'` on, shows the source line number of
--- each context line in `LineNr`, which is also what makes the overlay read
--- as part of the window rather than a box on top of it.
---
--- Cost: one debounced refresh per scroll/edit/enter, each a parse of the
--- range above the top line (incremental after the first) and one ancestor
--- walk. Windows that cannot show a context -- floats, special buffers, a
--- filetype without a parser, a window too short to give up rows -- are
--- skipped before any of that runs. A window whose cursor sits on the rows
--- the overlay would cover shows none, so the cursor line is never hidden.
---
--- Markdown headings are drawn as headings rather than as raw source: each
--- line takes its level's `@markup.heading.N.markdown` colours (the same
--- groups the buffer's own headings use, so a colorscheme's per-level palette
--- carries over), a full-width band in that level's background, and the
--- leading `#` marker is overlaid with a level icon. The icon is exactly as
--- wide as the marker it covers, so the text keeps its source columns and
--- deeper levels indent by their level -- the hierarchy reads at a glance.
--- `cfg.headings` is the knob.
---
--- How deep a Markdown context reaches is two separate limits.
--- `headings.max_level` (1..6) leaves every heading deeper than that level out
--- of the pinned chain; `max_lines` caps how many rows the chain may take, as
--- one integer for every filetype or as a table keyed by filetype
--- (`{ default = 3, markdown = 6 }`). The level cap runs first: inside an H5
--- with `max_level = 4` the chain is H1..H4, and that is then trimmed to
--- `max_lines`.
---
--- `:UI sticky depth` / `lines` set those two at runtime. With `persist = true`
--- the values a command set are also written to a JSON file (`ui.context.state`)
--- and applied on top of the configured ones at the next `setup`; `reset` drops
--- them again and returns to what the configuration said.
---
--- Off by default; `ui.setup({ context = true })` or `:UI sticky on` (`:UI
--- context` is the older spelling of the same command).
---
--- `cfg.position` (`Ui.Context.Position`) says where the overlay sits.
--- `anchor = "top"` (the default) and `"bottom"` keep the look above --
--- full window width, at the top or the bottom. The six corner/centre
--- values (`"top-right"`, `"bottom-center"`, ...) switch to a compact box
--- sized to its own content instead of the window; `position.row`/`col`
--- override the anchor's row/column outright, for exact placement.
---
--- `cfg.style` picks how that content is drawn. `"mimic"` (the default) is
--- everything above: gutter reproduced, Tree-sitter colours, per-heading
--- bands. `"chips"` draws the same entries as coloured chips instead --
--- lsp.nvim's winbar breadcrumb, redrawn into a real buffer line instead of
--- a `'winbar'` string -- which is the style a compact anchor is meant to be
--- paired with (a `"mimic"` box narrower than the window still works, it
--- just carries less of the "looks like the buffer" illusion once it is not
--- flush with the window's own gutter).
---
--- `cfg.chips` (only read when `style = "chips"`) has two independent axes.
--- `layout`: `"row"` (default) joins every entry into one breadcrumb line;
--- `"stack"` draws one chip per line instead, like `"mimic"`'s one row per
--- entry, so a long entry's own truncation never eats into a shorter one
--- sharing the same line. `shape`, from the shared `ui.kit.presets`
--- vocabulary: `"rounded_chip"` (default) is the cap-body-cap look;
--- `"chip"` drops the caps for a flat coloured block; `"classic"` drops the
--- coloured background entirely, just the heading/scope colour on plain
--- text. Old names (`"rounded"`/`"rect"`) still work.

local state = require("ui.context.state")
local presets = require("ui.kit.presets")
local strings = require("lib.lua.strings.core")

local M = {}

local NS = vim.api.nvim_create_namespace("ui_context")
local AUGROUP = "UiContext"

---@class Ui.Context.Opts
---@field max_lines? integer|table<string, integer>
---@field trim? "outer"|"inner"
---@field min_window_height? integer
---@field debounce_ms? integer
---@field line_numbers? boolean
---@field node_types? string[]
---@field exclude_node_types? string[]
---@field exclude_filetypes? string[]
---@field zindex? integer
---@field headings? boolean|Ui.Context.HeadingOpts
---@field persist? boolean  # keep what `:UI sticky depth`/`lines` set across restarts (default false)
---@field state_file? string  # where; `~`/`$VAR` expanded, relative to the cwd at `setup`; default `stdpath("state")/ui.nvim/sticky.json`
---@field position? Ui.Context.Position
---@field style? "mimic"|"chips"  # `"mimic"` (default): full window width, reproduces the gutter, reads as real buffer rows. `"chips"` : rounded or rectangular coloured chips (like lsp.nvim's winbar breadcrumb), sized to their content -- meant for a `position.anchor` off the default `"top"`.
---@field chips? Ui.Context.ChipsOpts  # only read when `style = "chips"`

---@class Ui.Context.ChipsOpts
---@field layout? "row"|"stack"  # `"row"` (default): every entry joined into one breadcrumb line. `"stack"`: one chip per line, like `"mimic"`'s one-line-per-entry, but chip-styled -- never truncates one entry's own text just because another entry made the combined line too long.
---@field shape? Ui.Kit.Preset  # `"rounded_chip"` (default): a left/right cap, lsp.nvim's winbar look. `"chip"`: a flat coloured block, no caps. `"classic"`: no coloured background at all. Old names (`"rounded"`/`"rect"`) still accepted.

---@class Ui.Context.Position
---@field anchor? "top"|"bottom"|"top-left"|"top-right"|"top-center"|"bottom-left"|"bottom-right"|"bottom-center"
--- Default `"top"`. `"top"`/`"bottom"` span the full window width, at the top
--- (as before) or the bottom. Any of the six corner/centre values switch the
--- overlay to a compact box sized to its own content, anchored there.
---@field row? integer  # explicit row (0-based, within the window); overrides the anchor's vertical placement
---@field col? integer  # explicit col (0-based, within the window); overrides the anchor's horizontal placement
--- `setup({ position = {...} })` replaces the whole table, not just the keys
--- given: an anchor-only call also drops a `row`/`col` an earlier call set.

---@class Ui.Context.HeadingOpts
---@field enable? boolean
---@field max_level? integer  # 1..6; a heading deeper than this is not pinned (6 = every level)
---@field icons? string[]|false  # one glyph per level 1..6, each drawn over the `#` marker; false = keep the `#`s

---@class Ui.Context.Headings
---@field enable boolean
---@field max_level integer
---@field icons string[]|false

local DEFAULT_MAX_LINES = 3
local MAX_HEADING_LEVEL = 6

---@class Ui.Context.Config
---@field max_lines integer|table<string, integer> # rows the overlay may take; 0 = unlimited; a table maps filetype -> rows, `default` for the rest
---@field trim "outer"|"inner"         # which contexts to drop past `max_lines`: the outer (default) or the inner ones
---@field min_window_height integer    # a window shorter than this shows no context
---@field debounce_ms integer          # after a scroll/edit; 0 = refresh at once
---@field line_numbers boolean         # source line numbers in the gutter when 'number' is on
---@field node_types string[]          # Lua patterns; a node whose type matches one is a scope. Anchored both ends (`^name$`) = that exact type, which the excludes cannot veto
---@field exclude_node_types string[]  # Lua patterns; a matching type is not a scope, checked before `node_types` (except for an exact `^name$` entry there)
---@field exclude_filetypes string[]
---@field zindex integer
---@field headings Ui.Context.Headings # how a Markdown heading context line is drawn
---@field persist boolean              # `:UI sticky depth`/`lines` are written to `state_file` and read back at the next `setup`
---@field state_file string|nil        # absolute, already resolved; nil = `ui.context.state.default_path()`
---@field style "mimic"|"chips"        # how the pinned entries are drawn
---@field chips { layout: "row"|"stack", shape: Ui.Kit.Preset } # only read when style = "chips"
---@field position Ui.Context.Position # where the overlay sits

--- The shipped tunables. `max_lines` is kept as a map here (the form the layers
--- merge entry by entry); `resolve` turns a map that only holds `default` back
--- into the plain number.
local DEFAULTS = {
  persist = false,
  max_lines = { default = DEFAULT_MAX_LINES },
  trim = "outer",
  min_window_height = 6,
  debounce_ms = 30,
  line_numbers = true,
  node_types = {
    "function",
    "method",
    "^class",
    "^struct", -- not `struct` anywhere: that also took Lua's `table_constructor` and C++'s `destructor_name`
    "^union", -- c, c++: union_specifier
    "impl",
    "^module",
    "^mod_item$", -- rust
    "namespace",
    "interface",
    "^enum",
    "trait",
    "^if_statement$",
    "^elseif",
    "^elif", -- python, bash
    "^else_clause$",
    "^else_statement$", -- lua
    "^linkage_specification$", -- c, c++: `extern "C" {`
    "^for",
    "_for_statement$", -- java: enhanced_for_statement; bash: c_style_for_statement
    "^while",
    "^repeat",
    "^do_statement$",
    "switch",
    "^case",
    "^match",
    "^try",
    "catch",
    "^finally",
    "^with_statement",
    "^section$", -- markdown: a heading's section starts on the heading line
    -- Exact names: the excludes below would swallow every one of them
    -- (`_expression$`, `^type`), and none of these is a bare expression.
    "^if_expression$", -- rust, kotlin
    "^for_expression$", -- rust
    "^while_expression$", -- rust
    "^loop_expression$", -- rust
    "^match_expression$", -- rust
    "^when_expression$", -- kotlin
    "^when_entry$", -- kotlin: `1 -> {` (not its `control_structure_body`, which starts at the brace)
    "^constructor_declaration$", -- java, c#
    "^compact_constructor_declaration$", -- java: a record's `Name {`
    "^secondary_constructor$", -- kotlin
    "^destructor_declaration$", -- c#: `~Name()`
    "^function_expression$", -- javascript, typescript: `describe("x", function () {`
    "^func_literal$", -- go: `t.Run("x", func(t *testing.T) {`
    "^type_declaration$", -- go: `type T struct {`
    "^expression_case$", -- go: `case 1:`
    "^type_case$", -- go: `case int:` in a type switch
    "^default_case$", -- go
    "^communication_case$", -- go: `case <-ch:` in a select
    "^except_clause$", -- python
    "^except_group_clause$", -- python: `except*`
    "^switch_expression$", -- java (a `switch` statement is one too), c#
    "^do_while_statement$", -- kotlin
    "^record_declaration$", -- java, c#
    "^internal_module$", -- typescript: `namespace Foo {`
    "^block_mapping_pair$", -- yaml: the parent keys of a deeply nested key (`jobs:` > `build:` > `steps:`)
  },
  exclude_node_types = {
    "call",
    "invocation", -- java: method_invocation (`method` in node_types would take it for a method)
    "argument",
    "parameter",
    "_type$",
    "^type",
    "declarator",
    "_expression$",
    "^string",
  },
  exclude_filetypes = {
    "help",
    "qf",
    "neo-tree",
    "filetree",
    "TelescopePrompt",
    "snacks_picker_input",
    "lazy",
    "mason",
  },
  zindex = 20,
  headings = {
    enable = true,
    max_level = MAX_HEADING_LEVEL,
    -- nf-md-numeric_N_box_outline, N = 1..6. `nr2char`, not a literal: an
    -- editor pass has dropped private-use glyphs from source files before.
    icons = (function()
      local out = {}
      for level = 1, 6 do
        out[level] = vim.fn.nr2char(0xF0CA1 + (level - 1) * 2)
      end
      return out
    end)(),
  },
  style = "mimic",
  chips = { layout = "row", shape = "rounded_chip" },
  position = { anchor = "top" },
}

--- Which edge(s) an anchor pins to. `h = "full"` means the overlay spans the
--- whole window width (the `"top"`/`"bottom"` values); any other `h` switches
--- `draw()` into the compact, content-sized box.
---@type table<string, { v: "top"|"bottom", h: "full"|"left"|"right"|"center" }>
local ANCHORS = {
  ["top"] = { v = "top", h = "full" },
  ["bottom"] = { v = "bottom", h = "full" },
  ["top-left"] = { v = "top", h = "left" },
  ["top-right"] = { v = "top", h = "right" },
  ["top-center"] = { v = "top", h = "center" },
  ["bottom-left"] = { v = "bottom", h = "left" },
  ["bottom-right"] = { v = "bottom", h = "right" },
  ["bottom-center"] = { v = "bottom", h = "center" },
}

---@type string[]
local ANCHOR_NAMES = vim.tbl_keys(ANCHORS)
table.sort(ANCHOR_NAMES)

---@type boolean
local enabled = false

--- Scope verdict per node type, cleared whenever the configuration changes.
---@type table<string, boolean>
local scope_cache = {}

--- What `:UI sticky depth` / `lines` changed, in the saved form: the `commands`
--- layer of the config store, and what `persist` writes out.
---@type Ui.Context.Saved
local overrides = {}

---@internal
---A `max_lines` value if it is a non-negative number, else nil. `math.huge`
---means "no limit", which is what 0 says and what a JSON file can hold.
---@param v any
---@return integer|nil
local function as_line_count(v)
  if type(v) == "number" and v >= 0 then
    return v == math.huge and 0 or math.floor(v)
  end
  return nil
end

---@internal
---A heading level clamped into 1..6, or nil for anything that is not a number.
---@param v any
---@return integer|nil
local function as_heading_level(v)
  if type(v) ~= "number" or v ~= v then
    return nil
  end
  return math.min(math.max(math.floor(v), 1), MAX_HEADING_LEVEL)
end

---@internal
---The liberal forms a layer may use, made canonical before the schema check:
---a plain `max_lines` number becomes `{ default = n }` (the map the layers merge
---entry by entry), `headings = true/false` means `headings.enable`, a level is
---clamped into 1..6, an old chip shape name is mapped onto its preset, a
---`position` without a valid anchor gets `"top"`, and `state_file` is resolved
---once, against the cwd at `setup`.
---@param opts table  a private copy of the layer's options
---@param issues string[]
---@return table
local function normalize(opts, issues)
  local describe = require("lib.lua.config.schema").describe_got
  local ml = opts.max_lines
  if type(ml) == "table" then
    local map = {}
    for ft, n in pairs(ml) do
      local count = type(ft) == "string" and as_line_count(n) or nil
      if count then
        map[ft] = count
      else
        issues[#issues + 1] = ("option 'max_lines.%s' must be a number >= 0, got %s -- ignored"):format(
          tostring(ft),
          describe(n)
        )
      end
    end
    opts.max_lines = map
  elseif ml ~= nil then
    local count = as_line_count(ml)
    if not count then
      issues[#issues + 1] = ("option 'max_lines' must be a number >= 0 or a table of them, got %s -- using the default"):format(
        describe(ml)
      )
    end
    opts.max_lines = count and { default = count } or nil
  end
  local h = opts.headings
  if type(h) == "boolean" then
    opts.headings = { enable = h }
  elseif type(h) == "table" and type(h.max_level) == "number" then
    h.max_level = as_heading_level(h.max_level) or h.max_level
  end
  if type(opts.chips) == "table" and opts.chips.shape ~= nil then
    opts.chips.shape = presets.normalize(opts.chips.shape, "ui.context")
  end
  local p = opts.position
  if type(p) == "table" then
    -- `position` is replaced as a whole, so a rejected anchor would leave none:
    -- fall back to the default one here instead.
    if p.anchor ~= nil and ANCHORS[p.anchor] == nil then
      issues[#issues + 1] = ("option 'position.anchor' must be one of %s, got %s -- using \"top\""):format(
        table.concat(ANCHOR_NAMES, ", "),
        describe(p.anchor)
      )
      p.anchor = nil
    end
    p.anchor = p.anchor or "top"
    for _, k in ipairs({ "row", "col" }) do
      if type(p[k]) == "number" and p[k] == p[k] then
        p[k] = math.floor(p[k])
      end
    end
  end
  if opts.state_file == "" then
    opts.state_file = nil
  elseif type(opts.state_file) == "string" then
    opts.state_file = state.resolve(opts.state_file)
  end
  return opts
end

---@type Ui.Context.Config
local cfg

--- The config store. Two layers, `setup` below `commands`: what the host's
--- configuration says, and what `:UI sticky depth` / `lines` changed on top of
--- it. Every change recomputes from DEFAULTS, so an option a later `setup()`
--- leaves out is back at its default; `reset` drops the `commands` layer.
local store = require("ui.util.config").new("ui.context", DEFAULTS, {
  layers = { "setup", "commands" },
  merge = { max_lines = "entries", position = "replace" },
  schema = {
    max_lines = { "table", of = { "number", min = 0 } },
    trim = { "string", enum = { "outer", "inner" } },
    ["headings.max_level"] = { "number", min = 1, max = MAX_HEADING_LEVEL },
    ["headings.icons"] = { "table|false", of = "string" },
    style = { "string", enum = { "mimic", "chips" } },
    ["chips.layout"] = { "string", enum = { "row", "stack" } },
    ["chips.shape"] = { "string", enum = presets.PRESETS },
    position = {
      "table",
      fields = {
        anchor = { "string", enum = ANCHOR_NAMES },
        row = "number",
        col = "number",
      },
    },
  },
  optional = { state_file = "string" },
  normalize = normalize,
  resolve = function(c)
    local ml = c.max_lines
    if type(ml) == "table" then
      if next(ml) == nil then
        c.max_lines = DEFAULT_MAX_LINES
      elseif next(ml, next(ml)) == nil and ml.default ~= nil then
        c.max_lines = ml.default
      end
    end
  end,
  on_change = function(current)
    cfg = current
    scope_cache = {}
  end,
})
cfg = store.get()

--- Whether the last write to (or delete of) the state file failed, so a
--- confirmation does not claim a save that did not happen.
---@type boolean
local save_failed = false

--- The last `setup()` could not read the state file. What it holds is not in
--- `overrides` then, and has to be taken over before the file is written.
---@type boolean
local saved_unread = false

--- Per window: the float and what it currently shows.
---@type table<integer, { win: integer, buf: integer, key: string }>
local floats = {}

---@type Lib.Debounce.Handle|nil
local refresher = nil

-- ---------------------------------------------------------------- highlights

-- How far a chip's background is pulled from the window background towards
-- its role colour. 0 is invisible, 1 is the role colour itself. Same value
-- and formula as lsp.nvim's winbar chips, so the two read as one family.
---@type number
local CHIP_TINT = 0.2

---@internal
---@param name string
---@return { fg?: integer, bg?: integer, bold?: boolean, italic?: boolean }
local function resolve(name)
  local ok, hl = pcall(vim.api.nvim_get_hl, 0, { name = name, link = false })
  return ok and hl or {}
end

---@internal
---@param fg integer
---@param bg integer
---@param amount number
---@return integer
local function mix(fg, bg, amount)
  local out = 0
  for _, unit in ipairs({ 65536, 256, 1 }) do
    local f = math.floor(fg / unit) % 256
    local b = math.floor(bg / unit) % 256
    out = out * 256 + math.floor(b + (f - b) * amount + 0.5)
  end
  return out
end

---@internal
---The background a chip is tinted against: the overlay's own (`UiContext`),
---falling back the same way the overlay's own colours do. Both styles read
---as pinned buffer rows, so `Normal` (the buffer background) comes before
---`NormalFloat`, which many themes deliberately shade darker to set floats
---apart from the buffer -- exactly the mismatch the overlay must not have.
---@return integer
local function window_bg()
  for _, name in ipairs({ "UiContext", "Normal", "NormalFloat" }) do
    local bg = resolve(name).bg
    if bg then
      return bg
    end
  end
  return vim.o.background == "light" and 0xeff1f5 or 0x1f2335
end

---@internal
--- The three groups, as defaults a colorscheme or the host may override.
--- `hl.persist` re-applies them after every theme change; without lib.nvim
--- they are set once.
---@return table<string, table>
local function groups_spec()
  local spec = {
    -- Links to `Normal` rather than `NormalFloat`: many themes deliberately
    -- shade the latter darker to set floats apart from the buffer, but the
    -- overlay is meant to read as pinned buffer rows in both styles.
    UiContext = { link = "Normal", default = true },
    UiContextLineNr = { link = "LineNr", default = true },
    UiContextBottom = { underline = true, sp = "#555555", default = true },
    -- `style = "chips"`: the separator between chips, and the generic role
    -- for a non-heading (code) scope -- every node type gets the same one, a
    -- deliberately simple v1 rather than a per-kind palette.
    UiContextChipSep = { link = "Operator", default = true },
  }
  local bg = window_bg()
  local scope_fg = resolve("Title").fg or resolve("Function").fg or resolve("Normal").fg or 0xc0caf5
  spec.UiContextChipScope =
    { fg = scope_fg, bg = mix(scope_fg, bg, CHIP_TINT), bold = true, default = true }
  spec.UiContextChipScopeCap = { fg = mix(scope_fg, bg, CHIP_TINT), bg = bg, default = true }
  -- `shape = "classic"`: same text colour, no coloured background at all.
  spec.UiContextChipScopeClassic = { fg = scope_fg, bold = true, default = true }
  -- One text group and one row band per heading level. The text group links
  -- to the colorscheme's own heading group, so the palette carries over; the
  -- band is that group's background alone, drawn across the whole row (a
  -- colorscheme that gives headings no background gets no band).
  for level = 1, 6 do
    local src = "@markup.heading." .. level .. ".markdown"
    spec["UiContextH" .. level] = { link = src, default = true }
    local ok, hl = pcall(vim.api.nvim_get_hl, 0, { name = src, link = false })
    if ok and hl and hl.bg then
      spec["UiContextH" .. level .. "Row"] = { bg = hl.bg, default = true }
    end
    -- `style = "chips"` counterpart: same text colour, tinted into a chip
    -- background instead of a full-row band, so a heading's colour carries
    -- over into either drawing style.
    local heading_fg = ok and hl and hl.fg
    if heading_fg then
      spec["UiContextChipH" .. level] =
        { fg = heading_fg, bg = mix(heading_fg, bg, CHIP_TINT), default = true }
      spec["UiContextChipH" .. level .. "Cap"] =
        { fg = mix(heading_fg, bg, CHIP_TINT), bg = bg, default = true }
      -- `shape = "classic"`: fg-only counterpart, same idea as
      -- UiContextChipScopeClassic below -- UiContextH<level> above is a
      -- `link` to the colorscheme's own heading group and inherits that
      -- group's bg verbatim (see the hl.bg check just above), so it cannot
      -- be reused directly for "classic"'s no-background guarantee.
      spec["UiContextChipH" .. level .. "Classic"] =
        { fg = heading_fg, bold = true, default = true }
    end
  end
  return spec
end

---@type Lib.UI.HL.PersistHandle|nil
local hl_handle = nil

---@internal
local function ensure_groups()
  if hl_handle then
    return
  end
  local ok, hl = pcall(require, "lib.nvim.ui.hl")
  if ok and type(hl.persist) == "function" then
    hl_handle = hl.persist(groups_spec, { name = "ui_context" })
  else
    for group, opts in pairs(groups_spec()) do
      vim.api.nvim_set_hl(0, group, opts)
    end
  end
end

-- ---------------------------------------------------------------- scope detection

---@internal
---A `node_types` entry that is anchored at both ends (`^if_expression$`) names
---exactly one node type instead of a family of them. A `$` behind an odd run of
---`%` is a literal dollar sign, not the anchor.
---@param pat any
---@return boolean
local function is_exact_pattern(pat)
  if type(pat) ~= "string" or pat:sub(1, 1) ~= "^" or pat:sub(-1) ~= "$" then
    return false
  end
  local escapes = pat:sub(1, -2):match("%%*$")
  return #escapes % 2 == 0
end

---@internal
---Whether `typ` matches the Lua pattern `pat`. An entry that is not a valid
---pattern -- a typo in a user's list -- counts as no match and is reported
---once, rather than raising on every refresh (one per cursor move).
---@param typ string
---@param pat any
---@return boolean
local function matches(typ, pat)
  local ok, hit = pcall(string.find, typ, pat)
  if not ok then
    vim.notify_once(
      ("ui.context: ignoring node type pattern %s (%s)"):format(vim.inspect(pat), hit),
      vim.log.levels.WARN
    )
    return false
  end
  return hit ~= nil
end

---@internal
---The uncached answer of `is_scope_type`.
---@param typ string
---@return boolean
local function classify(typ)
  for _, pat in ipairs(cfg.node_types) do
    if is_exact_pattern(pat) and matches(typ, pat) then
      return true
    end
  end
  for _, pat in ipairs(cfg.exclude_node_types) do
    if matches(typ, pat) then
      return false
    end
  end
  for _, pat in ipairs(cfg.node_types) do
    if matches(typ, pat) then
      return true
    end
  end
  return false
end

---Whether a node of type `typ` counts as a scope: it matches `cfg.node_types`
---and is not vetoed by `cfg.exclude_node_types`. An exactly named type
---(`^if_expression$`) is not vetoed: the excludes are broad on purpose
---(`_expression$` keeps `call_expression`, `try_expression`'s `?` and struct
---literals out), and a name spelled out in full is the way to take one member
---of such a family back.
---
---The answer is remembered per type name -- a grammar has a few hundred at
---most, and the ancestor walk asks for a dozen on every refresh -- until
---`setup` changes either list.
---@param typ string
---@return boolean
function M.is_scope_type(typ)
  if type(typ) ~= "string" then
    return false
  end
  local hit = scope_cache[typ]
  if hit == nil then
    hit = classify(typ)
    scope_cache[typ] = hit
  end
  return hit
end

---@internal
---@param buf integer
---@return vim.treesitter.LanguageTree|nil
local function parser_for(buf)
  local ok, parser = pcall(vim.treesitter.get_parser, buf)
  if ok and parser then
    return parser
  end
  return nil
end

---@class Ui.Context.Entry
---@field row integer   0-based source row of the context line
---@field type string   node type that made it a scope

---@internal
---Whether the source line at `row` is nothing but an opening bracket. A body
---node (`switch_body`, `class_body`, `function_body`, ...) starts at its `{`;
---with the brace on a line of its own (Allman style) that line would be pinned
---as a context row saying nothing. The scope it belongs to starts on the line
---above and is pinned by the node that owns it, so the lone bracket is skipped.
---@param buf integer
---@param row integer  0-based
---@return boolean
local function opens_alone(buf, row)
  local text = vim.api.nvim_buf_get_lines(buf, row, row + 1, false)[1] or ""
  return text:match("^%s*[{(%[]%s*$") ~= nil
end

---The context of `top_row` (0-based): every enclosing scope that starts
---above it, outermost first, before `max_lines` trimming. `nil` when the
---buffer has no parser.
---@param buf integer
---@param top_row integer
---@return Ui.Context.Entry[]|nil
function M.contexts(buf, top_row)
  local parser = parser_for(buf)
  if not parser then
    return nil
  end
  local line_count = vim.api.nvim_buf_line_count(buf)
  if top_row <= 0 or top_row >= line_count then
    return {}
  end
  -- The tree above the top line is what the walk reads; parsing is
  -- incremental, so this is cheap on every scroll but the first.
  pcall(parser.parse, parser, { 0, 0, top_row + 1, 0 })

  local line = vim.api.nvim_buf_get_lines(buf, top_row, top_row + 1, false)[1] or ""
  local col = math.max((line:find("%S") or 1) - 1, 0)
  local ok, node = pcall(vim.treesitter.get_node, {
    bufnr = buf,
    pos = { top_row, col },
    ignore_injections = true,
  })
  if not ok or not node then
    return {}
  end

  ---@type Ui.Context.Entry[]
  local out = {}
  local seen_rows = {}
  while node do
    local srow = node:start()
    if
      srow < top_row
      and not seen_rows[srow]
      and M.is_scope_type(node:type())
      and not opens_alone(buf, srow)
    then
      seen_rows[srow] = true
      table.insert(out, 1, { row = srow, type = node:type() })
    end
    node = node:parent()
  end
  return out
end

---@internal
---The Tree-sitter language `buf`'s filetype resolves to, when it differs from
---the filetype itself: `markdown.mdx` -> `markdown` in stock Neovim, and whatever
---was registered with `vim.treesitter.language.register` -- nvim-treesitter
---registers `jsonc` -> `json` and `sh` -> `bash`, a host can add `rmd` ->
---`markdown`.
---@param buf integer
---@return string|nil lang
local function parser_language(buf)
  local ft = vim.bo[buf].filetype
  if ft == "" then
    return nil
  end
  local lang = vim.treesitter.language.get_lang(ft)
  if lang == nil or lang == ft then
    return nil
  end
  return lang
end

---@internal
---Whether `buf` holds Markdown: the filetype is `markdown`, or it parses as
---Markdown. The second case is what `markdown.mdx`, `markdown.pandoc` and
---`markdown.gfm` are, and `rmd`/`quarto` once the host has registered them for
---the `markdown` parser -- there the heading chain is a `section` chain too, so
---the level cap and the heading drawing apply to it as well.
---@param buf integer
---@return boolean
local function is_markdown(buf)
  return vim.bo[buf].filetype == "markdown" or parser_language(buf) == "markdown"
end

---@internal
---The `max_lines` that applies to `buf`: the number itself, or -- for the
---per-filetype table -- the entry named after the buffer's filetype, else the one
---named after its parser language, else `default`, else the shipped 3.
---@param buf integer
---@return integer|nil
local function max_lines_for(buf)
  local max = cfg.max_lines
  if type(max) ~= "table" then
    return max
  end
  ---@type integer|nil
  local by_ft = max[vim.bo[buf].filetype]
  if by_ft == nil then
    -- Only when the filetype has no entry of its own: `get_lang` is not free.
    local lang = parser_language(buf)
    by_ft = lang and max[lang] or nil
  end
  if by_ft ~= nil then
    return by_ft
  end
  if max.default ~= nil then
    return max.default
  end
  return DEFAULT_MAX_LINES
end

---@internal
---The ATX heading on `line`: up to three spaces of indent, then 1..6 `#` and
---a blank or the end of the line, as CommonMark has it. Both the level cap and
---the drawing read a heading through this, so they cannot disagree on what one
---is.
---@param line string
---@return integer|nil level
---@return integer|nil indent  columns before the first `#`
local function atx_heading(line)
  local indent, marker = line:match("^( ? ? ?)(#+)[ \t]")
  if not marker then
    indent, marker = line:match("^( ? ? ?)(#+)$")
  end
  if marker and #marker <= MAX_HEADING_LEVEL then
    return #marker, #indent
  end
  return nil, nil
end

---@internal
---Heading level of the Markdown section that starts on `row`: an ATX heading
---(`atx_heading`), or a Setext underline on the next row (`===` is 1, `---`
---is 2). nil when neither is there.
---@param buf integer
---@param row integer  0-based
---@return integer|nil
local function section_level(buf, row)
  local lines = vim.api.nvim_buf_get_lines(buf, row, row + 2, false)
  local level = atx_heading(lines[1] or "")
  if level then
    return level
  end
  local underline = lines[2] or ""
  if underline:match("^=+%s*$") then
    return 1
  end
  if underline:match("^%-+%s*$") then
    return 2
  end
  return nil
end

---@internal
---Drop the Markdown sections deeper than `headings.max_level`. Other
---filetypes, and a level of 6, pass through untouched. A section whose level
---cannot be read is kept: better one line too many than a hole in the chain.
---@param buf integer
---@param entries Ui.Context.Entry[]
---@return Ui.Context.Entry[]
local function within_max_level(buf, entries)
  local max = cfg.headings.max_level
  if max >= MAX_HEADING_LEVEL or not is_markdown(buf) then
    return entries
  end
  local out = {}
  for _, e in ipairs(entries) do
    local level = e.type == "section" and section_level(buf, e.row) or nil
    if not level or level <= max then
      out[#out + 1] = e
    end
  end
  return out
end

---@internal
---Apply `max_lines`/`trim` to a context list.
---@param buf integer
---@param entries Ui.Context.Entry[]
---@return Ui.Context.Entry[]
local function trimmed(buf, entries)
  local max = max_lines_for(buf)
  if type(max) ~= "number" or max <= 0 or #entries <= max then
    return entries
  end
  local out = {}
  if cfg.trim == "inner" then
    for i = 1, max do
      out[i] = entries[i]
    end
  else
    for i = #entries - max + 1, #entries do
      out[#out + 1] = entries[i]
    end
  end
  return out
end

-- ---------------------------------------------------------------- windows

---@internal
---@param win integer
---@return boolean
local function eligible(win)
  if not vim.api.nvim_win_is_valid(win) then
    return false
  end
  local wcfg = vim.api.nvim_win_get_config(win)
  if wcfg.relative and wcfg.relative ~= "" then
    return false
  end
  if vim.api.nvim_win_get_height(win) < cfg.min_window_height then
    return false
  end
  local buf = vim.api.nvim_win_get_buf(win)
  if vim.bo[buf].buftype ~= "" then
    return false
  end
  local ft = vim.bo[buf].filetype
  for _, skip in ipairs(cfg.exclude_filetypes) do
    if ft == skip then
      return false
    end
  end
  return true
end

---@internal
---Close and forget the float of `win`.
---@param win integer
local function close_float(win)
  local f = floats[win]
  if not f then
    return
  end
  floats[win] = nil
  if vim.api.nvim_win_is_valid(f.win) then
    pcall(vim.api.nvim_win_close, f.win, true)
  end
  if vim.api.nvim_buf_is_valid(f.buf) then
    pcall(vim.api.nvim_buf_delete, f.buf, { force = true })
  end
end

---@internal
---The gutter prefix for one context line: the source line number padded to
---the window's own text offset, or that many spaces.
---@param win integer
---@param row integer  0-based
---@param textoff integer
---@return string
local function gutter(win, row, textoff)
  if textoff <= 0 then
    return ""
  end
  if cfg.line_numbers and vim.wo[win].number then
    local width = math.max(textoff - 1, 1)
    return ("%" .. width .. "d "):format(row + 1)
  end
  return string.rep(" ", textoff)
end

---@internal
---Heading level of a Markdown context line, or nil when it is not an ATX
---heading (a Setext one has no marker to overlay) or headings are off.
---@param buf integer
---@param text string
---@return integer|nil level
---@return integer|nil indent  columns before the first `#`
local function heading_level(buf, text)
  if not cfg.headings.enable or not is_markdown(buf) then
    return nil, nil
  end
  return atx_heading(text)
end

---@internal
---Style one heading row: level colours on the text, a full-width band, and the
---level icon over the `#` marker.
---@param cbuf integer
---@param row integer   0-based row in the overlay buffer
---@param level integer
---@param from integer  byte column where the source text starts (after the gutter)
---@param indent integer  columns between `from` and the first `#`
---@param line_len integer
local function style_heading(cbuf, row, level, from, indent, line_len)
  local group = "UiContextH" .. level
  pcall(vim.api.nvim_buf_set_extmark, cbuf, NS, row, from, {
    end_col = line_len,
    hl_group = group,
    priority = 300,
  })
  -- Below the bottom rule's priority (50), so the two combine instead of the
  -- band replacing the underline on the last row.
  pcall(vim.api.nvim_buf_set_extmark, cbuf, NS, row, 0, {
    line_hl_group = group .. "Row",
    priority = 40,
  })
  local icons = cfg.headings.icons
  if icons and icons[level] then
    -- Exactly `level` cells, the width of the marker it covers: the icon and
    -- padding, so the text keeps its source columns.
    pcall(vim.api.nvim_buf_set_extmark, cbuf, NS, row, from + indent, {
      virt_text = { { icons[level] .. string.rep(" ", level - 1), group } },
      virt_text_pos = "overlay",
      priority = 310,
    })
  end
end

---@internal
---`s` clipped to at most `max_width` *display cells* (not characters):
---`vim.fn.strcharpart`'s length argument counts characters, so a run of
---double-width cells (CJK, most emoji) would let through fewer or more
---cells than `max_width` and desync the float's content from its
---configured `width`. `vim.fn.strwidth`, not `strdisplaywidth`: the latter
---measures a string as Neovim would lay it out on the *actual screen*
---starting at column 0, which past `'columns'` folds in wrap-continuation
---padding -- a 90-cell breadcrumb on an 80-column terminal came back wider
---than the sum of its own characters, breaking exactly this truncation.
---`strwidth` has no such column dependency, additive per character, which is
---what a single unwrapped float row actually needs. One query per character
---is fine here -- these are single breadcrumb/heading lines, not
---buffer-sized text.
---@param s string
---@param max_width integer
---@return string
local function trunc_to_width(s, max_width)
  if vim.fn.strwidth(s) <= max_width then
    return s
  end
  local out, w = {}, 0
  for i = 0, vim.fn.strchars(s) - 1 do
    local ch = vim.fn.strcharpart(s, i, 1)
    local cw = vim.fn.strwidth(ch)
    if w + cw > max_width then
      break
    end
    out[#out + 1] = ch
    w = w + cw
  end
  return table.concat(out)
end

---@internal
---0-based row where the overlay's top-left corner sits, given how many rows
---it is about to draw. `cfg.position.row` overrides the anchor's vertical
---part when set.
---@param win integer
---@param num_lines integer
---@return integer
local function resolve_row(win, num_lines)
  if type(cfg.position.row) == "number" then
    return math.max(math.floor(cfg.position.row), 0)
  end
  local anchor = ANCHORS[cfg.position.anchor] or ANCHORS.top
  if anchor.v == "bottom" then
    return math.max(vim.api.nvim_win_get_height(win) - num_lines, 0)
  end
  return 0
end

---@internal
---0-based column and width for the overlay. `natural_width` is the
---content's own display width (already window-capped by the caller for a
---`"full"` anchor, since those ignore it); `cfg.position.col` overrides the
---anchor's horizontal part when set.
---@param win integer
---@param natural_width integer
---@return integer col, integer width
local function resolve_col_width(win, natural_width)
  local win_width = vim.api.nvim_win_get_width(win)
  local anchor = ANCHORS[cfg.position.anchor] or ANCHORS.top
  local width = anchor.h ~= "full" and math.min(natural_width, win_width) or win_width
  local col
  if type(cfg.position.col) == "number" then
    col = math.min(math.max(math.floor(cfg.position.col), 0), win_width - 1)
    -- An explicit col is a placement inside the window, not a promise to
    -- keep a "full" anchor's width: without this, `{ anchor = "top", col =
    -- 5 }` kept width = win_width and spilled `col` columns past the
    -- window's right edge instead of shrinking to fit there.
    width = math.max(math.min(width, win_width - col), 1)
  elseif anchor.h == "right" then
    col = math.max(win_width - width, 0)
  elseif anchor.h == "center" then
    col = math.max(math.floor((win_width - width) / 2), 0)
  else
    col = 0
  end
  return col, width
end

---@internal
---Reuse `f`'s scratch buffer if it is still valid, else create one.
---@param f { buf: integer }|nil
---@return integer cbuf
local function scratch_buf(f)
  if f and vim.api.nvim_buf_is_valid(f.buf) then
    return f.buf
  end
  local cbuf = vim.api.nvim_create_buf(false, true)
  vim.bo[cbuf].buftype = "nofile"
  vim.bo[cbuf].bufhidden = "wipe"
  vim.bo[cbuf].swapfile = false
  return cbuf
end

---@internal
---`s` with every tab replaced by the spaces up to the next multiple of `ts`,
---counted in display cells from the start of `s` (where the source window's
---text area starts too).
---
---Linear: it walks the tab-free runs between tabs (`string.find`, one
---`strwidth` per run), not character by character -- the old
---`strcharpart(s, i, 1)` per character rescanned and copied the whole line
---each time, ~0.5 s per refresh for a 10 kB scope head with tabs and ~14 s
---at 50 kB, after every edit (changedtick is in the cache key). It stops
---once `max_cells` cells are out: the overlay is cut to the window width
---anyway, so the rest of a huge line is never shown.
---@param s string
---@param ts integer
---@param max_cells? integer
---@return string
local function expand_tabs(s, ts, max_cells)
  if not s:find("\t", 1, true) then
    return s
  end
  ts = (type(ts) == "number" and ts > 0) and ts or 8
  max_cells = max_cells or math.huge
  local out, col, pos = {}, 0, 1
  while pos <= #s and col < max_cells do
    local tab = s:find("\t", pos, true)
    local run = s:sub(pos, (tab or (#s + 1)) - 1)
    if run ~= "" then
      out[#out + 1] = run
      col = col + vim.fn.strwidth(run)
    end
    if not tab then
      break
    end
    local n = ts - (col % ts)
    out[#out + 1] = string.rep(" ", n)
    col = col + n
    pos = tab + 1
  end
  return table.concat(out)
end

---@internal
---Open `win`'s overlay float at `wconfig`, or move an existing one there.
---@param f { win: integer }|nil
---@param cbuf integer
---@param wconfig table
---@return integer fwin
local function place_float(f, cbuf, wconfig)
  if f and vim.api.nvim_win_is_valid(f.win) then
    -- `noautocmd` is `nvim_open_win()`-only: `nvim_win_set_config()` rejects
    -- it outright ("'noautocmd' cannot be used with existing windows"), and
    -- a bare `pcall` around that error left every reconfigure of an
    -- existing float silently failing -- the window stuck at its first-ever
    -- row/col/width for as long as it kept getting reused, with only the
    -- buffer's *text* still updating underneath it (a wider chip line, or a
    -- taller mimic box, than the frame it was never resized to fit).
    local reconfig = vim.tbl_extend("force", {}, wconfig)
    reconfig.noautocmd = nil
    local ok, err = pcall(vim.api.nvim_win_set_config, f.win, reconfig)
    if not ok then
      vim.notify_once(
        "ui.context: could not resize the overlay (" .. tostring(err) .. ")",
        vim.log.levels.WARN
      )
    end
    return f.win
  end
  local fwin = vim.api.nvim_open_win(cbuf, false, wconfig)
  vim.wo[fwin].winhighlight = "Normal:UiContext,NormalFloat:UiContext,NormalNC:UiContext"
  vim.wo[fwin].wrap = false
  vim.wo[fwin].number = false
  vim.wo[fwin].relativenumber = false
  vim.wo[fwin].signcolumn = "no"
  vim.wo[fwin].foldenable = false
  return fwin
end

---@internal
---Draw (or redraw) the full-width overlay of `win` for `entries`: the
---`style = "mimic"` look, source text and gutter reproduced verbatim.
---@param win integer
---@param buf integer
---@param entries Ui.Context.Entry[]
local function draw_mimic(win, buf, entries)
  -- The row list alone is not enough: editing the enclosing declaration in
  -- place (e.g. renaming a function) does not change which row it starts
  -- on, so a key built only from row numbers would keep the old text
  -- cached. The buffer's changedtick makes any edit anywhere in it
  -- invalidate the cache -- broader than strictly necessary, but draw()
  -- is cheap and refresh() upstream is already debounced. Height is in the
  -- key too: a `"bottom"` anchor's row depends on it, not just on width.
  -- So are the gutter width and `'number'`: `:set number`/`signcolumn`, or
  -- the number column growing at line 10000, change every row drawn. And
  -- `'tabstop'`: `:set ts=2` changes no text, but every expanded tab.
  local info = vim.fn.getwininfo(win)[1]
  local textoff = info and info.textoff or 0
  local key = buf
    .. "@"
    .. vim.api.nvim_buf_get_changedtick(buf)
    .. "|"
    .. table.concat(
      vim.tbl_map(function(e)
        return tostring(e.row)
      end, entries),
      ","
    )
    .. "|"
    .. vim.api.nvim_win_get_width(win)
    .. "x"
    .. vim.api.nvim_win_get_height(win)
    .. "|"
    .. textoff
    .. (vim.wo[win].number and "n" or "")
    .. "|ts"
    .. vim.bo[buf].tabstop
  local f = floats[win]
  if f and f.key == key and vim.api.nvim_win_is_valid(f.win) then
    return
  end

  -- Built at natural length first (not yet clipped to any window/box
  -- width): a compact anchor needs to know how wide the content actually
  -- is before it can size the box around it.
  local raw, gutters, levels, indents = {}, {}, {}, {}
  for i, e in ipairs(entries) do
    local text = vim.api.nvim_buf_get_lines(buf, e.row, e.row + 1, false)[1] or ""
    -- `strings.rtrim`, not `gsub("%s+$", "")`: that retries a whitespace run
    -- from every byte inside it, and this is someone else's source line.
    text = strings.rtrim(text)
    levels[i], indents[i] = heading_level(buf, text)
    -- The overlay buffer has its own 'tabstop' (8): a tab kept as it is would
    -- shift the pinned line against the source below it, and `strwidth`
    -- counts it as one cell. Spaces at the source's tab stops instead.
    -- Cut a little past any window width: `trunc_to_width` below still sees
    -- the line overflow and marks it.
    text = expand_tabs(text, vim.bo[buf].tabstop, vim.o.columns + vim.bo[buf].tabstop + 1)
    local g = gutter(win, e.row, textoff)
    gutters[i] = #g
    raw[i] = g .. text
  end
  local natural_width = 0
  for _, l in ipairs(raw) do
    natural_width = math.max(natural_width, vim.fn.strwidth(l))
  end
  local col, width = resolve_col_width(win, natural_width)

  local lines = {}
  for i, full in ipairs(raw) do
    lines[i] = trunc_to_width(full, width)
  end

  local cbuf = scratch_buf(f)
  vim.bo[cbuf].modifiable = true
  vim.api.nvim_buf_set_lines(cbuf, 0, -1, false, lines)
  vim.bo[cbuf].modifiable = false

  -- Same parser as the source, so keywords keep their colours. Started on
  -- a buffer that holds header lines only, which every grammar parses
  -- well enough to colour; a failure here just leaves the text plain.
  local parser = parser_for(buf)
  if parser then
    pcall(vim.treesitter.start, cbuf, parser:lang())
  end
  vim.api.nvim_buf_clear_namespace(cbuf, NS, 0, -1)
  for i = 1, #lines do
    if gutters[i] > 0 then
      pcall(vim.api.nvim_buf_set_extmark, cbuf, NS, i - 1, 0, {
        end_col = math.min(gutters[i], #lines[i]),
        hl_group = "UiContextLineNr",
        priority = 200,
      })
    end
  end
  for i = 1, #lines do
    if levels[i] then
      style_heading(cbuf, i - 1, levels[i], gutters[i], indents[i], #lines[i])
    end
  end
  pcall(vim.api.nvim_buf_set_extmark, cbuf, NS, #lines - 1, 0, {
    line_hl_group = "UiContextBottom",
    priority = 50,
  })

  local wconfig = {
    relative = "win",
    win = win,
    row = resolve_row(win, #lines),
    col = col,
    width = width,
    height = #lines,
    style = "minimal",
    focusable = false,
    zindex = cfg.zindex,
    noautocmd = true,
  }
  local fwin = place_float(f, cbuf, wconfig)
  floats[win] = { win = fwin, buf = cbuf, key = key }
end

-- Explicit codepoints, not literal glyphs -- same reason as the heading
-- icons above: a private-use-area glyph written into a source file is one
-- editor/encoding pass away from silently becoming nothing. Same two
-- codepoints as lsp.nvim's winbar chips, so the two read as one family when
-- both are on screen.
local CHIP_LEFT_CAP = vim.fn.nr2char(0xE0B6)
local CHIP_RIGHT_CAP = vim.fn.nr2char(0xE0B4)
local CHIP_SEP = " " .. vim.fn.nr2char(0x203A) .. " "

---@internal
---Chip label for one context entry: a Markdown heading without its `#`
---marker and indent, or the trimmed source line otherwise.
---@param buf integer
---@param e Ui.Context.Entry
---@return string text, integer|nil level
local function chip_entry(buf, e)
  local text = vim.api.nvim_buf_get_lines(buf, e.row, e.row + 1, false)[1] or ""
  text = strings.trim(text)
  local level = heading_level(buf, text)
  if level then
    text = text:gsub("^#+%s*", "")
  end
  return text, level
end

---@internal
---One chip for a single entry: `shape = "rounded_chip"` gets lsp.nvim's
---cap-body-cap look, `"chip"` is just the body, no caps, `"classic"` drops
---the coloured background too (plain heading/scope-coloured text) --
---adapted to a real buffer line (byte-range highlight marks instead of
---`%#Group#` statusline tags).
---@param buf integer
---@param e Ui.Context.Entry
---@param squared_left boolean  -- rounded_chip only: the left cap is squared off instead of rounded, for a chip that sits at the box's own left edge
---@param squared_right boolean  -- rounded_chip only: same, for the box's own right edge
---@param shape Ui.Kit.Preset
---@return string text
---@return { [1]: integer, [2]: integer, [3]: string }[] marks  -- byte ranges, 0-based, end exclusive, relative to this chip alone
local function chip_segment(buf, e, squared_left, squared_right, shape)
  local parts, marks = {}, {}
  local pos = 0
  local function push(s, hl)
    parts[#parts + 1] = s
    if hl then
      marks[#marks + 1] = { pos, pos + #s, hl }
    end
    pos = pos + #s
  end

  local text, level = chip_entry(buf, e)
  local body = level and ("UiContextChipH" .. level) or "UiContextChipScope"

  if shape == "classic" then
    -- No coloured box at all: UiContextH<level> (the plain heading group
    -- `body` above descends from) is a `link` to the colorscheme's own
    -- heading group and inherits THAT group's bg verbatim, so it cannot
    -- stand in for "classic" here -- UiContextChipH<level>Classic is the
    -- fg-only extract groups_spec() builds specifically for this, same idea
    -- as UiContextChipScopeClassic for a non-heading entry.
    local classic = level and ("UiContextChipH" .. level .. "Classic")
      or "UiContextChipScopeClassic"
    push(text, classic)
  elseif shape == "chip" then
    push(" " .. text .. " ", body)
  else
    local cap = level and ("UiContextChipH" .. level .. "Cap") or "UiContextChipScopeCap"
    if squared_left then
      push(" ", body)
    else
      push(CHIP_LEFT_CAP, cap)
    end
    push(" " .. text .. " ", body)
    if squared_right then
      push(" ", body)
    else
      push(CHIP_RIGHT_CAP, cap)
    end
  end
  return table.concat(parts), marks
end

---@internal
---One breadcrumb line: every entry's chip, joined by the separator.
---@param buf integer
---@param entries Ui.Context.Entry[]
---@param squared_left boolean  -- passed to the first entry's chip_segment only
---@param squared_right boolean  -- passed to the last entry's chip_segment only
---@param shape Ui.Kit.Preset
---@return string text
---@return { [1]: integer, [2]: integer, [3]: string }[] marks
local function chip_row(buf, entries, squared_left, squared_right, shape)
  local parts, marks = {}, {}
  local pos = 0
  for i, e in ipairs(entries) do
    if i > 1 then
      marks[#marks + 1] = { pos, pos + #CHIP_SEP, "UiContextChipSep" }
      parts[#parts + 1] = CHIP_SEP
      pos = pos + #CHIP_SEP
    end
    local seg, seg_marks =
      chip_segment(buf, e, i == 1 and squared_left, i == #entries and squared_right, shape)
    for _, m in ipairs(seg_marks) do
      marks[#marks + 1] = { pos + m[1], pos + m[2], m[3] }
    end
    parts[#parts + 1] = seg
    pos = pos + #seg
  end
  return table.concat(parts), marks
end

---@internal
---Draw (or redraw) the `style = "chips"` overlay of `win`:
---`chips.layout = "row"` (default) is one breadcrumb line; `"stack"` is one
---chip per line, each sized/truncated on its own so a long entry can never
---force a shorter one to share its overflow.
---@param win integer
---@param buf integer
---@param entries Ui.Context.Entry[]
local function draw_chips(win, buf, entries)
  local key = buf
    .. "@"
    .. vim.api.nvim_buf_get_changedtick(buf)
    .. "|chips|"
    .. cfg.chips.layout
    .. "|"
    .. cfg.chips.shape
    .. "|"
    .. table.concat(
      vim.tbl_map(function(e)
        return tostring(e.row)
      end, entries),
      ","
    )
    .. "|"
    .. vim.api.nvim_win_get_width(win)
    .. "x"
    .. vim.api.nvim_win_get_height(win)
  local f = floats[win]
  if f and f.key == key and vim.api.nvim_win_is_valid(f.win) then
    return
  end

  local anchor = ANCHORS[cfg.position.anchor] or ANCHORS.top
  local squared_left = anchor.h == "full" or anchor.h == "left"
  local squared_right = anchor.h == "full" or anchor.h == "right"
  local shape = cfg.chips.shape

  -- One row per entry ("stack"), or every entry joined into the one row
  -- "row" has always drawn -- either way, `raw_lines`/`raw_marks` end up
  -- the same shape draw_mimic already works with (one entry per Lua table
  -- slot), so everything from here on is layout-agnostic.
  local raw_lines, raw_marks = {}, {}
  if cfg.chips.layout == "stack" then
    for i, e in ipairs(entries) do
      raw_lines[i], raw_marks[i] = chip_segment(buf, e, squared_left, squared_right, shape)
    end
  else
    raw_lines[1], raw_marks[1] = chip_row(buf, entries, squared_left, squared_right, shape)
  end

  local natural_width = 0
  for _, l in ipairs(raw_lines) do
    natural_width = math.max(natural_width, vim.fn.strwidth(l))
  end
  local col, width = resolve_col_width(win, natural_width)

  -- `layout = "stack"` gives every entry its own line, each sized to its
  -- own content -- so a box anchored on the right/center would otherwise
  -- leave shorter entries hugging the box's left edge instead of lining up
  -- under the widest one. Pad the short side with spaces (and shift that
  -- line's marks along with it) so every line fills `width` on the anchor's
  -- pinned side. `"row"` never gets this: it draws exactly one line, so
  -- there is nothing else in the box for it to align under, and computing
  -- `pad` for it isn't just wasted work -- `trunc_to_width` can legitimately
  -- return a string one column short of `width` when the forced cut lands
  -- right after a double-width character, which would otherwise read as an
  -- unintended 1-column shift instead of a deliberate right-align.
  local align = cfg.chips.layout == "stack" and (anchor.h == "right" or anchor.h == "center")
  local lines, byte_lens = {}, {}
  for i, l in ipairs(raw_lines) do
    local line = vim.fn.strwidth(l) > width and trunc_to_width(l, width) or l
    if align then
      local pad = width - vim.fn.strwidth(line)
      if pad > 0 then
        local lead = anchor.h == "right" and pad or math.floor(pad / 2)
        if lead > 0 then
          local prefix = string.rep(" ", lead)
          line = prefix .. line
          for _, m in ipairs(raw_marks[i]) do
            m[1] = m[1] + lead
            m[2] = m[2] + lead
          end
        end
      end
    end
    lines[i] = line
    byte_lens[i] = #lines[i]
  end

  local cbuf = scratch_buf(f)
  vim.bo[cbuf].modifiable = true
  vim.api.nvim_buf_set_lines(cbuf, 0, -1, false, lines)
  vim.bo[cbuf].modifiable = false

  vim.api.nvim_buf_clear_namespace(cbuf, NS, 0, -1)
  for i, marks in ipairs(raw_marks) do
    local byte_len = byte_lens[i]
    for _, m in ipairs(marks) do
      local start_col, end_col, hl = m[1], m[2], m[3]
      if start_col < byte_len then
        pcall(vim.api.nvim_buf_set_extmark, cbuf, NS, i - 1, start_col, {
          end_col = math.min(end_col, byte_len),
          hl_group = hl,
          priority = 300,
        })
      end
    end
  end

  local wconfig = {
    relative = "win",
    win = win,
    row = resolve_row(win, #lines),
    col = col,
    width = math.max(width, 1),
    height = #lines,
    style = "minimal",
    focusable = false,
    zindex = cfg.zindex,
    noautocmd = true,
  }
  local fwin = place_float(f, cbuf, wconfig)
  floats[win] = { win = fwin, buf = cbuf, key = key }
end

---@internal
---Draw (or redraw) the overlay of `win` for `entries`: dispatches on
---`cfg.style`.
---@param win integer
---@param buf integer
---@param entries Ui.Context.Entry[]
local function draw(win, buf, entries)
  if cfg.style == "chips" then
    draw_chips(win, buf, entries)
  else
    draw_mimic(win, buf, entries)
  end
end

---Recompute and redraw the context of one window (default: the current).
---@param win integer|nil
---@return integer shown  Number of context lines on screen for that window.
function M.refresh(win)
  win = win or vim.api.nvim_get_current_win()
  if not enabled or not eligible(win) then
    close_float(win)
    return 0
  end
  local buf = vim.api.nvim_win_get_buf(win)
  local top = vim.api.nvim_win_call(win, function()
    return vim.fn.line("w0")
  end) - 1
  local entries = M.contexts(buf, top)
  if entries then
    entries = within_max_level(buf, entries)
  end
  if not entries or #entries == 0 then
    close_float(win)
    return 0
  end
  entries = trimmed(buf, entries)

  -- Never over the cursor: in the window that has focus, the cell(s) the
  -- overlay would cover must not be where the cursor is. `style = "chips"`
  -- with the default `layout = "row"` always draws one row regardless of
  -- `#entries`; `"stack"` draws one row per entry, same as `"mimic"`. A
  -- non-"top" anchor may not start at row 0, so the covered row is resolved
  -- the same way the draw itself will place it.
  if win == vim.api.nvim_get_current_win() then
    local shown_rows = (cfg.style == "chips" and cfg.chips.layout == "row") and 1 or #entries
    local overlay_row = resolve_row(win, shown_rows)
    local screen_row = vim.api.nvim_win_call(win, function()
      return vim.fn.winline()
    end) - 1
    local row_hit = screen_row >= overlay_row and screen_row < overlay_row + shown_rows

    -- A "full" anchor spans every column, so the row alone decides it, same
    -- as before there was a column to speak of. A compact anchor only
    -- covers its own box, so a cursor elsewhere on that row must not close
    -- it -- checked against the float's own geometry, which is
    -- authoritative. The float is drawn first to have that geometry:
    -- deciding "hit" without one used to hide the overlay for good whenever
    -- the cursor sat on the top row -- `zt`, a search jump, `k` at the window
    -- edge -- because a closed overlay never gets a geometry to be judged by.
    local anchor = ANCHORS[cfg.position.anchor] or ANCHORS.top
    local col_hit = true
    if row_hit and anchor.h ~= "full" then
      -- Always (re)drawn first: a no-op when nothing changed (the draw is
      -- keyed), and it means the geometry judged below is this entry list's
      -- own, not that of the previous scroll position.
      draw(win, buf, entries)
      local f = floats[win]
      if f and vim.api.nvim_win_is_valid(f.win) then
        local wcfg = vim.api.nvim_win_get_config(f.win)
        local screen_col = vim.api.nvim_win_call(win, function()
          return vim.fn.wincol()
        end) - 1
        col_hit = screen_col >= wcfg.col and screen_col < wcfg.col + wcfg.width
      end
    end

    if row_hit and col_hit then
      close_float(win)
      return 0
    end
  end

  draw(win, buf, entries)
  return #entries
end

---Refresh every window of the current tabpage.
function M.refresh_all()
  local live = {}
  for _, win in ipairs(vim.api.nvim_tabpage_list_wins(0)) do
    live[win] = true
    M.refresh(win)
  end
  for win in pairs(floats) do
    if not live[win] or not vim.api.nvim_win_is_valid(win) then
      close_float(win)
    end
  end
end

---@internal
local function schedule_refresh()
  if not enabled then
    return
  end
  if refresher then
    refresher.call()
  else
    M.refresh_all()
  end
end

---@internal
local function build_refresher()
  if type(cfg.debounce_ms) ~= "number" or cfg.debounce_ms <= 0 then
    refresher = nil
    return
  end
  local ok, debounce = pcall(require, "lib.nvim.debounce")
  if ok then
    refresher = debounce.new(function()
      vim.schedule(M.refresh_all)
    end, cfg.debounce_ms)
  else
    refresher = nil
  end
end

---Close every overlay.
function M.close_all()
  for win in pairs(floats) do
    close_float(win)
  end
end

---The overlay window of `win`, or nil when it shows none.
---@param win integer|nil
---@return integer|nil fwin
---@return integer|nil fbuf
function M.float(win)
  win = win or vim.api.nvim_get_current_win()
  local f = floats[win]
  if f and vim.api.nvim_win_is_valid(f.win) then
    return f.win, f.buf
  end
  return nil, nil
end

---Jump to the `n`-th enclosing context above the top of the window
---(1 = innermost). Works whether or not the overlay is drawn.
---@param n integer|nil
---@return boolean moved
function M.go_to_context(n)
  n = n or 1
  local win = vim.api.nvim_get_current_win()
  local buf = vim.api.nvim_win_get_buf(win)
  local top = vim.fn.line("w0") - 1
  local entries = M.contexts(buf, top) or {}
  if #entries == 0 then
    return false
  end
  local idx = math.max(#entries - n + 1, 1)
  local e = entries[idx]
  vim.api.nvim_win_set_cursor(win, { e.row + 1, 0 })
  vim.cmd("normal! ^")
  return true
end

-- ---------------------------------------------------------------- lifecycle

---@internal
---Hand `overrides` to the store as the `commands` layer (nil when empty).
---@return nil
local function push_overrides()
  if next(overrides) == nil then
    store.layer("commands", nil)
    return
  end
  store.layer("commands", {
    headings = overrides.max_level and { max_level = overrides.max_level } or nil,
    max_lines = overrides.lines,
  })
end

---@internal
---Read the state file `setup()` could not read again, and put what it holds
---below what was set since. Without this the next save would drop it.
---@param path string
---@return string|nil err  it still cannot be read, so it must not be written
local function take_over_saved(path)
  local saved, err = state.read(path)
  if err then
    return ("%s cannot be read and is left as it is: %s"):format(path, err)
  end
  saved_unread = false
  if saved then
    overrides.max_level = overrides.max_level or saved.max_level
    if saved.lines then
      overrides.lines = vim.tbl_extend("keep", overrides.lines or {}, saved.lines)
    end
    push_overrides()
  end
  return nil
end

---@internal
---Write `overrides` to the state file, or delete the file once nothing is
---overridden. Does nothing unless `persist` is on. A failure is a warning, never
---an error: the value is set for this session either way.
---@return nil
local function persist_overrides()
  if not cfg.persist then
    return
  end
  local path = M.state_path()
  local ok, err, backup
  if next(overrides) == nil then
    -- a reset: nothing in the file is wanted any more, read or not
    saved_unread = false
    ok, err, backup = state.remove(path)
  else
    err = saved_unread and take_over_saved(path) or nil
    if not err then
      ok, err, backup = state.write(path, overrides)
    end
  end
  save_failed = not ok
  if backup then
    vim.notify(
      "ui.context: the file with the sticky settings was broken, original kept at " .. backup,
      vim.log.levels.WARN
    )
  end
  if not ok then
    vim.notify("ui.context: could not save sticky settings: " .. tostring(err), vim.log.levels.WARN)
  end
end

---@internal
---Redraw the overlays after `cfg` changed. A drawn overlay is cached by what it
---shows, not by how it is styled: a changed option (headings, say) would
---otherwise wait for the next scroll. Once per change, however many values it
---touched -- each redraw closes every float and re-runs the Tree-sitter query.
---@return nil
local function redraw()
  if enabled then
    M.close_all()
    M.refresh_all()
  end
end

---Set the tunables. Safe before or after `enable()`. Every call starts from the
---shipped defaults: an option an earlier call set and this one leaves out is
---back at its default. An unknown key or a value of the wrong type is reported
---once and left out, so its default applies (`M.issues()`, `:checkhealth ui`).
---
---Stating `max_lines` or `headings.max_level` here is stating the host's
---configuration: it replaces an override a command made earlier for that value.
---With `persist = true` (or a `state_file`) in `opts`, the saved overrides are
---read from the state file and applied on top.
---@param opts Ui.Context.Opts|nil
function M.setup(opts)
  opts = opts or {}
  local h = opts.headings
  if type(opts.max_lines) == "table" or as_line_count(opts.max_lines) then
    overrides.lines = nil
  end
  if type(h) == "table" and as_heading_level(h.max_level) then
    overrides.max_level = nil
  end
  store.setup(opts)
  if cfg.persist and (opts.persist ~= nil or opts.state_file ~= nil) then
    save_failed = false
    local saved, unread = state.read(M.state_path())
    saved_unread = unread ~= nil
    if saved then
      overrides = saved
    end
  end
  push_overrides()
  if enabled then
    build_refresher()
    redraw()
  end
end

---What the last `setup()` (and the saved overrides) dropped or degraded: one
---line per unknown key or rejected value.
---@return string[]
function M.issues()
  return store.issues()
end

---Turn the overlay on: highlight groups, autocmds, a first refresh.
---Idempotent.
function M.enable()
  if enabled then
    return
  end
  enabled = true
  ensure_groups()
  build_refresher()

  local group = vim.api.nvim_create_augroup(AUGROUP, { clear = true })
  vim.api.nvim_create_autocmd({
    "WinScrolled",
    "CursorMoved",
    "CursorMovedI",
    "BufEnter",
    "WinEnter",
    "BufWinEnter",
    "TextChanged",
    "TextChangedI",
    "VimResized",
    "WinResized",
  }, {
    group = group,
    callback = schedule_refresh,
    desc = "ui.context: refresh the sticky context overlays",
  })
  vim.api.nvim_create_autocmd("WinClosed", {
    group = group,
    callback = function(ev)
      local win = tonumber(ev.match)
      if win then
        close_float(win)
      end
    end,
    desc = "ui.context: drop the overlay of a closed window",
  })
  M.refresh_all()
end

---Turn the overlay off: autocmds gone, every float closed. Idempotent.
function M.disable()
  if not enabled then
    return
  end
  enabled = false
  if refresher then
    refresher.cancel()
  end
  pcall(vim.api.nvim_del_augroup_by_name, AUGROUP)
  M.close_all()
end

---@return boolean now_enabled
function M.toggle()
  if enabled then
    M.disable()
  else
    M.enable()
  end
  return enabled
end

---@return boolean
function M.is_enabled()
  return enabled
end

---Cap the Markdown heading level that gets pinned (`:UI sticky depth N`).
---@param level integer  clamped into 1..6
---@return integer applied
function M.set_max_level(level)
  local applied = as_heading_level(level)
  if applied then
    overrides.max_level = applied
    push_overrides()
    persist_overrides()
    redraw()
  end
  return cfg.headings.max_level
end

---Set the row cap. With `ft` it sets that filetype's entry and leaves the
---rest alone; without, it sets the number every filetype falls back to
---(`default`, or the plain number when no table is in use). A value that is
---not a non-negative number changes nothing: the entry it was meant to
---replace stays.
---@param n integer
---@param ft string|nil
---@return boolean applied
function M.set_max_lines(n, ft)
  local count = as_line_count(n)
  if not count then
    return false
  end
  overrides.lines = overrides.lines or {}
  overrides.lines[ft or "default"] = count
  push_overrides()
  persist_overrides()
  redraw()
  return true
end

---Drop what `:UI sticky depth` / `lines` changed and go back to the values the
---configuration set. Deletes the state file when `persist` is on.
---@return boolean had_overrides
function M.reset()
  local had = next(overrides) ~= nil
  overrides = {}
  push_overrides()
  persist_overrides()
  redraw()
  return had
end

---What commands changed, as one readable string (`depth 3, lines markdown 2`), or
---nil when nothing is overridden.
---@return string|nil
function M.describe_overrides()
  local parts = {}
  if overrides.max_level then
    parts[#parts + 1] = "depth " .. overrides.max_level
  end
  local fts = vim.tbl_keys(overrides.lines or {})
  table.sort(fts)
  for _, ft in ipairs(fts) do
    parts[#parts + 1] = "lines " .. (ft == "default" and "" or ft .. " ") .. overrides.lines[ft]
  end
  if #parts == 0 then
    return nil
  end
  return table.concat(parts, ", ")
end

---Whether the state file is there but could not be read, so what it holds is not applied yet.
---@return boolean
function M.is_unread()
  return cfg.persist and saved_unread
end

---Whether `depth` / `lines` changes are written to the state file.
---@return boolean
function M.is_persisting()
  return cfg.persist
end

---Whether what `depth` / `lines` set is safely in the state file: `persist` is
---on and the last write did not fail (a path that holds somebody else's file, or
---cannot be written).
---@return boolean
function M.is_saved()
  return cfg.persist and not save_failed
end

---Where `depth` / `lines` changes are written when `persist` is on: an absolute
---path, `state_file` resolved (`~`, `$VAR`) or the default one.
---@return string
function M.state_path()
  return cfg.state_file or state.default_path()
end

---`max_lines` as one readable string: `3`, or `3 (markdown 6, text 1)` when
---per-filetype entries exist.
---@return string
function M.describe_max_lines()
  local max = cfg.max_lines
  if type(max) ~= "table" then
    return tostring(max)
  end
  local fts = vim.tbl_filter(function(ft)
    return ft ~= "default"
  end, vim.tbl_keys(max))
  table.sort(fts)
  local parts = {}
  for _, ft in ipairs(fts) do
    parts[#parts + 1] = ft .. " " .. max[ft]
  end
  local base = tostring(max.default or DEFAULT_MAX_LINES)
  if #parts == 0 then
    return base
  end
  return base .. " (" .. table.concat(parts, ", ") .. ")"
end

---The active configuration (read-only by convention).
---@return Ui.Context.Config
function M.config()
  return cfg
end

return M
