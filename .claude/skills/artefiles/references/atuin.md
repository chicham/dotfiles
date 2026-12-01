# atuin: searchable, synced shell history

- Config: `~/.config/atuin/config.toml` (managed): fuzzy search, sync every 5
  minutes.
- Keys: Ctrl+R/Alt+R/Alt+F open the history in an fzf picker:
  `Ctrl+R`/`Alt+R` this folder, `Alt+F` every folder.
- Up-arrow replaces the command line with the next older command that fuzzy
  matches what is typed (every folder, no picker); down-arrow goes back.
- Sync across machines: `atuin register` (first machine) or `atuin login`,
  then `atuin sync`. `atuin import auto` imports the old shell history.
- `atuin stats` shows the most used commands.
- Doctor: checks `atuin` and its managed config.
