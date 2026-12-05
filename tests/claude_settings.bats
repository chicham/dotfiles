#!/usr/bin/env bats
# ~/.claude/settings.json is shared with Claude Code, which rewrites it in
# place, and with tools that add their own hooks (rex skill setup, atuin
# setup). dot_claude/modify_settings.json merges only the managed keys; these
# tests pin what it replaces, what it merges and what it must leave alone.

setup() {
  load 'helpers/setup'
  H=$(mk_fake_home)
  seed_chezmoi_config "$H" '{"modules":[]}'
  S="$H/.claude/settings.json"
  mkdir -p "$H/.claude"
}

apply_settings() { chezmoi_apply "$H" "$S"; }

@test "a fresh machine gets the managed settings with paths under its own home" {
  apply_settings
  jq -e '.model and .outputStyle and .permissions and .enabledPlugins' "$S"
  jq -e --arg h "$H" '.statusLine.command == "bash \($h)/.claude/statusline.sh"' "$S"
  jq -e --arg h "$H" '[.hooks.Stop[].hooks[].command] == ["bash \($h)/.claude/hooks/jj-stop-check.sh"]' "$S"
  ! grep -q '/Users/hicham' "$S"
}

@test "state Claude Code writes and hooks other tools add are kept" {
  cat > "$S" << 'EOF'
{
  "autoMode": {"x": 1},
  "feedbackSurveyState": {"y": 2},
  "model": "haiku",
  "hooks": {
    "SessionStart": [{"hooks": [{"type": "command", "command": "rex __internal session-start --agent claude"}]}],
    "PreToolUse": [{"matcher": "Bash", "hooks": [{"type": "command", "command": "other-tool hook claude-code"}]}]
  }
}
EOF
  apply_settings
  jq -e '.autoMode.x == 1 and .feedbackSurveyState.y == 2' "$S"
  jq -e '.model != "haiku"' "$S"
  jq -e '[.hooks.SessionStart[].hooks[].command] | any(startswith("rex __internal"))' "$S"
  jq -e '[.hooks.PreToolUse[].hooks[].command] | any(. == "other-tool hook claude-code")' "$S"
}

@test "a managed hook at an old path is replaced, not run twice" {
  cat > "$S" << 'EOF'
{"hooks": {"Stop": [{"hooks": [{"type": "command", "command": "bash /old/home/.claude/hooks/jj-stop-check.sh"}]}]}}
EOF
  apply_settings
  jq -e '[.hooks.Stop[].hooks[].command] | length == 1' "$S"
  ! grep -q '/old/home' "$S"
}

@test "a plugin enabled on this machine only stays enabled" {
  printf '{"enabledPlugins": {"local-only@somewhere": true}}\n' > "$S"
  apply_settings
  jq -e '.enabledPlugins["local-only@somewhere"] == true' "$S"
  jq -e '.enabledPlugins | length > 1' "$S"
}

@test "applying twice leaves the file unchanged" {
  apply_settings
  cp "$S" "$BATS_TEST_TMPDIR/first.json"
  apply_settings
  cmp "$BATS_TEST_TMPDIR/first.json" "$S"
}
