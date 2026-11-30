#!/usr/bin/env bats
# The vscode module installs the VS Code desktop app (Homebrew cask on macOS,
# Microsoft's apt repository on Linux); the code_cli module installs the
# standalone VS Code CLI on Linux as code-cli, so it never shadows the app's
# `code`. Only code_cli is selected by default.

setup() {
  load 'helpers/setup'
}

PKG=.chezmoidata/packages.yaml
DARWIN_TMPL=.chezmoiscripts/darwin/run_onchange_darwin-install-packages.sh.tmpl
DOCTOR=dot_config/fish/functions/dotfiles_doctor.fish.tmpl
VSCODE_SCRIPT=.chezmoiscripts/linux/run_install-vscode.sh

# render MODULES_JSON FILE — FILE rendered for a home with these modules.
render() {
  H=$(mk_fake_home "$BATS_TEST_TMPDIR/$RANDOM")
  seed_chezmoi_config "$H" "{\"modules\":$1}"
  chezmoi_render "$H" "$2"
}

# linux_render MODULES_JSON FILE [ARCH] — FILE rendered as on Linux, on ARCH
# (the host's when omitted).
linux_render() {
  local arch_sed='s/^//'
  [ -n "${3:-}" ] && arch_sed="s/\\.chezmoi\\.arch/\"$3\"/g"
  H=$(mk_fake_home "$BATS_TEST_TMPDIR/$RANDOM")
  seed_chezmoi_config "$H" "{\"modules\":$1}"
  XDG_CONFIG_HOME="$H/.config" HOME="$H" chezmoi execute-template \
    --config "$H/.config/chezmoi/chezmoi.toml" --source "$REPO_ROOT" --destination "$H" \
    < <(sed -e 's/eq \.chezmoi\.os "linux"/true/' -e "$arch_sed" "$REPO_ROOT/$2" | no_github)
}

# defaults — the modules the template lists as preselected, one per line.
defaults() {
  # shellcheck disable=SC2016 # the pattern matches a literal `$defaults`
  sed -nE 's/^# \[\[ \$defaults := list (.*) \]\] #$/\1/p' "$REPO_ROOT/.chezmoi.toml.tmpl" | tr -d '"' | tr ' ' '\n'
}

