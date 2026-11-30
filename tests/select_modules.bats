#!/usr/bin/env bats
# The module checklist of install.sh and the module prompt of the config template.

setup() {
  load 'helpers/setup'
  SCRIPT="$REPO_ROOT/select-modules.sh"
}

@test "script passes shellcheck" {
  command -v shellcheck > /dev/null 2>&1 || skip "shellcheck not available"
  shellcheck "$SCRIPT"
}

@test "module names and help texts live only in the template" {
  for m in $(prompt_module_names); do
    if grep -nwF "$m" "$SCRIPT"; then echo "$m is hard-coded in select-modules.sh" >&2; return 1; fi
  done
}

@test "the checklist script is not managed by chezmoi" {
  H=$(mk_fake_home)
  seed_chezmoi_config "$H" '{"modules":[]}'
  if chezmoi_managed "$H" | grep -F 'select-modules'; then return 1; fi
}

# defaults — the modules the template lists as preselected, one per line.
defaults() {
  # shellcheck disable=SC2016 # the pattern matches a literal `$defaults`
  sed -nE 's/^# \[\[ \$defaults := list (.*) \]\] #$/\1/p' "$REPO_ROOT/.chezmoi.toml.tmpl" | tr -d '"' | tr ' ' '\n'
}

@test "the template lists the default modules and each one is offered" {
  [ "$(defaults | wc -l | tr -d ' ')" -gt 0 ]
  for m in $(defaults); do
    prompt_module_names | grep -qx "$m" || { echo "$m is a default but not offered" >&2; return 1; }
  done
}

# A bare `chezmoi init` (no install.sh) asks the same question; pressing Enter at
# the module prompt must give the same defaults. No gh on PATH: the profile calls
# fall back to empty, so nothing leaves the machine.
@test "a bare chezmoi init preselects the default modules" {
  H=$(mk_fake_home)
  run env -i HOME="$H" XDG_CONFIG_HOME="$H/.config" PATH="$(dirname "$(command -v chezmoi)"):/usr/bin:/bin" \
    sh -c "printf '\n\n' | chezmoi init --no-tty --source '$REPO_ROOT' --config-path '$H/.config/chezmoi/chezmoi.toml' --destination '$H/dest' --exclude=externals"
  [ "$status" -eq 0 ]
  expected=$(for m in $(prompt_module_names); do if defaults | grep -qx "$m"; then printf '"%s",' "$m"; fi; done)
  grep -qxF "modules = [${expected%,}]" "$H/.config/chezmoi/chezmoi.toml"
}
