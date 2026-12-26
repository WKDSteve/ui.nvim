# Requirements

| | |
| --- | --- |
| Neovim | **0.11+** |
| [lib.nvim](https://github.com/WKDSteve/lib.nvim) | required; commit `bcea7f5c` or newer. An older one has no `fs.write.in_place`: the slots and state files are then saved by a rename alone, which gives a hard-linked file a second copy, gets past write protection and fails while another program holds the file open (`:checkhealth ui` reports the missing module) |

[NvChad](https://github.com/NvChad/NvChad) is **not** required, and is not
even installed any more in the reference host this plugin was extracted
from. See [nvchad-migration.md](nvchad-migration.md) for what that coupling
used to be and how each piece of it was replaced.

## Optional integrations

Each is detected at runtime and blanks only its own segment. None of them is
loaded by this plugin — the segment reads what the other plugin already
published, or renders nothing.

| | |
| --- | --- |
| `nvim-web-devicons` | File icons; without it the `file` segment and the tabline chips show one generic file glyph, and the icons inside the breadcrumb come from `lib.nvim.ui.icons` (a curated devicons subset shipped as data) |
| [gitsigns.nvim](https://github.com/lewis6991/gitsigns.nvim) | Branch name and added/changed/removed counts (`git`, `git_clickable`) |
| [casedesk.nvim](https://github.com/WKDSteve/casedesk.nvim) | Case info plus the SLA urgency badge (`casedesk`) |
| [filetree.nvim](https://github.com/WKDSteve/filetree.nvim) | The cwd-mode badge (`filetree_cwd_mode`) |
| [github_stats.nvim](https://github.com/WKDSteve/github_stats.nvim) | This week's view count for the repo the buffer is in (`github_stats_badge`) |
| [runtime-analysis.nvim](https://github.com/WKDSteve/runtime-analysis.nvim) | The health traffic light across instrumented plugins (`runtime_analysis_ampel`) |
| [testing.nvim](https://github.com/WKDSteve/testing.nvim) | The verdict of the last test run (`testing_verdict`) |
| [recommender.nvim](https://github.com/WKDSteve/recommender.nvim) | Count of open alias suggestions for the current buffer (`recommender_badge`) |
| [sessions.nvim](https://github.com/WKDSteve/sessions.nvim) | Active session name with a dirty marker (`session_status`) |
| [sandbox.nvim](https://github.com/WKDSteve/sandbox.nvim) | Ambient container summary (`sandbox_ambient`) |
| [terminal.nvim](https://github.com/WKDSteve/terminal.nvim) | The current terminal and the project's terminal count (`terminal_count`) |
| [gitsuite.nvim](https://github.com/WKDSteve/gitsuite.nvim) | The merge-conflict indicator (`gitsuite_conflict`) and its branch picker for `git_clickable` |
| [lazy.nvim](https://github.com/folke/lazy.nvim) | Own/external plugin count (`plugin_summary`) |
| `nvim-treesitter` | Breadcrumb fallback while the LSP has not produced document symbols yet |

`:checkhealth ui` reports each of these separately, under "Statusline
segments" — except `nvim-treesitter`, which is a fallback inside another
segment rather than a segment of its own, and gitsuite.nvim, which is listed
under "Optional integrations".

Which preset actually wires which of these in is
[modules.md](modules.md); a segment listed here but not in your preset's
`order` costs nothing either way.

- **The slot bar** (`ui.slots`) works on Neovim 0.10, but takes a click away from the editor only on 0.11+ (`vim.on_key` can discard a key by returning `""` since then); on 0.10 a click on the bar also moves the cursor under it.
- **Slots and their optional plugins:** `hover.nvim` gives a `url` slot a page preview when `preview.fetch = true` (off by default, it is a request to that host; otherwise, and without hover.nvim, the preview is the address and host), `sessions.nvim` provides the marks behind `mark` slots (without it they show as missing). Neither is needed otherwise; `:checkhealth ui` lists both.
