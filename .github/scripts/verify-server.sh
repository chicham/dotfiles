#!/bin/sh
# Check an install made as the server replica: verify-server.sh
#
# The CI job installs with the module set of the author's machine plus
# claude_code, answers `remote = true`, and runs this after verify-install.sh.
# It checks what that install adds: the server-only prompt marker, the Claude
# Code settings, hooks and skills (read from the installer's own table, so the
# two cannot drift apart), and that the hooks and the guard run.
# The skill table and the retired list are read from the data chezmoi holds
# (.chezmoidata/claude.yaml), the file the installer renders from.
# Every check runs; the script exits 1 when any of them failed.

set -u

export PATH="$HOME/.local/bin:$PATH"
failures=0

check() {
  label="$1"
  shift
  if "$@"; then
    echo "ok: ${label}"
  else
    echo "FAILED: ${label}" >&2
    failures=$((failures + 1))
  fi
}

answers_are_the_replica() {
  chezmoi data --format=json | jq -e '.remote == true and (.modules | index("claude_code") != null)' > /dev/null
}

prompt_names_the_host() {
  [ -s "$HOME/.config/fish/conf.d/remote.fish" ] || return 1
  # shellcheck disable=SC2016 # fish expands $IS_REMOTE, not this shell
  [ "$(fish -c 'echo $IS_REMOTE')" = 1 ] || return 1
  # starship prints the hostname module only when IS_REMOTE is set.
  host=$(hostname)
  IS_REMOTE=1 starship module hostname | grep -qF "$host" || return 1
  [ -z "$(env -u IS_REMOTE starship module hostname)" ]
}

no_ssh_client_config() {
  [ ! -e "$HOME/.ssh/config" ]
}

# The service-account token file is read into fish's environment, and a missing
# file leaves it unset. The runner is disposable, so a dummy token is written.
op_token_comes_from_its_file() {
  file="$HOME/.config/op/service-account-token"
  [ ! -e "$file" ] || return 1
  # shellcheck disable=SC2016 # fish expands the variable, not this shell
  [ -z "$(fish -c 'echo $OP_SERVICE_ACCOUNT_TOKEN')" ] || return 1
  mkdir -p "$(dirname "$file")"
  (umask 077 && echo "dummy-token" > "$file")
  # shellcheck disable=SC2016
  got=$(fish -c 'echo $OP_SERVICE_ACCOUNT_TOKEN')
  rm -f "$file"
  [ "$got" = dummy-token ]
}

# A server has op installed and no 1Password account: init skips the signing
# key, which a service account could not read from the Personal vault anyway.
init_with_signed_out_op() {
  command -v op > /dev/null 2>&1 || {
    echo "op is not installed, so the signed-out case is not exercised" >&2
    return 1
  }
  ! op whoami > /dev/null 2>&1 || {
    echo "op is signed in here, so the signed-out case is not exercised" >&2
    return 1
  }
  chezmoi init --promptDefaults > /dev/null
}

atuin_is_wired_into_claude() {
  for event in PreToolUse PostToolUse PostToolUseFailure; do
    jq -e --arg e "$event" '[.hooks[$e][].hooks[].command] | any(endswith("atuin hook claude-code"))' "$HOME/.claude/settings.json" > /dev/null || {
      echo "settings.json has no atuin hook for ${event}" >&2
      return 1
    }
  done
  jq -e '.mcpServers.atuin.args == ["mcp"]' "$HOME/.claude.json" > /dev/null
}

release_tools_run() {
  chezmoi data --format=json | jq -r '.linuxTools[] | [.name, .version] | @tsv' | while IFS="$(printf '\t')" read -r name version; do
    "$HOME/.local/bin/$name" --version 2>&1 | grep -qF "$version" || {
      echo "$name is not at $version" >&2
      exit 1
    }
  done || return 1
  # bats-core is built from its source tree, so it is not a linuxTools row.
  "$HOME/.local/bin/bats" --version 2>&1 | grep -qF 1.14 || {
    echo "bats is not at 1.14" >&2
    return 1
  }
}

parity_lists_everything() {
  out=$(fish -c dotfiles_parity) || return 1
  for want in "tool jj present" "tool claude present" "skill jj both" "skill org model-only" "mcp atuin"; do
    printf '%s\n' "$out" | grep -qxF "$want" || {
      echo "dotfiles_parity lacks: ${want}" >&2
      return 1
    }
  done
}

claude_runs() {
  claude --version
}

settings_list_the_hooks() {
  jq -e . "$HOME/.claude/settings.json" > /dev/null || return 1
  for hook in jj-graph-post.sh jj-stop-check.sh; do
    jq -e --arg h "$hook" '[.hooks[][].hooks[].command] | any(contains($h))' "$HOME/.claude/settings.json" > /dev/null || {
      echo "settings.json does not run ${hook}" >&2
      return 1
    }
  done
}

hooks_run() {
  for hook in jj-graph-post.sh jj-stop-check.sh; do
    [ -x "$HOME/.claude/hooks/${hook}" ] || {
      echo "${hook} is missing or not executable" >&2
      return 1
    }
    echo '{}' | bash "$HOME/.claude/hooks/${hook}" || {
      echo "${hook} failed on an empty event" >&2
      return 1
    }
  done
}

