#!/usr/bin/env bats
# artefiles ships no direnvrc, so `layout uv` is direnv's built-in: it syncs
# the venv, and a nested project with the .envrc CHEATSHEET.md documents gets
# its own venv instead of the parent's.

setup() {
  load 'helpers/setup'
}

@test "no direnvrc is installed to shadow direnv's built-in layout uv" {
  H=$(mk_fake_home)
  seed_chezmoi_config "$H" '{"modules":["shell_tools"]}'
  run chezmoi_managed "$H"
  [ "$status" -eq 0 ]
  [[ "$output" != *".config/direnv/direnvrc"* ]]
}
