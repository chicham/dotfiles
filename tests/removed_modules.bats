#!/usr/bin/env bats
# The agent_skills module is gone: no config, script, prompt choice or doc
# refers to it, apart from the line of .chezmoi.toml.tmpl that drops it from a
# stored module list.

setup() {
  load 'helpers/setup'
  load 'helpers/assertions'
}

@test "the init prompt does not offer agent_skills" {
  prompt=$(prompt_module_names)
  [ -n "$prompt" ]
  if printf '%s\n' "$prompt" | grep -qx 'agent_skills'; then return 1; fi
}

@test "the agent_skills files are gone" {
  for f in .chezmoidata/agent_skills.yaml \
    .chezmoiscripts/run_zzz_install-agent-skills.sh.tmpl; do
    assert_file_absent "$REPO_ROOT/$f"
  done
}

@test "agent_skills is named only where a stored list drops it" {
  run grep -rIliE 'agent[_-]skills' "$REPO_ROOT" \
    --exclude-dir=.git --exclude-dir=.jj --exclude-dir=.workspaces \
    --exclude-dir=.claude --exclude-dir=tests --exclude=CHANGELOG.md \
    --exclude=CHANGELOG-fork.md --exclude=.review.org --exclude=.nvim-state.org \
    --exclude=run_after_install-claude-skills.sh
  [ "$(printf '%s\n' "$output" | sed "s#^$REPO_ROOT/##")" = .chezmoi.toml.tmpl ]
}

@test "a stored list with agent_skills applies cleanly" {
  H=$(mk_fake_home)
  seed_chezmoi_config "$H" '{"modules":["agent_skills","atuin"]}'
  chezmoi_apply "$H"
  assert_file_exists "$H/.config/atuin"
}
