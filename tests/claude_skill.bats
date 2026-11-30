#!/usr/bin/env bats
# The artefiles Claude Code skill loads (front matter), names only repository
# files that exist, and stays in the repository: chezmoi does not install it.

setup() {
  load 'helpers/setup'
  SKILL_DIR="$REPO_ROOT/.claude/skills/artefiles"
  SKILL="$SKILL_DIR/SKILL.md"
}

@test "chezmoi does not install the skill into the home directory" {
  H=$(mk_fake_home)
  seed_chezmoi_config "$H" '{"modules":[]}'
  run chezmoi_managed "$H"
  [ "$status" -eq 0 ]
  [[ "$output" != *".claude/skills"* ]]
}
