#!/usr/bin/env bats
# conf.d/rex_label.fish: pane labels per directory, with `rex` stubbed.

HOOK="$BATS_TEST_DIRNAME/../dot_config/fish/conf.d/rex_label.fish"

setup() {
  tmp=$(cd "$(mktemp -d)" && pwd -P)
  mkdir -p "$tmp/bin" "$tmp/home" "$tmp/plain" "$tmp/repo/.git" "$tmp/repo/src" \
    "$tmp/repo/.workspaces/arm/.jj/working_copy"
  touch "$tmp/repo/.workspaces/arm/.jj/working_copy/checkout"
  cat > "$tmp/bin/rex" << 'EOF'
#!/bin/sh
printf '%s\n' "$*" >>"$REX_LOG"
EOF
  chmod +x "$tmp/bin/rex"
  export REX_LOG="$tmp/rex.log" REX_BLOCK=block:test HOME="$tmp/home" PATH="$tmp/bin:$PATH"
}

teardown() { rm -rf "$tmp"; }

# hook SCRIPT: source the hook in an interactive fish started in $tmp/plain.
hook() {
  cd "$tmp/plain" || return 99
  fish --no-config -i -c "source '$HOOK'; $1"
}

labels() { awk '{print $NF}' "$REX_LOG" | tr '\n' ' '; }

@test "labels the pane at startup and on each project change" {
  run hook "cd '$tmp/repo'; cd src; cd '$tmp/repo/.workspaces/arm'; cd '$tmp/home'"
  [ "$status" -eq 0 ]
  [ "$(labels)" = "plain repo repo:arm ~ " ]
}

@test "targets this pane without starting a server" {
  run hook true
  [ "$(cat "$REX_LOG")" = "block rename --autostart=false --timeout 1s block:test plain" ]
}

@test "does nothing outside a Rex pane" {
  unset REX_BLOCK
  run hook "cd '$tmp/repo'"
  [ "$status" -eq 0 ]
  [ ! -e "$REX_LOG" ]
}
