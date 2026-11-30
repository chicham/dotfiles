#!/usr/bin/env bats
# Changing the login shell is only offered by install.sh, never by chezmoi apply.

setup() {
  load 'helpers/setup'
  SCRIPT="$REPO_ROOT/offer-default-shell.sh"
}

@test "script passes shellcheck" {
  command -v shellcheck > /dev/null 2>&1 || skip "shellcheck not available"
  shellcheck "$SCRIPT"
}

@test "install.sh runs the offer after chezmoi, never exec's chezmoi" {
  # An exec that only moves file descriptors (exec 2>...) replaces nothing:
  # once its redirections are removed, no exec may name a command.
  if grep -E '(^|[;&|{(]) *exec( |$)' "$REPO_ROOT/install.sh" \
    | sed -E 's/.*exec//; s/[0-9]*(<|>|>>)&?-? *("[^"]*"|[^ ;)}]+)//g; s/[;)}].*//' \
    | grep -n '[^ ]'; then return 1; fi
  chezmoi_line=$(grep -nE '^"\$chezmoi" "\$@"' "$REPO_ROOT/install.sh" | head -1 | cut -d: -f1)
  offer_line=$(grep -n 'offer-default-shell.sh' "$REPO_ROOT/install.sh" | head -1 | cut -d: -f1)
  [ -n "$chezmoi_line" ]
  [ -n "$offer_line" ]
  [ "$chezmoi_line" -lt "$offer_line" ]
}

@test "no chezmoi script changes the login shell" {
  ! grep -rnE '\bchsh\b|/etc/shells' "$REPO_ROOT/.chezmoiscripts"
}

@test "the offer script is not managed by chezmoi" {
  H=$(mk_fake_home)
  seed_chezmoi_config "$H" '{"modules":[]}'
  ! chezmoi_managed "$H" | grep -F 'offer-default-shell'
}
