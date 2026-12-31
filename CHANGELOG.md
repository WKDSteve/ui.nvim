# Changelog

Behavior changes of ui.nvim that a user or a host config can notice. The format follows
[Keep a Changelog](https://keepachangelog.com/en/1.1.0/); the version is not tagged yet.

## [Unreleased]

### Added

- Statusline module `testing_verdict` (opt-in): the last test run of the buffer's project from testing.nvim, drawn again on `User TestingRunDone`.
- `tasks_counter` reads again on `User TasksChanged` of tasks.nvim (its vault and area only), and a change that comes while a read is under way is no longer lost until `ttl_ms` has passed.
- `ui.screenkey.subscribe`: `on_drop(err)` tells a subscriber that it was removed because its callback raised.

### Changed (privacy)

- `ui.screenkey`: the HUD (scope `insert_protected`) no longer shows keys typed in Terminal mode, where a `sudo`/`ssh`/`gpg` password cannot be told from other text. Scope `normal` leaves out the command line (`:let $TOKEN=...`, a search; only the `:`/`/` that opens it is shown) and Select mode as well. A HUD whose drawing failed switches itself off, so `:UI screenkey` works again.

- `ui.screenkey.subscribe(callback, { scope, max_entries })`: the key capture of the screenkey HUD as a public API for another display (the keycast overlay of mdview.nvim), with the scopes `normal` (no Insert, Replace or Terminal mode), `insert_protected` (what the HUD shows) and `all`; the HUD is one subscriber, `vim.on_key()` hangs only while somebody listens. See `docs/screenkey.md`.

### Changed

- `kit.confirm` / `kit.ask` (from lib.nvim): without `default` the safe button starts focused (`No` of the Yes/No pair, else the first no/cancel-style label, else the first button) instead of always the first one, so a stray `<CR>` never confirms a destructive action where the dialog offers a way out.

- The kit lives only in lib.nvim: every `ui.kit.*` module is a re-export of `lib.nvim.ui.kit.*` (same table, one theme state). `scripts/mirror_kit.lua` and the kit drift spec are gone; `kit.keys` (viewer keys), the status tokens and the viewer hook moved to lib.nvim. Specs that stub a kit module through `package.loaded` use the lib.nvim name.

- `ui.colorpicker`, `ui.keys`, `ui.menu`, `ui.notify`, `ui.vim_ui` (`enable()`), `ui.windowpicker` and `ui.zen` keep their options in a `lib.lua.config.new` store (`ui.util.config`): an unknown key gets a did-you-mean warning and a value of the wrong type (or out of range) falls back to its default instead of being taken as is; each module has `issues()`, and `:checkhealth ui` lists them under "Module options". `ui.notify` takes level names (`min_level = "warn"`, `timeouts = { error = 8000 }`).

- `ui.context` (sticky context) keeps its options in the same kind of store, with two layers: `setup` and, above it, `commands` (what `:UI sticky depth`/`lines` and the state file set). A second `setup()` no longer merges onto the first: an option it leaves out is back at its default. A value of the wrong type falls back to the default (it used to keep the previous value) and is warned about once; `ui.context.issues()` and the Context section of `:checkhealth ui` list it. `:UI sticky reset` drops the `commands` layer.

### Fixed

- `ui.statusline.modules.highlighting`: `stl_strip_hl()` removes the highlight sequences (`%#Group#`, `%*`); it returned its text unchanged. The `lsp` statusline variant looks as before.
- `ui.setup({ menu = { ... } })` (or `menu = true`) after an earlier `menu = false` switches the menu on again; it was bound but never opened.
- Statusline in a working directory that was deleted: the cwd segment, the tasks counter and the menu of the git segment no longer raise.
- `ui.menu` "Open in terminal" and the `url` slots: on Windows the shell and the launcher (`rundll32.exe`) are those of `$PATH`. A file of that name in the current folder, a cloned project's `cmd.exe` say, was started instead.
- Statusline path (`path_mode` `cwd`, `home`, `repo` and `auto`): it is shortened as well when the working directory or the home folder is reached through a link (a junction on Windows); the full path was shown.
- `tasks_counter`: saving a task that was opened by a relative name (the working directory is the vault or a folder above the file in it) counts again at once, not only after `ttl_ms`. The same goes for a vault that is reached through a link.
- Zen: closing no longer puts the old buffer back over one the origin window was given meanwhile.
- Tabline "Close others" / "to the left" / "to the right": declining the discard question returns to the buffer it was asked from.
- Statusline diagnostics click: with a statusline per window the jump happens in the clicked window.
- Slot editor: a `style` the list cannot show (an override table, another preset) is kept when a slot is changed.
- Context menu from another window's winbar: the menu now goes to that window first, so Save, Delete All or Delete File act on its buffer and not on the current one.
- Tabline "close all": the buffers are those of the tab it was asked in; switching the tab before the deferred close (a macro, a mapping) closed the other tab's buffers instead.
- `ui.menu` "Delete All": clears the buffer it asked about. When that buffer was gone by the time of the answer, it cleared whatever the window showed then.
- `close_n_buffers`: nothing is closed when the current buffer changed while the discard question was open (the batch force-closed from the new one, unsaved text included).
- The state files of `ui.context` and `ui.statusline`: a broken file at the default location is copied to `<file>.corrupt` (then `.corrupt.2`, ...) before it is replaced or deleted, and a warning names the copy. One that cannot be read or copied is left as it is, and one that could not be read at `setup` is read again before the next save, so its values are not lost.
- `ui.config.setup({ theme = { transparency = true } })` switches transparency on, and it stays on across colorscheme changes; the option was stored and never applied.
- `:UI transparency off` after a `:set background` or a second `ColorScheme` event brings the backgrounds back; they stayed stripped until the next `:colorscheme`.
- `:UI transparency off` also restores a group that the theme links to another one, such as `TabLine` in Neovim's default colorscheme.
- `ui.menu`: a right click on the first screen line opens the context menu when no tab bar is shown (`'showtabline'` 1 with a single tab page); it started a Visual selection instead.
- `ui.slots` and the state files of `ui.context` and `ui.statusline`: the write is lib.nvim's `fs.write.atomic`, and ui.nvim has no write of its own any more. It needs lib.nvim `bcea7f5c` or newer (`:checkhealth ui` reports an older one, which only renames). Where it writes in place, a copy of the old content lies on the disk until it is done; when the write fails and the old content cannot be put back, the error names the copy.
- Statusline module `idle_git_log`: in a folder called `$NAME` it shows the commits of that repository, not those of the folder the variable names.
- Statusline: the saved order stays in the state folder of Neovim when a folder in its path is called `$NAME`.
- `ui.context`: the same for `state_file`.
- `ui.slots`: `~` and `$VAR` in `data_dir` are expanded once. With a folder that is really called `$NAME` (the current directory, or in the value of the variable) the slots were saved in another folder.
- Statusline menu, "Add module": a summary with double-width characters (the traffic light) is cut to the same 42 columns as the others; it stood out by three.
- `:checkhealth ui` no longer loads the optional plugins it reports on (sessions.nvim, sandbox.nvim, NvChad and the others): it only looks whether their module can be found.
- The state files of `ui.context` and `ui.statusline` (what `:UI sticky` and `:UI variant` keep) are replaced as a whole: a full disk or a crash while saving no longer leaves an empty file.
- Statusline breadcrumbs: with `laststatus` below 3 the symbol chain of an inactive window is the one around its own cursor; before, every window showed that of the current one next to its own file name.
- Statusline cursor progress (`cursor_ctl`): with `laststatus` below 3 the row and column percentage of an inactive window are those of its own cursor, not of the current window's.
- Statusline module `diagnostics_clickable`: the click no longer calls `vim.diagnostic.goto_next()`, which Neovim 0.12 reports as deprecated; the jump and the window with the message are the same.
- Statusline `search_count`: with `laststatus` below 3 the statusline of an inactive window counts in its own buffer, not in the one of the current window.
- `ui.slots`: a number beyond 2^53 (up to 2^64) in a slot is left out and named, and the other slots are saved. With a lib.nvim that refuses to encode such a number, one of them kept all slots from being saved; a data file that holds one is copied before it is saved again.
- `ui.slots`: two Neovims that save at the same moment (closed together, say) wait for each other, for at most a second, so neither writes over what the other just saved.
- `ui.slots`: the data file is saved where a rename is refused (Windows, while another program holds it open): it is written in place then, and the old content is put back when that fails. A data file with hard links keeps them, a write-protected one is left alone and said.
- `ui.slots`: a data file that became something else after it was read (damaged, or another program's) is not overwritten any more; the slots stay in memory, the reason is said, and the next change tries again.
- `ui.slots`: noting the cursor position in a file slot no longer brings back a slot that a second Neovim deleted, or undoes what it changed in it.
- `ui.slots`: `slots.add(slot, n)` and the slot editor check a number against the data file as it is now, so one a second Neovim took is refused as taken.
- `ui.slots`: a slot added here no longer takes a number that a second Neovim gave away meanwhile. `add()` looks at the data file before it picks a number, and a slot whose number is taken before it is written moves to the next free one and says which.
- `ui.slots`: the data file is read again before it is written, so a slot that a second Neovim or a sync tool added, changed or deleted in the meantime is taken over instead of overwritten. Only the slots changed here are written over it: a slot deleted here stays deleted, and where both sides changed the same slot the later write wins.
- `ui.menu`: "Code Actions" has an icon like every other row.
- Statusline git menu: "Copy branch name" says that there is no clipboard provider instead of reporting a copy; the unnamed register gets the name.
- Tabline: "Reopen closed tab" works with a locked window (`winfixbuf`, a file tree) in focus, and a tab that could not be opened stays on the list.
- Tabline: choosing or closing a tab while a locked window (`winfixbuf`, a file tree) has the focus stays in the current tab page; it jumped to the first one and changed the buffer there.
- `ui.zen`: a `winhighlight` in `wo` applies; it was overwritten by the default one.
- Statusline: the branch and the change counts of gitsigns.nvim show as soon as gitsigns has read them. Before, a file just opened or a branch just switched stayed off the statusline until the next key or cursor move.
- Statusline module `git_clickable`: with a file of another repository or of a linked worktree in the window, a click works on that one, whose branch the segment shows. Before, "Switch branch", "Copy branch name" and "Details" took the repository of the current directory.
- `:UI zen` opens on the lines the window shows and leaves the window scrolled as it was; before, the text could jump so that the cursor line ended up in the middle.
- `:UI picker`: a colorscheme that sets `'background'` no longer leaves it behind. `<Esc>` brings back the old scheme in its own light or dark half, and the preview of a scheme that does not set it no longer depends on the rows passed before.
- Context menu, "Open in terminal": the shell starts under Windows with Git Bash as `'shell'` too; it ended at once with `/s: No such file or directory`.
- `:UI keys`: a description too long for the editor's width is cut with an ellipsis; before, it pushed the column with the keys out of the window for the whole menu.
- `ui.screenkey`: after a switch to another tab page the HUD shows up there; it stayed in the old one for as long as keys were typed.
- `ui.setup({ all = true, keymaps = false })`: the tabline still lists the buffers; without the keymaps it stayed empty.
- Tabline: `require("ui.tabline.render").disable()` puts `'showtabline'` back; an empty default tabline stayed on the screen.
- Tabline: a fixed text in `order` counts towards the width, so the buffer tabs beside it are not pushed off the screen and a click hits the tab under the pointer.
- Tabline: a module that returns a table or `true` renders empty with a warning (as in the statusline) instead of blanking the whole tabline and the buffer tabs.
- `ui.slots`: switching it off (or a second `setup()`) gives a key back the mapping it had before, and leaves a mapping alone that was made on it since; both were deleted.
- `ui.slots`: adding the current file through the slot editor (`a` in the panel, `:UI slots edit`) works for a name with braces or `$NAME`; the slot pointed at another file.
- Statusline hover: switching it off puts back a `<MouseMove>` mapping of your own that it had replaced.
- Tabline: dragging a tab in a buffer with its own `<LeftDrag>`/`<LeftRelease>` mapping no longer deletes the global mapping of the same key.
- Statusline module `undo_depth`: with one statusline per window (`laststatus=2`) every window shows the undo depth of its own buffer, not that of the current one.
- Statusline: the file segment shows `/` for the root directory (`nvim /`) instead of failing (blank, with a warning).
- Statusline variant `blocks`: the mode segment no longer fails (blank, with a warning) in a mode its table has no name for, such as `d<C-v>` or the overstrike of the command line.
- Statusline: a progress message with a `%` ("50% done") is shown; it raised `E539` and blanked the whole statusline while the operation ran.
- Statusline variant `minimal`: a `%` in the working directory is shown as it is instead of being read as a statusline item.
- Statusline: a long path under the home folder is shortened to `~/projects/…/file.lua`; the slash was lost (`~projects/…`, which reads as the home of a user "projects").
- Statusline path in `cwd` mode follows a `:cd`; it stayed relative to the directory in which the file was first shown.
- Statusline path: a file in a folder whose name only begins like the home folder or the working directory (`/home/anna` next to `/home/ann`) is shown with its real path instead of `~/a/...` or a cut-off one.
- `:UI keys` does not list a global mapping that a hidden (`which_key_ignore`) buffer-local one covers: picking the row ran the other mapping.
- `ui.menu`: "Paste Content" no longer adds an empty line behind copied whole lines.
- `ui.menu`: a contributor whose `applies` raises, or whose `submenu()` returns no table, is left out; the right-click menu did not open at all.
- Diagnostic virtual text keeps the severity colour of the colorscheme: `ui.config.setup()` removed the foreground together with the background, so errors and warnings were drawn like plain text.
- `ui.windowpicker`: `chars` may hold letters outside ASCII (`"asdfjklöä"`); such a letter was shown as broken bytes and could not be picked.
- `:UI notify history`: the further lines of a message stand under its first one when the title has umlauts.
- `:UI notify history` keeps opening after a plugin passed a `title` with a line break.
- `ui.vim_ui`: a prompt that ends in `ü` (or another character sharing a byte with the wide colon) keeps its last letter; the title showed a broken character instead.
- `:UI color` shows its colours again after a `:colorscheme` (or `:UI theme`) in the same session; the cells stayed blank from then on.
- `:UI color`: a pick inserted with the cursor on an umlaut (or any other non-ASCII character) goes behind it; it was written between the bytes of the character and broke it.
- Menu: "Copy All" and "Copy Marked" say that there is no clipboard provider (a Linux without `wl-copy`, `xclip` or `xsel`) instead of reporting a copy; the unnamed register still gets the text.
- `ui.slots`: a file whose name contains `$NAME` of a set variable keeps its name; the slot opened the expanded path, another file.
- `:UI help` opens its text in a window that scrolls (`q`/`<Esc>` closes) instead of a toast that cut off the title and most rows.
- `ui.slots`: the slot bar works on Neovim 0.13. That release removed the event `BufModifiedSet`, and the bar failed with `Invalid 'event'` as soon as it was shown.
- Statusline: a module that returns a number shows it, one that returns a table or `true` renders empty with a warning, instead of blanking the whole statusline on every redraw. A `%` in the file name (`50%off.txt`), in an LSP progress title, in a client name or in the cwd folder name is shown as it is instead of being read as a statusline item.
- Tabline: a buffer name with non-ASCII characters is cut between characters and the chip keeps its width (it came out a cell too narrow per umlaut, and a cut could show `<c3>`).
- `:UI zen` where the window cannot open (the command-line window, a tiny terminal) warns and puts statusline, tabline and the backdrop back instead of leaving them hidden.
- `:UI zen` also closes its own float when opening it failed only after the window was open (an error of a foreign autocmd that `nvim_open_win` reports as its own), instead of leaving it on screen with no way to close it by `:UI zen`.
- Sticky context: a tab-indented line is pinned at the source's `tabstop`, and `:set number`/`signcolumn` redraws the gutter at once.
- `:UI color`: `<CR>` no longer writes into a line that changed while the picker was open; it warns, and the pick stays in the yank register.
- `:UI notify history` keeps working after a plugin passed a non-string `title`.
- A slot's file preview cuts a very long line between characters, not inside a multi-byte one.
- Statusline: the branch switcher leaves a file alone that is called like a branch deleted since the list was opened. git restored the file, and the switch was reported as done.
- Reopen closed tab: a file with a `$` in its path opens under that name on Windows too.
- Statusline modules `session_status`, `sandbox_ambient` and `filetree_cwd_mode`: a `%` in the name of a session, an engine or a folder is shown as it is.

- `:UI toggle`: when the theme the `theme_toggle` pair would switch to is not installed, the warning names it ("Could not load theme '...' of theme_toggle") instead of claiming that no pair is configured.
- `<leader>ut` and the theme button of the tabline say the same as `:UI toggle` (the theme switched to, the theme that could not be loaded, or that no pair is configured) instead of staying silent.
- `:UI color #rrggbb` (`ui.colorpicker`): in an editor with a UI the pick became the nearest grid colour as soon as the picker was drawn (`#3366cc` -> `#3466cb`), so `<CR>` without a move did not give the start colour back; it stays exact until the cursor leaves its cell.
- `ui.menu` warm-up (the hidden open/close at idle after startup): it no longer fires `BufLeave`/`WinLeave`/`BufEnter`/`WinEnter` on the user's buffer and window (`'eventignorewin'` while it runs), so plugins that react to leaving a buffer (multicursor's marks) are not tripped by it; the float's own `WinNew`/`BufEnter`/`BufWinEnter` still fire. Needs Neovim 0.11 for the option, older versions warm up as before.
- `ui.config.setup`: a `theme` or `tabline` subtable that exists only in the host override is copied instead of kept by reference (`lib.lua.config.deep_merge` replaces `vim.tbl_deep_extend`), so editing the returned config no longer changes the table the host passed in, or the other way round.
- `:checkhealth ui`, Module options: the ok line of `ui.vim_ui` names `enable()` (its entry point), not `setup()`.
- Statusline catalog: `breadcrumbs` added through "Add module" or a saved layout rendered empty (with a "no module" warning), because its source was the `ui.statusline.modules.lsp` helper table. It now points at the new function module `ui.statusline.modules.breadcrumbs`.
- `ui.colorpicker`, `ui.keys`, `ui.notify`: `setup()` wrote into the live config, so an option (or a `groups` label, a per-level timeout) set by an earlier call stayed after a later call left it out; every call now starts from the defaults. `ui.menu`, `ui.windowpicker`: the tables passed to `setup()` are copied instead of held.
- `kit.confirm`: a question of tens of thousands of characters on one line froze the editor (the hard wrap was quadratic); a question is cut at 4000 characters and wrapped in one pass. A replaced dialog is answered on the next loop turn, so an answer that opens a dialog (a `kit.async` coroutine asking again) no longer closes the replacement before it is shown.
- `kit.ask`: a question behind a dialog that closed without the close event is no longer left waiting (slow re-check); a question withdrawn by `abandoned()` is not answered when its wait runs out; a dialog that cannot be built answers the question as cancelled; letter and digit hotkeys are ignored for half a second after it opens.
- `kit.async.input` / `form` / `submit`: leaving through the caller's own `on_back` resumes the coroutine.
- `kit.prompt`: `choices` as a `vim.fn.confirm` string shows the button dialog.
- `kit.confirm`: a button labelled with a single digit owns that digit key (a `1`..`5` scale after `Skip`/`Stop`: `5` picked the fifth button, not the one labelled `5`). `kit.ask` with `choices` passes the button's position as the second argument, as `kit.confirm` does.

### Added

- `kit.confirm`: every button has a hotkey that picks it at once, marked in the button. `y`/`n` go to Yes/No (also a label that starts with the word, e.g. `Yes, delete`), then the `&` letters, then the first free letter of each label (on a collision the next free letter, earlier buttons first), else the digit (shown as a superscript). New theme token `hotkey` (`KitHotkey`, an underline). The focus still starts on `default`; `<CR>` still confirms it.
- `kit.sidebar` (`ui.kit.sidebar`, re-export of `lib.nvim.ui.kit.sidebar`): a themed split panel on the left, right or bottom -- fixed width/height (`winfixwidth`/`winfixheight`), `winhighlight` from the kit theme, a winbar title, `show`/`hide`/`toggle`, found again by the buffer variable `ui_kit_sidebar`; a newer sidebar at the same position hides the older ones and brings them back once, in their own tabpage, when it closes; `toggle` (which needs a `name`) and `show` work per tabpage; `close_all()` is the one cleanup.
- `:UI kit-playground [demo]` (`ui.kit_playground`): a demo of every `ui.kit` primitive, picked from a shortlist (`1`..`9` or `<CR>`) or started by id; a dialog's answer is shown in a toast. Demo code only, nothing else uses it.
- `kit.history` (`ui.kit.history`, re-export of `lib.nvim.ui.kit.history`): a back/forward trail of positions with a `CLEAR` sentinel for patches -- `new({ state, keys, max?, dedupe? })`, `go`/`back`/`forward`/`step`/`patch`; pure data, no UI.
- `kit.create_on_missing` (`ui.kit.create_on_missing`, re-export of `lib.nvim.ui.kit.create_on_missing`): the dialog for a path that does not exist -- Create (the file, or for a trailing separator the directory, with its missing parents via `lib.nvim.fs.create_entry`, then `:edit`) / Open in filetree (shows the deepest existing directory; only for a loaded, set-up filetree.nvim or an own `filetree` function) / Cancel; `on_done` gets exactly one result (`created`/`exists`/`filetree`/`cancelled`/`error`).
- `kit.confirm` / `kit.ask` options: `default` (focused button), `choices` as a `vim.fn.confirm` string with `&` hotkeys (plus `y`/`n` for Yes/No and the digits 1-9), `<C-c>` cancels, focus moving elsewhere cancels (`keep_on_focus_lost`; `kit.ask` keeps by default), `kind = danger|warn|info`, `legend = true`.
- `kit.async`: `run`, `await`, `confirm`, `ask`, `input`, `form`, `select`, `submit` -- coroutines over the callback components, so a flow of several questions reads as straight code and the editor keeps running while it waits. `kit.sync` is deprecated: it waits in `vim.wait()`, Neovim does not run typed keys during it, and the dialog returned after its timeout (ten minutes by default) without ever seeing them. It warns once per session.
- Statusline segment `showcmd` (`ui.statusline.modules.showcmd`, opt-in): the pending key sequence, e.g. `2d`, drawn through Neovim's own `%S` item. While the key is in the active `order`, `'showcmdloc'` is `"statusline"`; a variant switch without it, the menu's "Remove" and `render.disable()` hand the earlier value back. Tagged `essential`, so `responsive` mode keeps it in a narrow window (it takes no columns while idle).
- Statusline segment `idle_git_log` (`ui.statusline.modules.idle_git_log`, opt-in): the last one to three commits of the buffer's repo, shown only while the editor is idle (`CursorHold`). Options `max_count` (1..3) and `subject_width` (display columns per subject). git runs at most once per repo and idle phase, asynchronously through `lib.nvim.git.log_async` (argv, no shell, no lazy fetch in a partial clone); a buffer outside any repo starts no process.
- Statusline segment `idle_breadcrumbs` (`ui.statusline.modules.idle_breadcrumbs`, opt-in): a drop-in for `breadcrumbs` that, while idle, gets a wider budget (`idle_width_frac`, default 0.65 of the statusline's width) and no fixed path cap. An overlong line is cut at the breadcrumb, never at the mode chip.
- `ui.statusline.utils.idle.phase()`: a counter of active -> idle transitions, the cache key for "once per idle phase". `idle.wrap(fn)` now passes its arguments (e.g. `opts`) on to `fn`.

### Fixed

- `kit.confirm` answers exactly once whichever way it ends: closed from outside, replaced by another dialog, `close()`; a waiting `kit.ask` no longer hangs on it. The answer of an externally closed float is delivered on the next loop turn, so an error in the handler is reported.
- `kit.confirm`: a long question is wrapped, many or wide buttons are packed into several rows and a label wider than the window is cut, so the buttons stay in the visible window (a 200 character question left the first button at column 95 of a 76 column window).
- `kit.ask` waits for every modal kit dialog (input, select, picker, sheet, compare), not only a confirm, and no longer polls; it takes the options of `kit.confirm` (`choices`).
- `kit.picker` drops its per-instance `lib_kit_picker_<winid>` augroup when it closes, on every close path; before, one empty group stayed behind for each picker opened.

### Changed

- `:UI variant`, `:UI tabline-style` and `:UI kit-preset` without a name open a choice (`ui.kit.select`, or the installed `vim.ui.select` override) with the current value marked and preselected; a pick switches, a cancel changes nothing, an error while switching is reported like the named form's. `:UI tabline-style` reports an error instead while the tabline is not enabled (no pick could switch it). Before, they only printed the current value and a "Use :UI ... <name> to switch" hint. With a name they switch as before.
- `:UI` and `:Theme` are lib.nvim composer verbs (`834591a`): one route per subcommand, `<Tab>` completion as before, and the option float (cheatsheet key set in the composer's `help.keymap`, no default; a bare `:UI`).
  - `:Theme a b` is no longer refused for the second word; the handler takes the first word and ignores the rest.
  - A bare `:UI` opens the option float instead of printing the help text.
  - `:UI help` prints a help text generated from the routes (rows and texts of the float); the hand-kept box is gone.
  - The argument types `UI_THEME`, `UI_VARIANT`, `UI_TABLINE_STYLE`, `UI_KIT_PRESET`, `UI_SLOT_WORD` and `UI_STICKY_WORD` are registered by `setup()` of `ui.bindings.usrcmds`, not as a side effect of `require`.
  - The argument tables of the routes are built per route (the two sticky routes and the on/off toggles no longer share tables).
- A kit surface opened with an explicit `enter = true` that is not modifiable ends Insert mode (`e23b4cd`): `kit.viewer`, `kit.chooser`/`kit.select`, `kit.confirm`, `kit.message_log` and the side-by-side view of `kit.compare`, opened from an Insert-mode mapping, now stand in Normal mode, so `q`/`<Esc>` close them on the first press. A modifiable surface and one opened with the default `enter` keep the mode.
- The `kit.picker` prompt resumes Insert mode, at the column it had, when the focus comes back from a window a caller key opened (`e23b4cd`). A window that is typed into and closes from Insert mode (a `kit.input`, a nested `kit.picker`) counts too: the prompt resumes once that window's Insert mode is over, ahead of any key typed after it. A prompt left from Normal mode stays in Normal mode.
