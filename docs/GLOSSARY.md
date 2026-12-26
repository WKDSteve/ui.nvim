# Glossary

The words this repository uses, explained as far as they matter here. It is not
a manual: each entry says what the term means in ui.nvim and where to read more.
How to set the parts up is in [configuration.md](configuration.md).

- [Statusline and tabline](#statusline-and-tabline)
- [Theme and popups](#theme-and-popups)
- [Opt-in surfaces](#opt-in-surfaces)
- [Slots](#slots)
- [Neovim](#neovim)
- [Family libraries](#family-libraries)

## Statusline and tabline

| Term | Meaning here | More |
| --- | --- | --- |
| **Frame** / **content** | The dividing line of the plugin: content lives inside the window, ui.nvim paints the frame around it (statusline, tabline, theme, winbar). | [scope.md](scope.md) |
| **Segment** (statusline module) | One part of the statusline, named by a key in `order`. Segments that are not built into the theme also need a `modules` entry. `:UI modules` lists them. | [modules.md](modules.md) |
| **Variant** | A complete statusline layout: `default`, `minimal`, `lsp` or `blocks`, or one you register under your own name. `:UI variant {name}` switches at runtime. | [configuration.md](configuration.md#the-statusline-variants) |
| **Saved layout** | The segment order written by "Save current layout" in a segment's right-click menu; it is applied at every start until cleared. Without saving, added or removed segments last for the session. | [modules.md](modules.md#hover-tooltip-and-the-manage-this-module-menu) |
| **Chip** | A filled block in the tabline or statusline; in the tabline, one chip per buffer. | [BINDINGS.md](BINDINGS.md#tabline-mouse) |
| **Tabline style** | How neighbouring chips are separated: `rounded_chip` (default), `chip` or `divider`. | [configuration.md](configuration.md#tabline-styles) |
| **Pinned tab** | A buffer chip that stays ahead of the unpinned ones, stays visible when the bar overflows and is left out of bulk closes. ui.nvim does not keep it across a restart (sessions.nvim can restore it). | [BINDINGS.md](BINDINGS.md#pinning) |
| **Winbar** | The line above a window. ui.nvim owns the write (`ui.winbar.set`); another plugin, typically breadcrumbs, produces the string. | [scope.md](scope.md) |
| **Breadcrumbs** | The statusline segment with the repo-relative path and the symbol at the cursor. The LSP half comes from my.nvim when installed, otherwise Tree-sitter is used. | [modules.md](modules.md) |

## Theme and popups

| Term | Meaning here | More |
| --- | --- | --- |
| **Theme** | A Neovim colorscheme. `:UI theme` runs `:colorscheme`; ui.nvim defines no palette of its own and takes accent colours from the active scheme's highlight groups. | [configuration.md](configuration.md#where-the-values-live) |
| **Theme toggle** | `:UI toggle` swaps between the two themes in `theme.theme_toggle`. | [BINDINGS.md](BINDINGS.md) |
| **Transparency** | Removes the background of the groups the frame draws (editor body, statusline, tabline, winbar), not of other plugins' floats. | [BINDINGS.md](BINDINGS.md) |
| **UI kit** (`ui.kit`) | Themed popups, menus and prompts, also used by sibling plugins. The code lives in lib.nvim; `ui.kit` is the same module under this name. | [lua/ui/kit/](../lua/ui/kit/) |
| **Kit preset** | Border and colours of every `ui.kit` popup and toast (`:UI kit-preset`). A preset named like a tabline style switches the tabline too. | [BINDINGS.md](BINDINGS.md) |
| **Context menu** (`ui.contextmenu`) | Builder and renderer of right-click menus. Like the kit, it is lib.nvim's module under a ui.nvim name. | [lua/ui/contextmenu/](../lua/ui/contextmenu/README.md) |
| **Right-click menu** (`ui.menu`) | The general menu on `<RightMouse>`: a fly-out (submenu) per installed sibling plugin, general sections and rows of your own. Off until configured. | [lua/ui/menu/](../lua/ui/menu/README.md) |

## Opt-in surfaces

| Term | Meaning here | More |
| --- | --- | --- |
| **Sticky context** (`:UI sticky`) | The enclosing function, class or loop lines (in Markdown the heading chain) pinned over the window's first rows. `:UI context` is the older spelling. | [configuration.md](configuration.md#uisetup) |
| **Toast** | A short message float in the top right corner that closes by itself. With `ui.notify` on, `vim.notify` messages become toasts and are kept in a history. | [scope.md](scope.md) |
| **Screenkey** | A corner float showing the keys you press, for recording demos. Keys typed in Terminal mode or into protected prompts are not shown. | [screenkey.md](screenkey.md) |
| **Zen** | Writing mode: the current buffer in a centred float over a dimmed backdrop (`:UI zen`). | [scope.md](scope.md) |
| **Window picker** | Shows a letter over each eligible window; pressing it jumps there (`:UI winpick`). | [scope.md](scope.md) |
| **Keys menu** | `:UI keys <prefix>` lists the mappings under a prefix as a menu and runs the picked one. It opens only when asked, never on a timeout. | [BINDINGS.md](BINDINGS.md) |
| **vim_ui** | Routes `vim.ui.select` and `vim.ui.input` of every plugin through the kit. | [lua/ui/vim_ui/](../lua/ui/vim_ui/README.md) |

## Slots

| Term | Meaning here | More |
| --- | --- | --- |
| **Slot** | A numbered action: open a file or address, copy text, run a command or function, show look-up text, jump to a mark. | [lua/ui/slots/](../lua/ui/slots/README.md) |
| **Kind** | What a slot does: `file`, `url`, `yank`, `cmd`, `lua`, `expand`, `mark`, or one you register. | [Kinds](../lua/ui/slots/README.md#kinds) |
| **Bar** / **panel** | The two views: chips at the edge of the editor, or a focusable list with a preview (`:UI slots panel`). | [Using it](../lua/ui/slots/README.md#using-it) |
| **Placeholder** | `{file}`, `{root}`, `{sel}` and others in a slot, filled in when the slot runs. | [Placeholders](../lua/ui/slots/README.md#placeholders) |
| **Data file** | The JSON file that keeps the slots added while working, by default one per project. Slots from `setup()` are not written into it. | [The data file](../lua/ui/slots/README.md#the-data-file) |

## Neovim

| Term | Meaning here | More |
| --- | --- | --- |
| **Tree-sitter** | Parser that gives a syntax tree. The sticky context needs it outside Markdown; a filetype without a parser pins nothing. | [tree-sitter.github.io](https://tree-sitter.github.io/tree-sitter/) |
| **Health check** | `:checkhealth ui`: optional integrations, statusline variant and ignored options. | [health.md](health.md) |

## Family libraries

| Term | Meaning here | More |
| --- | --- | --- |
| **lib.nvim** | Shared base of the plugins of this family: command layer, notifications, file writes, progress. | [lib.nvim](https://github.com/WKDSteve/lib.nvim) |
| **testing.nvim** | Test runner of this family; runs the specs headless. | [testing.nvim](https://github.com/WKDSteve/testing.nvim) |
