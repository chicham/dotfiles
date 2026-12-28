# Customizations

What this repository adds to [artefiles](https://github.com/artefactory/artefiles).

## Files

- `~/.ssh/config` - SSH client settings, not applied on a server reached over SSH
- `~/.config/aerospace/aerospace.toml` - AeroSpace window manager (`aerospace` module, macOS)
- 1Password CLI install on Linux (`onepassword` module)
- `nbdime` and `prek` are upgraded on every apply
- Machine-only fish settings go in `~/.config.local.fish`, sourced last and not managed
- `docs/CHANGELOG-fork.md` - change history of this repository before releases moved to GitHub
- `~/.config/fish/functions/view.fish` - fish function `view` (interactive alias `v`): show a file with the viewer matching its extension ([mcat](https://github.com/Skardyy/mcat), [fx](https://fx.wtf), [duckdb](https://duckdb.org/), [hl](https://github.com/pamburus/hl), [lnav](https://lnav.org/), [ouch](https://github.com/ouch-org/ouch), [hexyl](https://github.com/sharkdp/hexyl)), falling back to `bat`; tables, JSON, YAML, TOML (fx) and compressed logs (lnav) print through `bat` and return to the shell; tables show the first 40 rows through DuckDB, whose `excel` and `sqlite` extensions are installed on apply; the viewers are installed by Homebrew on macOS
- `~/.local/bin/rex-agent` - start a Claude Code agent in its own Rex window (or split pane) of the project's session, optionally in a new jj workspace; prints the window and block ids as JSON
- `~/.local/bin/rex-session` - print or create the Rex session of the project holding a directory
- `~/Library/LaunchAgents/dev.rex.obelix-ssh-agent.plist` - launchd job that lends the Mac's 1Password ssh agent to every Rex session on obelix, through one ssh connection that publishes it at `~/.ssh/rex-agent.sock` there (macOS, needs `op`)
- `~/.config/systemd/user/rex.service.d/ssh-agent.conf` - makes that socket the default ssh agent of the Rex server (remote servers only; read when `rex.service` restarts)
- `~/.config/rex/scripts/tab-pick` - fzf popup that jumps to any tab in any session by name (bound to `Ctrl+A s`)

### Claude Code × Rex

Run inside a Rex terminal. Each agent gets its own window in the project's session.

| Task | Command | Description |
|------|---------|-------------|
| Start an agent in its own window | `rex-agent --name review` | Opens window `agent:review` running `claude` in the session named after the project; prints JSON ids |
| Pass a prompt | `rex-agent --no-focus -- -p 'run the tests'` | Args after `--` go to `claude`; `--no-focus` keeps your view |
| Agent in its own jj workspace | `rex-agent --workspace fix-x` | Creates `<repo>/.workspaces/fix-x` off `main` when missing |
| Split the current pane instead | `rex-agent --split below` | Directions: right (default), left, above, below |
| Read an agent's screen | `rex capture -s <session_id> -b <block_id>` | Ids come from the `rex-agent` JSON |
| Project session id | `rex-session` / `rex-session --root` | Creates the session when missing / prints the project root |
| Jump to any tab by name | `Ctrl+A s` | fzf popup over every tab in every session (`~/.config/rex/scripts/tab-pick`) |

### GitHub Copilot

| Task | Command | Description |
|------|---------|-------------|
| GitHub Copilot suggest | `ghcs "natural language prompt"` | Get command suggestions |
| GitHub Copilot explain | `ghce "shell command"` | Explain what a command does |

### Agent Skills

Managed with `gh skill` (GitHub CLI 2.93+). The `skills` alias is shorthand for `gh skill`.

| Task | Command | Description |
|------|---------|-------------|
| Search for a skill | `skills search terraform` | Search skills published across GitHub |
| Preview before installing | `skills preview chicham/skills jj` | Read a skill's contents without installing it |
| Install one skill | `skills install chicham/skills jj --agent claude-code --scope user` | Lands in `~/.claude/skills/jj/` |
| Pin to a release | `skills install chicham/skills jj --pin v2026.08.0` | Otherwise resolves the latest tagged release |
| Update everything | `skills update --all` | Refreshes every installed skill from its source |

Authoring your own skills, in [`chicham/skills`](https://github.com/chicham/skills):

| Task | Command | Description |
|------|---------|-------------|
| Validate before publishing | `gh skill publish --dry-run` | Checks frontmatter, naming, and description limits |
| Bump the version | `bump-my-version bump patch` | CalVer `YYYY.0M.PATCH`; commits but does not tag |
| Cut a release | `gh skill publish --tag v2026.08.0` | Tags the commit and creates the GitHub release |

> Skills are **not** managed by the dotfiles: `gh skill` owns `~/.claude/skills/`.

### Neovim Git Integration

| Category | Shortcut | Description |
|----------|----------|-------------|
| **Status & Logs** | `<leader>gs` | Open Git status window |
| | `<leader>gl` | View Git log with commit graph |
| | `<leader>gla` | Log with all branches |
| | `<leader>glf` | Log for current file |
| | `<leader>gls` | Search commit messages |
| | `<leader>glr` | Show reflog |
| | `<leader>gbl` | Browse file commit history (FZF) |
| **Diff Viewing** | `<leader>gd` | Diff file history |
| | `<leader>gD` | Diff repository history |
| | `<leader>gdd` | Diff against index |
| | `<leader>gdD` | Diff against last commit |
| **Staging** | `<leader>ga` | Stage hunk under cursor |
| | `<leader>gA` | Stage all changes in buffer |
| | `<leader>gw` | Write and stage current file |
| **Unstaging & Reset** | `<leader>gu` | Undo stage hunk |
| | `<leader>gU` | Unstage file |
| | `<leader>gr` | Reset hunk under cursor |
| | `<leader>gR` | Reset entire file |
| **Navigation** | `<leader>gj` | Jump to next hunk |
| | `<leader>gk` | Jump to previous hunk |
| | `]c` | Jump to next git change |
| | `[c` | Jump to previous git change |
| **Branch & Commits** | `<leader>gb` | Browse branches |
| | `<leader>gc` | Commit changes |
| | `<leader>gC` | Amend commit |
| | `<leader>gcf` | Commit fixup |
| **Stash** | `<leader>gt` | Browse stashes |
| | `<leader>gts` | Stash changes |
| | `<leader>gtp` | Pop stash |
| **Rebase** | `<leader>gri` | Interactive rebase |
| | `<leader>grc` | Rebase continue |
| | `<leader>gra` | Rebase abort |
| | `<leader>grs` | Rebase skip |
| | `<leader>grf` | Rebase autosquash |
| **Remote Operations** | `<leader>gf` | Fetch changes |
| | `<leader>gp` | Push changes |
| | `<leader>gP` | Push force-with-lease |
| | `<leader>gpl` | Pull changes |
| **Blame & GitHub** | `<leader>gB` | Blame current line |
| | `<leader>go` | Open in GitHub browser |
| | `<leader>gO` | Open selection in GitHub (visual mode) |
| **Preview & Toggles** | `<leader>gh` | Preview hunk |
| | `<leader>gtb` | Toggle inline blame |
| | `<leader>gtd` | Toggle show deleted |

#### Flog Buffer Commands

When in a Flog window, you can use these built-in commands:

| Command | Action |
|---------|--------|
| `<CR>` or `o` | Open commit in side window |
| `)` / `(` | Jump to next/previous commit |
| `<C-N>` / `<C-P>` | Jump to next/previous commit and open |
| `dd` or `dv` | Open diff for commit under cursor |
| `cc` | Create a commit |
| `ca` | Amend current HEAD commit |
| `cf` | Create fixup commit |
| `co` | Checkout commit |
| `cob` | Checkout branch |
| `ri` | Interactive rebase |
| `g?` | Show help |
| `u` | Update/reload Flog window |
| `gq` | Quit Flog |
