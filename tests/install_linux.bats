#!/usr/bin/env bats
# Tests for .chezmoiscripts/linux/run_onchange_install-gh.sh.tmpl

setup() {
  load 'helpers/setup'
}

@test "gh install script renders and shellchecks" {
  if ! command -v shellcheck > /dev/null 2>&1; then
    skip "shellcheck not available"
  fi
  H=$(mk_fake_home)
  seed_chezmoi_config "$H" '{"modules":[]}'
  rendered=$(chezmoi_render "$H" .chezmoiscripts/linux/run_onchange_install-gh.sh.tmpl)
  printf '%s\n' "$rendered" | shellcheck -
}
