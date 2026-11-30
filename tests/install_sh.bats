#!/usr/bin/env bats

setup() {
  load 'helpers/setup'
  load 'helpers/assertions'
}

@test "shellcheck passes" {
  shellcheck "$REPO_ROOT/install.sh"
}
