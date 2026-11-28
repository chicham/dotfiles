# shell_tools: bat, eza, fd, fzf, ripgrep, zoxide, direnv

Modern replacements for everyday commands; fish aliases make them the default.

| Tool | Replaces | Use |
|---|---|---|
| eza | `ls` | `ls`, `ll` (long, with git status), `lt` (tree) |
| bat | `cat` | `cat file` highlights syntax; config `~/.config/bat/config` |
| fd | `find` | `fd pattern`; `ff` files only, `fdir` folders only |
| ripgrep (rg) | `grep -r` | `rg pattern`: smart case, hidden files included |
| fzf | — | `Tab` picker over completions (in it, `Tab` completes the next folder, `Shift+Tab` goes back; `**` paths work); `Ctrl+T` files |
| zoxide | `cd` | `cd foo` jumps to the most used folder matching `foo`; `cd foo<Tab>` lists local folders, then zoxide's matches |
| direnv | — | loads `.envrc` per folder; `direnv allow` after each edit |

Every alias and helper function of a tool: `scripts/aliases.sh <tool>`.

- direnv: put secrets in `.envrc.local` (ignored by the global gitignore), never
  in `.envrc`. For Python projects see `layout uv` in core.md.
- `command ls` or `\ls` bypasses an alias.
- Doctor: checks each tool of the table above, not the viewers below.

## view: one command to look at a file

`view FILE`, or `v FILE`, picks a viewer from the extension and falls back to
`bat` (then `cat`). In fish it hides vim's `view` command, which
`command view` still runs.

| Files | Viewer |
|---|---|
| Markdown, PDF, Word, PowerPoint, HTML, images, video | mcat |
| JSON, YAML, TOML | fx, printed through `bat` |
| CSV, TSV, Parquet, xlsx, SQLite | DuckDB (`data` module): first 40 rows |
| JSON Lines | hl |
| compressed logs (log.gz, log.zst, log.bz2, log.xz) | lnav, printed through `bat` |
| tar, zip, 7z, rar archives | ouch: file tree |
| binaries and packet captures | hexyl |

- macOS installs the viewers with Homebrew. Linux has no download for them, so
  `view` shows those files with `bat`.
- No argument, several arguments, a flag, a directory or an unknown extension go
  to `bat`.
