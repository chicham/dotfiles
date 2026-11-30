#!/usr/bin/env bats
# The star offer: a lint-clean script, run last by install.sh and by nothing else.

setup() {
  load 'helpers/setup'
  SCRIPT="$REPO_ROOT/offer-star.sh"
}

@test "script passes shellcheck" {
  command -v shellcheck > /dev/null 2>&1 || skip "shellcheck not available"
  shellcheck "$SCRIPT"
}

@test "install.sh runs the star offer after the shell offer, ignoring its status" {
  shell_line=$(grep -n 'offer-default-shell.sh' "$REPO_ROOT/install.sh" | tail -1 | cut -d: -f1)
  star_line=$(grep -n 'offer-star.sh' "$REPO_ROOT/install.sh" | head -1 | cut -d: -f1)
  [ -n "$shell_line" ] && [ -n "$star_line" ]
  [ "$shell_line" -lt "$star_line" ]
  grep -qE 'offer-star\.sh" \|\| true' "$REPO_ROOT/install.sh"
}

@test "no chezmoi script stars the repository" {
  if grep -rn 'user/starred' "$REPO_ROOT/.chezmoiscripts"; then return 1; fi
}

@test "the offer script is not managed by chezmoi" {
  H=$(mk_fake_home)
  seed_chezmoi_config "$H" '{"modules":[]}'
  if chezmoi_managed "$H" | grep -F 'offer-star'; then return 1; fi
}
