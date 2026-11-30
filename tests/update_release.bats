#!/usr/bin/env bats
# The update command of the rendered config.

setup() {
  load 'helpers/setup'

  fake_bin="$BATS_TEST_TMPDIR/fake-bin"
  mkdir -p "$fake_bin"
  cat > "$fake_bin/gh" << 'EOF'
#!/bin/sh
exit 0
EOF
  chmod +x "$fake_bin/gh"

  H=$(mk_fake_home)
  rendered=$(env PATH="$fake_bin:$PATH" XDG_CONFIG_HOME="$H/.config" HOME="$H" \
    chezmoi execute-template \
    --source "$REPO_ROOT" --destination "$H" \
    --init \
    --promptString "email=t@example.com" \
    --promptMultichoice "modules=editor" \
    < "$REPO_ROOT/.chezmoi.toml.tmpl")

  UPDATE_CMD=$(printf '%s\n' "$rendered" | python3 -c '
import sys, tomllib
print(tomllib.loads(sys.stdin.read())["update"]["command"])')
  UPDATE_SCRIPT=$(printf '%s\n' "$rendered" | python3 -c '
import sys, tomllib
print(tomllib.loads(sys.stdin.read())["update"]["args"][1])')

}

@test "the rendered config sets the update command" {
  [ "$UPDATE_CMD" = "sh" ]
  [ -n "$UPDATE_SCRIPT" ]
}
