#!/usr/bin/env bats
# What this fork adds to artefiles (CUSTOMIZATIONS.md): each feature is checked
# in the templates and files that carry it, as rendered for macOS and Linux.

setup() {
  load 'helpers/setup'
}

# home_with MODULES_JSON — a fake home whose config selects those modules.
home_with() {
  local h
  # One home per module list, so that two of them can be used side by side.
  h=$(mk_fake_home "$BATS_TEST_TMPDIR/home-$(printf '%s' "$1" | cksum | cut -d' ' -f1)")
  seed_chezmoi_config "$h" "{\"modules\":$1}"
  printf '%s\n' "$h"
}

# has_line TEXT LINE / lacks TEXT REGEX — assertions that can fail anywhere in a test.
has_line() { grep -qxF -- "$2" <<< "$1"; }
lacks() {
  if grep -qE -- "$2" <<< "$1"; then
    printf 'unexpected match of %s\n' "$2" >&2
    return 1
  fi
}

# --- SSH and 1Password ------------------------------------------------------

@test "ssh: the config renders its connection settings on both systems" {
  h=$(home_with '[]')
  for os in darwin linux; do
    out=$(render_os "$os" "$h" private_dot_ssh/config.tmpl)
    has_line "$out" "Host github.com"
    has_line "$out" "  ControlMaster auto"
    has_line "$out" "  ServerAliveInterval 30"
  done
}

@test "ssh: the colima include is macOS only" {
  h=$(home_with '[]')
  render_os darwin "$h" private_dot_ssh/config.tmpl | grep -q '^Include .*/.colima/ssh_config$'
  out=$(render_os linux "$h" private_dot_ssh/config.tmpl)
  lacks "$out" colima
}

@test "ssh: without op the config holds no 1Password agent and no work host" {
  h=$(home_with '["onepassword"]')
  for os in darwin linux; do
    out=$(render_os "$os" "$h" private_dot_ssh/config.tmpl)
    [ -n "$out" ]
    lacks "$out" '^[[:space:]]*(IdentityAgent|IdentityFile|HostName)'
  done
}

