#!/usr/bin/env bats
# chezmoi manages ~/.ssh/config, except on a server reached over SSH.

setup() {
  load 'helpers/setup'
  load 'helpers/assertions'
}

@test "the ssh config is managed" {
  H=$(mk_fake_home)
  seed_chezmoi_config "$H" '{"modules":[]}'
  chezmoi_managed "$H" | grep -qxF '.ssh/config'
}

@test "the ssh config is ignored over SSH" {
  H=$(mk_fake_home)
  seed_chezmoi_config "$H" '{"modules":[]}'
  rendered=$(SSH_CLIENT="dummy 1 2" chezmoi_render "$H" .chezmoiignore)
  printf '%s\n' "$rendered" | grep -qxF '.ssh/config'
}