# code_cli_block MODULES_JSON [ARCH] — the code-cli entry of the Linux externals.
code_cli_block() {
  linux_render "$1" .chezmoiexternal.toml.tmpl "${2:-}" | awk '
    /^\[/ { on = ($0 == "[\".local/bin/code-cli\"]") }
    on'
}

@test "the init prompt offers vscode and code_cli, only code_cli checked by default" {
  for m in vscode code_cli; do
    prompt_module_names | grep -qx "$m"
  done
  defaults | grep -qx code_cli
  [ "$(defaults | grep -cx vscode)" -eq 0 ]
  [[ "$(prompt_help vscode)" == *"VS Code"* ]]
  [[ "$(prompt_help code_cli)" == *"code-cli"* ]]
}

@test "vscode installs the visual-studio-code cask on macOS, only when selected" {
  [ "$(yq -r '.packages.darwin.modules.vscode.casks[0]' "$REPO_ROOT/$PKG")" = visual-studio-code ]
  render '["vscode"]' "$DARWIN_TMPL" | grep -qxF 'cask "visual-studio-code"'
  [ "$(render '[]' "$DARWIN_TMPL" | grep -c 'visual-studio-code')" -eq 0 ]
  [ "$(render '["code_cli"]' "$DARWIN_TMPL" | grep -c 'visual-studio-code')" -eq 0 ]
}

@test "code_cli installs nothing on macOS" {
  [ "$(yq -r '.packages.darwin.modules.code_cli | ((.brews // []) + (.casks // [])) | length' "$REPO_ROOT/$PKG")" -eq 0 ]
}

@test "on Linux, code_cli downloads the standalone CLI for the host arch as code-cli" {
  [ -n "$(code_cli_block '["code_cli"]' amd64)" ]
  code_cli_block '["code_cli"]' amd64 \
    | grep -qxF '  url = "https://code.visualstudio.com/sha/download?build=stable&os=cli-alpine-x64"'
  code_cli_block '["code_cli"]' arm64 \
    | grep -qxF '  url = "https://code.visualstudio.com/sha/download?build=stable&os=cli-alpine-arm64"'
  block=$(code_cli_block '["code_cli"]' amd64)
  # The URL names no file, so the archive format must be stated; a fixed URL is
  # downloaded again only once refreshPeriod has passed.
  grep -qxF '  type = "archive-file"' <<< "$block"
  grep -qxF '  format = "tar.gz"' <<< "$block"
  grep -qxF '  path = "code"' <<< "$block"
  grep -qxF '  executable = true' <<< "$block"
  grep -qE '^  refreshPeriod = "[0-9]+h"$' <<< "$block"
}

@test "on 32-bit ARM Linux, code_cli downloads the armhf CLI; other arches get none" {
  code_cli_block '["code_cli"]' arm \
    | grep -qxF '  url = "https://code.visualstudio.com/sha/download?build=stable&os=cli-linux-armhf"'
  [ -z "$(code_cli_block '["code_cli"]' 386)" ]
  [ -z "$(code_cli_block '["code_cli"]' riscv64)" ]
}

@test "the doctor checks code-cli only on an arch that gets it" {
  linux_render '["code_cli"]' "$DOCTOR" arm | grep -qE '__check_tool_with_configs code-cli ""'
  [ "$(linux_render '["code_cli"]' "$DOCTOR" 386 | grep -cE 'code-cli')" -eq 0 ]
}

@test "the code_cli help and docs say it is Linux only, and name code tunnel for macOS" {
  [[ "$(prompt_help code_cli)" == *"Linux only"* ]]
  [[ "$(prompt_help code_cli)" == *"code tunnel"* ]]
  grep -qF 'Linux only' "$REPO_ROOT/.claude/skills/artefiles/references/code_cli.md"
}

@test "on Linux, code-cli is not installed without code_cli" {
  [ -z "$(code_cli_block '[]')" ]
  [ -z "$(code_cli_block '["vscode"]')" ]
}

@test "with both modules nothing but the desktop app installs a code command" {
  externals=$(linux_render '["vscode","code_cli"]' .chezmoiexternal.toml.tmpl)
  [ "$(grep -cxF '[".local/bin/code"]' <<< "$externals")" -eq 0 ]
  grep -qxF '[".local/bin/code-cli"]' <<< "$externals"
  [ "$(yq -r '.packages.darwin.modules.code_cli.casks // [] | .[]' "$REPO_ROOT/$PKG" | grep -c .)" -eq 0 ]
}

@test "on Linux, the vscode install script is managed only with vscode" {
  [ -f "$REPO_ROOT/$VSCODE_SCRIPT" ]
  linux_render '[]' .chezmoiignore | grep -qxF '.chezmoiscripts/linux/install-vscode.sh'
  [ "$(linux_render '["vscode"]' .chezmoiignore | grep -cxF '.chezmoiscripts/linux/install-vscode.sh')" -eq 0 ]
}

# The stubs for a full install as a user with sudo.
INSTALL=(user sudo tee apt-get curl gpg)

@test "the doctor checks code with vscode and code-cli with code_cli on Linux" {
  render '["vscode"]' "$DOCTOR" | grep -qE '__check_tool_with_configs code ""'
  linux_render '["vscode"]' "$DOCTOR" | grep -qE '__check_tool_with_configs code ""'
  [ "$(render '[]' "$DOCTOR" | grep -cE '__check_tool_with_configs code(-cli)? ')" -eq 0 ]
  linux_render '["code_cli"]' "$DOCTOR" | grep -qE '__check_tool_with_configs code-cli ""'
  [ "$(render '["code_cli"]' "$DOCTOR" | grep -cE '__check_tool_with_configs code-cli ')" -eq "$([ "$(uname -s)" = Linux ] && echo 1 || echo 0)" ]
}

@test "python_dev keeps working with any code on PATH, from vscode or not" {
  grep -qF 'command -v code' "$REPO_ROOT/.chezmoiscripts/run_after_install-vscode-extensions.sh.tmpl"
  grep -qF 'vscode' "$REPO_ROOT/.claude/skills/artefiles/references/python_dev.md"
}
