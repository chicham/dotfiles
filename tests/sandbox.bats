#!/usr/bin/env bats
# sandbox.sh: lint-clean, runs no script or external, not managed by chezmoi.

setup() {
  load 'helpers/setup'
  SCRIPT="$REPO_ROOT/sandbox.sh"
}

@test "script passes shellcheck" {
  command -v shellcheck > /dev/null 2>&1 || skip "shellcheck not available"
  shellcheck "$SCRIPT"
}

@test "scripts and externals are never run" {
  grep -qF -- '--exclude=scripts,externals' "$SCRIPT"
}

@test "the script is not managed by chezmoi" {
  H=$(mk_fake_home)
  seed_chezmoi_config "$H" '{"modules":[]}'
  if chezmoi_managed "$H" | grep -F 'sandbox.sh'; then return 1; fi
}