# The guard must allow a rooted jj command and block one without -R: a guard
# that never blocks would pass the first alone.
guard_allows_and_blocks() {
  fish_cmd=$(jq -r '[.hooks.PreToolUse[].hooks[].command | select(contains("jj-megamerge-guard"))][0]' "$HOME/.claude/settings.json")
  [ -n "$fish_cmd" ] || return 1
  allowed='{"tool_name":"Bash","tool_input":{"command":"jj -R /tmp/x log"}}'
  blocked='{"tool_name":"Bash","tool_input":{"command":"jj new main"}}'
  printf '%s' "$allowed" | sh -c "$fish_cmd" > /dev/null 2>&1 || {
    echo "the guard blocked a rooted jj command" >&2
    return 1
  }
  printf '%s' "$blocked" | sh -c "$fish_cmd" > /dev/null 2>&1 && {
    echo "the guard allowed a jj command without -R" >&2
    return 1
  }
  return 0
}

# The rows of the table: repo|skill|pin|flag.
skill_rows() {
  chezmoi data --format=json | jq -r '.claudeSkills[] | [.repo, .skill, .pin, .flag] | join("|")'
}

skills_are_installed_with_their_flags() {
  rows=$(skill_rows)
  [ "$(printf '%s\n' "$rows" | wc -l)" -ge 16 ] || {
    echo "fewer than 16 skills in the installer" >&2
    return 1
  }
  bad=0
  while IFS='|' read -r repo skill pin flag; do
    row="$repo|$skill|$pin|$flag"
    skill=${skill%%/*}
    file="$HOME/.claude/skills/${skill}/SKILL.md"
    if [ ! -f "$file" ]; then
      echo "${skill} is not installed" >&2
      bad=1
      continue
    fi
    [ "$(cat "$HOME/.claude/skills/${skill}/.dotfiles-pin" 2> /dev/null)" = "$row" ] || {
      echo "${skill} is not at the pin of the table" >&2
      bad=1
    }
    case "$flag" in
      model-only) want='user-invocable: false' ;;
      user-only) want='disable-model-invocation: true' ;;
      *) want='' ;;
    esac
    if [ -n "$want" ] && ! grep -qxF "$want" "$file"; then
      echo "${skill} lacks '${want}'" >&2
      bad=1
    fi
  done << ROWS
$rows
ROWS
  return $bad
}

# The retired list of the table; the job seeds some of them before the install,
# so a prune that does nothing fails here.
removed_skills_are_absent() {
  retired=$(chezmoi data --format=json | jq -r '.retiredSkills[]')
  [ "$(printf '%s\n' "$retired" | wc -l)" -ge 30 ] || {
    echo "the retired list is missing or short" >&2
    return 1
  }
  bad=0
  for skill in $retired; do
    if [ -e "$HOME/.claude/skills/${skill}" ]; then
      echo "${skill} should have been removed" >&2
      bad=1
    fi
  done
  return $bad
}

# The seeded settings.json held a key and a hook of the user's own: the merge
# keeps both next to the managed ones.
settings_merge_kept_the_users_keys() {
  jq -e '.seededKey == "kept"' "$HOME/.claude/settings.json" > /dev/null || {
    echo "a key of the existing settings.json was lost" >&2
    return 1
  }
  jq -e '[.hooks[][].hooks[].command] | any(contains("seeded-user-hook"))' "$HOME/.claude/settings.json" > /dev/null || {
    echo "a hook of the existing settings.json was lost" >&2
    return 1
  }
}

# Hooks fail open, so a command that does not resolve is silent: every hook
# command of the rendered settings.json must start an executable that exists.
every_hook_command_resolves() {
  bad=0
  for cmd in $(jq -r '[.hooks[][].hooks[].command] | .[]' "$HOME/.claude/settings.json" | awk '{print ($1 == "bash" || $1 == "sh") ? $2 : $1}' | sort -u); do
    case "$cmd" in
      */seeded-user-hook*) continue ;;
      /*) [ -e "$cmd" ] || {
        echo "hook command ${cmd} does not exist" >&2
        bad=1
      } ;;
      *) command -v "$cmd" > /dev/null 2>&1 || {
        echo "hook command ${cmd} is not on PATH" >&2
        bad=1
      } ;;
    esac
  done
  return $bad
}

# What a session does all day, with the empty signing key of a server.
session_actions_work() {
  scratch=$(mktemp -d)
  (
    cd "$scratch" || exit 1
    git init -q . && git commit -q --allow-empty -m "smoke" || exit 1
    jj git init --colocate > /dev/null 2>&1 || exit 1
    jj describe -m "smoke" > /dev/null 2>&1 && jj new > /dev/null 2>&1
  )
  rc=$?
  rm -rf "$scratch"
  return $rc
}

check "the answers are the server replica's: remote and claude_code" answers_are_the_replica
check "the prompt names the host only when IS_REMOTE is set" prompt_names_the_host
check "no ssh client config on a remote server" no_ssh_client_config
check "chezmoi init still works with op installed and signed out" init_with_signed_out_op
check "op reads its service-account token from the file, and only then" op_token_comes_from_its_file
check "atuin's Claude hooks and MCP server are registered" atuin_is_wired_into_claude
check "the release tools of the table run at their version" release_tools_run
check "dotfiles_parity runs and lists every tool, skill, hook and MCP server" parity_lists_everything
check "claude runs" claude_runs
check "settings.json parses and runs both jj hooks" settings_list_the_hooks
check "both hooks run on an empty event" hooks_run
check "the guard allows a rooted jj command and blocks one without -R" guard_allows_and_blocks
check "every skill of the installer is installed with its flag" skills_are_installed_with_their_flags
check "the retired skills are gone" removed_skills_are_absent
check "the settings merge kept the user's own key and hook" settings_merge_kept_the_users_keys
check "every hook command resolves to something that runs" every_hook_command_resolves
check "git commit and jj describe work with the server's empty signing key" session_actions_work

if [ "$failures" -ne 0 ]; then
  echo "${failures} check(s) failed" >&2
  exit 1
fi