@test "1password: every template that calls op first checks that it is installed" {
  local f bad=0
  for f in "$REPO_ROOT/private_dot_ssh/config.tmpl" "$REPO_ROOT/.chezmoi.toml.tmpl"; do
    awk '
      # An inner block must not end the guard of the block around it.
      /\[\[-? *(if|range|with) / { guard[++depth] = /lookPath "op"/ }
      /\[\[-? *else/ { guard[depth] = /lookPath "op"/ }
      /onepasswordRead|output "op"/ {
        guarded = 0
        for (i = 1; i <= depth; i++) if (guard[i]) guarded = 1
        if (!guarded) { print FILENAME ":" FNR ": unguarded op call"; bad = 1 }
      }
      /\[\[-? *end/ { depth-- }
      END { exit bad }
    ' "$f" || bad=1
  done
  [ "$bad" = 0 ]
}

@test "1password: the desktop app and CLI are installed by the module only" {
  on=$(render_os darwin "$(home_with '["onepassword"]')" .chezmoiscripts/darwin/run_onchange_darwin-install-packages.sh.tmpl)
  grep -qF 'cask "1password-cli"' <<< "$on"
  off=$(render_os darwin "$(home_with '[]')" .chezmoiscripts/darwin/run_onchange_darwin-install-packages.sh.tmpl)
  lacks "$off" '1password'
}

@test "1password: the Linux CLI script is applied with the module only" {
  script=.chezmoiscripts/linux/install-1password-cli.sh
  on=$(render_os linux "$(home_with '["onepassword"]')" .chezmoiignore)
  off=$(render_os linux "$(home_with '[]')" .chezmoiignore)
  has_line "$off" "$script"
  lacks "$on" 'install-1password-cli'
}

# --- AeroSpace --------------------------------------------------------------

@test "aerospace: the module declares its tap and installs the cask on macOS" {
  out=$(render_os darwin "$(home_with '["aerospace"]')" .chezmoiscripts/darwin/run_onchange_darwin-install-packages.sh.tmpl)
  grep -q '^tap "nikitabobko/tap"' <<< "$out"
  grep -qF 'cask "nikitabobko/tap/aerospace"' <<< "$out"
  off=$(render_os darwin "$(home_with '[]')" .chezmoiscripts/darwin/run_onchange_darwin-install-packages.sh.tmpl)
  lacks "$off" aerospace
}

@test "aerospace: the config is applied on macOS with the module, never on Linux or without it" {
  on=$(home_with '["aerospace"]')
  off=$(home_with '[]')
  out=$(render_os darwin "$on" .chezmoiignore)
  lacks "$out" '^\.config/aerospace'
  has_line "$(render_os darwin "$off" .chezmoiignore)" '.config/aerospace/**'
  has_line "$(render_os linux "$on" .chezmoiignore)" '.config/aerospace/**'
}

# --- SSH sessions -----------------------------------------------------------

@test "over SSH, the ssh config and the window manager are not applied" {
  h=$(home_with '["aerospace"]')
  out=$(SSH_CLIENT='dummy 1 2' render_os darwin "$h" .chezmoiignore)
  has_line "$out" '.ssh/config'
  has_line "$out" '.config/aerospace/**'
  out=$(render_os darwin "$h" .chezmoiignore)
  lacks "$out" '^\.ssh/config$'
}

# --- fish -------------------------------------------------------------------

@test "fish: ~/.config.local.fish is sourced after everything else of the fork" {
  out=$(render_os darwin "$(home_with '[]')" dot_config/fish/config.fish.tmpl)
  local_line=$(grep -n 'source \$HOME/.config.local.fish' <<< "$out" | cut -d: -f1)
  aliases_line=$(grep -n 'source \$HOME/.config/fish/aliases.fish' <<< "$out" | cut -d: -f1)
  [ "$local_line" -gt "$aliases_line" ]
}

@test "fish: Tab is bound to fuzzy_complete in both vi modes" {
  for os in darwin linux; do
    out=$(render_os "$os" "$(home_with '[]')" dot_config/fish/config.fish.tmpl)
    grep -qE '^[[:space:]]*bind \\t fuzzy_complete$' <<< "$out"
    grep -qE '^[[:space:]]*bind -M insert \\t fuzzy_complete$' <<< "$out"
  done
}

@test "fish: Ctrl-T and Alt-Shift-C are fzf's widgets, with previews" {
  for os in darwin linux; do
    out=$(render_os "$os" "$(home_with '[]')" dot_config/fish/config.fish.tmpl)
    grep -qE '^[[:space:]]*bind alt-shift-c fzf-cd-widget$' <<< "$out"
    grep -qE '^[[:space:]]*bind -M insert alt-shift-c fzf-cd-widget$' <<< "$out"
    grep -q 'set -gx FZF_CTRL_T_OPTS' <<< "$out"
    grep -q 'set -gx FZF_ALT_C_OPTS' <<< "$out"
    lacks "$out" '__fzf_search_current_dir|__fzf_cd|FZF_DISABLE_KEYBINDINGS|bind \\ct'
  done
}

@test "fish: Ctrl-R and Up use the atuin search with the atuin module only" {
  on=$(render_os darwin "$(home_with '["atuin"]')" dot_config/fish/config.fish.tmpl)
  grep -q "bind ctrl-r '__atuin_fzf_search directory'" <<< "$on"
  grep -q "bind up '__atuin_fzf_up'" <<< "$on"
  off=$(render_os darwin "$(home_with '[]')" dot_config/fish/config.fish.tmpl)
  lacks "$off" '__atuin_fzf'
}

@test "fish: every private helper that is called has its function file" {
  local name missing=0 variables
  # Names that are `set` somewhere are variables, not functions.
  variables=$(grep -rhoE 'set( -[a-zA-Z]+)* __[a-z_]+' "$REPO_ROOT/dot_config/fish" | awk '{print $NF}')
  while IFS= read -r name; do
    grep -qxF "$name" <<< "$variables" && continue
    [ -f "$REPO_ROOT/dot_config/fish/functions/$name.fish" ] \
      || grep -rqE "^[[:space:]]*function $name( |$)" "$REPO_ROOT/dot_config/fish" \
      || {
        echo "no function named $name" >&2
        missing=1
      }
  done < <(grep -rhoE '\b(_fuzzy_complete|__jj|__atuin_fzf|__scrollback|_agent)_[a-z_]*[a-z]\b' \
    "$REPO_ROOT/dot_config/fish/functions" "$REPO_ROOT/dot_config/fish/conf.d" \
    "$REPO_ROOT/dot_config/fish/config.fish.tmpl" | sort -u)
  [ "$missing" = 0 ]
}

@test "fish: the fork's commands are shipped as functions" {
  local f
  for f in view fuzzy_complete ghcs ghce claudecommit claudepr claudebranch claudeissue review; do
    grep -qE "^function $f( |$)" "$REPO_ROOT/dot_config/fish/functions/$f.fish"
  done
}

@test "fish: the aliases v and skills are rendered" {
  out=$(render_os darwin "$(home_with '[]')" dot_config/fish/aliases.fish.tmpl)
  has_line "$out" 'alias v="view"'
  has_line "$out" 'alias skills="gh skill"'
}

# --- view -------------------------------------------------------------------

@test "view: every viewer it needs is in the packages of an install without modules" {
  out=$(render_os darwin "$(home_with '[]')" .chezmoiscripts/darwin/run_onchange_darwin-install-packages.sh.tmpl)
  local p
  for p in hexyl mcat fx ouch hl lnav duckdb; do
    has_line "$out" "brew \"$p\"" || {
      echo "missing viewer $p" >&2
      return 1
    }
  done
}

@test "view: the DuckDB extensions it needs are installed on apply" {
  script="$REPO_ROOT/.chezmoiscripts/run_after_install-duckdb-extensions.sh"
  grep -q 'INSTALL excel;' "$script"
  grep -q 'INSTALL sqlite;' "$script"
}

# --- jj ---------------------------------------------------------------------

@test "jj: every alias that runs a fish function ships that function" {
  config=$(render_os darwin "$(home_with '["git_advanced"]')" dot_config/jj/config.toml.tmpl)
  local fn n=0
  while IFS= read -r fn; do
    n=$((n + 1))
    grep -rqE "^function $fn( |$)" "$REPO_ROOT/dot_config/fish/functions" || {
      echo "jj alias calls missing function $fn" >&2
      return 1
    }
  done < <(sed -nE 's/.*"fish", "-c", "([A-Za-z0-9_-]+).*/\1/p' <<< "$config")
  [ "$n" -ge 10 ]
}

@test "jj: every revset alias the guard and the functions use is defined" {
  config=$(render_os darwin "$(home_with '["git_advanced"]')" dot_config/jj/config.toml.tmpl)
  local name n=0
  while IFS= read -r name; do
    n=$((n + 1))
    grep -q "^\"$name(" <<< "$config" || {
      echo "undefined revset alias $name" >&2
      return 1
    }
  done < <(grep -rhoE '\bmm_[a-z_]+\(' "$REPO_ROOT/dot_config/fish/functions" | tr -d '(' | sort -u)
  [ "$n" -gt 0 ]
}

@test "jj: it comes with the git_advanced module" {
  on=$(render_os darwin "$(home_with '["git_advanced"]')" .chezmoiscripts/darwin/run_onchange_darwin-install-packages.sh.tmpl)
  has_line "$on" 'brew "jj"'
}

# --- Rex --------------------------------------------------------------------

@test "rex: every script the config and the helpers name is shipped as executable" {
  local name
  for name in $(grep -oE 'scripts \.\. "[A-Za-z0-9_.-]+"' "$REPO_ROOT/dot_config/rex/init.lua" | cut -d'"' -f2 | sort -u); do
    [ -f "$REPO_ROOT/dot_config/rex/scripts/executable_$name" ] || [ -f "$REPO_ROOT/dot_config/rex/scripts/$name" ] || {
      echo "init.lua names missing script $name" >&2
      return 1
    }
  done
  for name in tab-pick agent-new; do
    grep -q "scripts .. \"$name\"" "$REPO_ROOT/dot_config/rex/init.lua"
    [ -f "$REPO_ROOT/dot_config/rex/scripts/executable_$name" ]
  done
  [ -f "$REPO_ROOT/dot_local/bin/executable_rex-agent" ]
  [ -f "$REPO_ROOT/dot_local/bin/executable_rex-session" ]
}

@test "rex: its files are applied without any module, on both systems" {
  h=$(home_with '[]')
  for os in darwin linux; do
    out=$(render_os "$os" "$h" .chezmoiignore)
    lacks "$out" '^(\.config/rex|\.local/bin)'
  done
}

@test "removed: apply deletes what zellij and the old Rex labels left behind" {
  out=$(render_os darwin "$(home_with '[]')" .chezmoiremove)
  local target
  for target in .config/zellij .local/bin/zellij .local/bin/zbash .local/share/cc-zellij \
    .config/rex/scripts/label-panes.lua Library/LaunchAgents/local.rex.label-panes.plist; do
    has_line "$out" "$target"
  done
}

# --- Claude Code, editors, upkeep -------------------------------------------

@test "claude: the instructions, scout agent, output style and statusline are shipped" {
  [ "$(cat "$REPO_ROOT/dot_claude/symlink_CLAUDE.md")" = '../.config/AGENTS.md' ]
  [ -f "$REPO_ROOT/dot_config/AGENTS.md.tmpl" ]
  grep -q '^name: scout$' "$REPO_ROOT/dot_claude/agents/scout.md"
  [ -s "$REPO_ROOT/dot_claude/output-styles/terse.md" ]
  [ -f "$REPO_ROOT/dot_claude/executable_statusline.sh" ]
}

@test "vscode: settings go to the directory each system reads" {
  h=$(home_with '["vscode"]')
  has_line "$(render_os darwin "$h" .chezmoiignore)" '.config/Code/**'
  has_line "$(render_os linux "$h" .chezmoiignore)" 'Library/Application Support/Code/**'
}

@test "upkeep: every apply upgrades nbdime and prek" {
  script="$REPO_ROOT/.chezmoiscripts/run_after_zzzzzz_upgrade-uv-tools.sh"
  grep -q '^for tool in nbdime prek; do$' "$script"
  grep -q 'uv tool upgrade "\$tool"' "$script"
  h=$(home_with '[]')
  for os in darwin linux; do
    out=$(render_os "$os" "$h" .chezmoiignore)
    lacks "$out" upgrade-uv-tools
  done
}
