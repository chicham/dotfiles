#!/usr/bin/env bats
# Fish accepts only part of bash's syntax, so the setup installs the replay.fish
# plugin to replay a bash snippet's environment changes, and the core guide says what
# works natively and what needs it.

setup() {
  load 'helpers/setup'
  DOCS="$REPO_ROOT/.claude/skills/artefiles/references/core.md"
}

@test "replay.fish is listed in the fish plugins and bass is gone" {
  grep -qx 'jorgebucaran/replay.fish' "$REPO_ROOT/dot_config/fish/fish_plugins"
  if grep -rqi 'bass' "$REPO_ROOT/dot_config/fish/fish_plugins" "$REPO_ROOT/dot_config/fish/config.fish.tmpl" "$DOCS"; then return 1; fi
}
