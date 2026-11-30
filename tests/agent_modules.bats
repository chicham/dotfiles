#!/usr/bin/env bats
# The coding-agent modules: claude_code (Claude Code, from Anthropic's native
# installer, which updates itself), codex (OpenAI Codex CLI: Homebrew cask on
# macOS, GitHub release on Linux) and pi (pi coding agent, from its official
# installer with the Node that fnm installs). None is selected by default.

setup() {
  load 'helpers/setup'
}

PKG=.chezmoidata/packages.yaml
DARWIN_TMPL=.chezmoiscripts/darwin/run_onchange_darwin-install-packages.sh.tmpl
DOCTOR=dot_config/fish/functions/dotfiles_doctor.fish.tmpl
CLAUDE_SCRIPT=.chezmoiscripts/run_install-claude-code.sh
PI_SCRIPT=.chezmoiscripts/run_after_install-pi.sh
AGENTS=(claude_code codex pi)

# render MODULES_JSON FILE — FILE rendered for a home with these modules.
render() {
  H=$(mk_fake_home "$BATS_TEST_TMPDIR/$RANDOM")
  seed_chezmoi_config "$H" "{\"modules\":$1}"
  chezmoi_render "$H" "$2"
}

# defaults — the modules the template lists as preselected, one per line.
defaults() {
  # shellcheck disable=SC2016 # the pattern matches a literal `$defaults`
  sed -nE 's/^# \[\[ \$defaults := list (.*) \]\] #$/\1/p' "$REPO_ROOT/.chezmoi.toml.tmpl" | tr -d '"' | tr ' ' '\n'
}

@test "the init prompt offers claude_code, codex and pi right after antigravity, none checked by default" {
  [ "$(prompt_module_names | grep -A3 -x antigravity | tail -n +2 | tr '\n' ' ')" = "claude_code codex pi " ]
  for m in "${AGENTS[@]}"; do
    [ "$(defaults | grep -cx "$m")" -eq 0 ]
  done
  [[ "$(prompt_help claude_code)" == *"Claude Code"* ]]
  [[ "$(prompt_help codex)" == *"Codex"* ]]
  [[ "$(prompt_help pi)" == *"pi"* ]]
}

@test "codex installs the codex cask on macOS, only when selected" {
  [ "$(yq -o=json -I=0 '.packages.darwin.modules.codex.casks' "$REPO_ROOT/$PKG")" = '["codex"]' ]
  [ "$(yq -r '.packages.darwin.modules.codex.brews | length' "$REPO_ROOT/$PKG")" -eq 0 ]
  render '["codex"]' "$DARWIN_TMPL" | grep -qxF 'cask "codex"'
  [ "$(render '[]' "$DARWIN_TMPL" | grep -c '"codex"')" -eq 0 ]
}

@test "claude_code and pi install no Homebrew package: their own installers do" {
  for m in claude_code pi; do
    [ "$(yq -r ".packages.darwin.modules.$m | ((.brews // []) + (.casks // [])) | length" "$REPO_ROOT/$PKG")" -eq 0 ]
  done
  # One install path: the native installer, never the claude-code cask too.
  [ "$(grep -c 'claude-code' "$REPO_ROOT/$PKG")" -eq 0 ]
}

@test "the claude_code and pi install scripts are managed only with their module, on any OS" {
  for pair in "claude_code install-claude-code" "pi install-pi"; do
    set -- $pair
    render '[]' .chezmoiignore | grep -qxF ".chezmoiscripts/$2.sh"
    [ "$(render "[\"$1\"]" .chezmoiignore | grep -cxF ".chezmoiscripts/$2.sh")" -eq 0 ]
  done
}

@test "the doctor checks claude, codex and pi, each with its module" {
  render '[]' "$DOCTOR" | { ! grep -qE '__check_tool_with_configs (claude|codex|pi) '; }
  [ "$(render '[]' "$DOCTOR" | grep -c '## Coding agents')" -eq 0 ]
  for pair in "claude_code claude" "codex codex" "pi pi"; do
    set -- $pair
    out=$(render "[\"$1\"]" "$DOCTOR")
    grep -qxF "    __check_tool_with_configs $2 \"\" \$managed_files" <<< "$out"
    [ "$(grep -c '## Coding agents' <<< "$out")" -eq 1 ]
    [ "$(grep -cE '__check_tool_with_configs (claude|codex|pi) ' <<< "$out")" -eq 1 ]
  done
  [ "$(render '["claude_code","codex","pi"]' "$DOCTOR" | grep -c '## Coding agents')" -eq 1 ]
}
