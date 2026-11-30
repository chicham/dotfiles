#!/usr/bin/env bats
# Verify that VSCode extensions are driven by packages.yaml rather than
# hardcoded in the shell script.

setup() {
  load 'helpers/setup'
}

EXT=.chezmoiscripts/run_after_install-vscode-extensions.sh.tmpl

@test "the extension script runs on every apply, so VS Code installed on a later apply gets its extensions" {
  # A run_onchange_ script that found no `code` would be recorded as done and
  # never run again once VS Code arrives.
  [ -f "$REPO_ROOT/$EXT" ]
  [ ! -e "$REPO_ROOT/.chezmoiscripts/run_onchange_after_install-vscode-extensions.sh.tmpl" ]
}

@test "all core yaml extensions appear in rendered install script" {
  H=$(mk_fake_home)
  seed_chezmoi_config "$H" '{"modules":[]}'
  rendered=$(chezmoi_render "$H" "$EXT")
  while IFS= read -r ext; do
    if ! echo "$rendered" | grep -qxF "install_extension \"$ext\""; then
      echo "Extension '$ext' not found in rendered script" >&2
      return 1
    fi
  done < <(yq -r '.vscode.extensions[]' "$REPO_ROOT/.chezmoidata/packages.yaml")
}

@test "defaults are the theme, icons and direnv; the Python extensions belong to python_dev" {
  defaults=$(yq -r '.vscode.extensions[]' "$REPO_ROOT/.chezmoidata/packages.yaml")
  python_dev=$(yq -r '.vscode.modules.python_dev.extensions[]' "$REPO_ROOT/.chezmoidata/packages.yaml")
  for ext in "Catppuccin.catppuccin-vsc" "Catppuccin.catppuccin-vsc-icons" "mkhl.direnv"; do
    echo "$defaults" | grep -qxF "$ext"
  done
  for ext in "ms-python.python" "ms-python.vscode-pylance" "charliermarsh.ruff"; do
    if echo "$defaults" | grep -qxF "$ext"; then return 1; fi
    echo "$python_dev" | grep -qxF "$ext"
  done
}

@test "python_dev installs the Python extensions; without it they are absent" {
  H_on=$(mk_fake_home "$BATS_TEST_TMPDIR/on")
  seed_chezmoi_config "$H_on" '{"modules":["python_dev"]}'
  on=$(chezmoi_render "$H_on" "$EXT")
  H_off=$(mk_fake_home "$BATS_TEST_TMPDIR/off")
  seed_chezmoi_config "$H_off" '{"modules":[]}'
  off=$(chezmoi_render "$H_off" "$EXT")
  for ext in "ms-python.python" "ms-python.vscode-pylance" "charliermarsh.ruff"; do
    echo "$on" | grep -qxF "install_extension \"$ext\""
    if echo "$off" | grep -qxF "install_extension \"$ext\""; then return 1; fi
  done
}

@test "the VS Code app is installed by the vscode module only, which is not a default" {
  [ "$(yq -r '.packages.darwin.core.casks[]' "$REPO_ROOT/.chezmoidata/packages.yaml" | grep -c visual-studio-code)" -eq 0 ]
  yq -r '.packages.darwin.modules.vscode.casks[]' "$REPO_ROOT/.chezmoidata/packages.yaml" | grep -qxF visual-studio-code
  H=$(mk_fake_home)
  seed_chezmoi_config "$H" '{"modules":[]}'
  rendered=$(chezmoi_render "$H" .chezmoiscripts/darwin/run_onchange_darwin-install-packages.sh.tmpl)
  if echo "$rendered" | grep -q 'visual-studio-code'; then return 1; fi
  # shellcheck disable=SC2016 # the pattern matches a literal `$defaults`
  [ "$(grep -E '^# \[\[ \$defaults := ' "$REPO_ROOT/.chezmoi.toml.tmpl" | grep -cF '"vscode"')" -eq 0 ]
}

@test "per-module extensions absent when module not selected" {
  H=$(mk_fake_home)
  seed_chezmoi_config "$H" '{"modules":[]}'
  rendered=$(chezmoi_render "$H" "$EXT")
  core=$(yq -r '.vscode.extensions // [] | .[]' "$REPO_ROOT/.chezmoidata/packages.yaml")
  while IFS= read -r ext; do
    if ! echo "$core" | grep -qxF "$ext" && echo "$rendered" | grep -qxF "install_extension \"$ext\""; then
      echo "Per-module extension '$ext' rendered without its module being selected" >&2
      return 1
    fi
  done < <(yq -r '.vscode.modules // {} | to_entries[] | .value.extensions // [] | .[]' \
    "$REPO_ROOT/.chezmoidata/packages.yaml")
}
