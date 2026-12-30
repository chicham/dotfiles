#!/usr/bin/env bats
# The `remote` answer marks a server reached through Rex or ssh. Rex shells set
# no SSH_CLIENT, so the flag alone must install remote.fish (IS_REMOTE, which
# makes starship show the hostname) and apply the remote-server exclusions.

setup() {
  load 'helpers/setup'
  H=$(mk_fake_home)
  seed_chezmoi_config "$H" '{"modules":[]}'
  unset SSH_CLIENT
}

set_remote() { printf 'remote = %s\n' "$1" >> "$H/.config/chezmoi/chezmoi.toml"; }

@test "a remote server gets remote.fish and no ssh client config" {
  set_remote true
  managed=$(chezmoi_managed "$H")
  printf '%s\n' "$managed" | grep -qxF .config/fish/conf.d/remote.fish
  printf '%s\n' "$managed" | grep -qxF .config/systemd/user/rex.service.d/ssh-agent.conf
  ! printf '%s\n' "$managed" | grep -qxF .ssh/config
  [ -z "$(printf '%s\n' "$managed" | grep -E '^\.ssh(/|$)')" ]
}

@test "a workstation gets neither remote.fish nor the remote exclusions" {
  set_remote false
  managed=$(chezmoi_managed "$H")
  ! printf '%s\n' "$managed" | grep -qxF .config/fish/conf.d/remote.fish
  ! printf '%s\n' "$managed" | grep -qxF .config/systemd/user/rex.service.d/ssh-agent.conf
  printf '%s\n' "$managed" | grep -qxF .ssh/config
}

@test "a config written before the flag existed counts as a workstation" {
  managed=$(chezmoi_managed "$H")
  ! printf '%s\n' "$managed" | grep -qxF .config/fish/conf.d/remote.fish
}

@test "remote.fish sets IS_REMOTE, which starship's hostname module detects" {
  grep -qxF 'set -gx IS_REMOTE 1' "$REPO_ROOT/dot_config/fish/conf.d/remote.fish"
  grep -qxF 'detect_env_vars = ["IS_REMOTE"]' "$REPO_ROOT/dot_config/starship.toml"
  grep -qxF 'ssh_only = false' "$REPO_ROOT/dot_config/starship.toml"
}

@test "~/.bashrc.local is read by a non-interactive shell, ~/.profile.local by a login shell" {
  printf 'export FROM_LOCAL=bashrc\n' > "$H/.bashrc.local"
  printf 'export FROM_PROFILE_LOCAL=profile\n' > "$H/.profile.local"
  run env -i HOME="$H" PATH="$PATH" bash --norc -c ". '$REPO_ROOT/dot_bashrc'; echo \$FROM_LOCAL"
  [ "$output" = bashrc ]
  run env -i HOME="$H" PATH="$PATH" bash --norc -c ". '$REPO_ROOT/dot_profile'; echo \$FROM_PROFILE_LOCAL"
  [ "$output" = profile ]
}

@test "remote.fish keeps the ssh agent socket that Rex gives each pane" {
  command -v fish > /dev/null || skip "fish not installed"
  mkdir -p "$H/.ssh"
  ln -s /nonexistent "$H/.ssh/rex-agent.sock"
  show="source '$REPO_ROOT/dot_config/fish/conf.d/remote.fish'; echo \$SSH_AUTH_SOCK"
  run env -i HOME="$H" PATH="$PATH" REX_BLOCK=b SSH_AUTH_SOCK=/pane fish --no-config -c "$show"
  [ "$output" = /pane ]
}

# render FILE — print one managed file as chezmoi would write it.
render() {
  XDG_CONFIG_HOME="$H/.config" HOME="$H" chezmoi cat --config "$H/.config/chezmoi/chezmoi.toml" \
    --destination "$H" --source "$(test_source)" "$H/$1"
}

@test "with a signing key, a remote server signs at push and never calls op-ssh-sign" {
  set_remote true
  printf 'signingKey = "ssh-ed25519 AAAA"\n' >> "$H/.config/chezmoi/chezmoi.toml"
  jj_config=$(render .config/jj/config.toml)
  printf '%s\n' "$jj_config" | grep -qxF 'key = "ssh-ed25519 AAAA"'
  printf '%s\n' "$jj_config" | grep -qxF 'git-sign-on-push = "~signed() & mine()"'
  [ -z "$(printf '%s\n' "$jj_config" | grep -E '^behavior|op-ssh-sign')" ]
  [ -z "$(render .gitconfig | grep -E 'gpgsign|program = .*op-ssh-sign')" ]
}

@test "with a signing key, a workstation signs every rewrite through op-ssh-sign" {
  set_remote false
  printf 'signingKey = "ssh-ed25519 AAAA"\n' >> "$H/.config/chezmoi/chezmoi.toml"
  jj_config=$(render .config/jj/config.toml)
  printf '%s\n' "$jj_config" | grep -qxF 'behavior = "own"'
  printf '%s\n' "$jj_config" | grep -q '^program = .*op-ssh-sign"$'
  render .gitconfig | grep -q 'gpgsign = true'
}

@test "without a signing key, no jj signing setting is written" {
  set_remote true
  [ -z "$(render .config/jj/config.toml | grep -E '^\[signing\]|^git-sign-on-push')" ]
}
