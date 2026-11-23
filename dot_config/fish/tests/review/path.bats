#!/usr/bin/env bats
# `review PATH` / `review -w PATH`: a path to a workspace (or any directory in
# it) reviews that workspace's arm. Real throwaway jj repos, nvim and gh stubbed.

FISH_DIR=${FISH_DIR:-$(cd "$BATS_TEST_DIRNAME/../.." && pwd)}
FISH=$(command -v fish)

setup() {
  tmp=$(cd "$(mktemp -d)" && pwd -P)
  mkdir "$tmp/bin" "$tmp/plain"
  cat > "$tmp/jj.toml" << 'EOF'
[user]
name = "t"
email = "t@example.com"
[revset-aliases]
'chain(x)' = 'main..x'
EOF
  export JJ_CONFIG="$tmp/jj.toml"
  # nvim stub: logs its cwd and the last argument (the +Difft command).
  cat > "$tmp/bin/nvim" << 'EOF'
#!/bin/sh
for a; do last=$a; done
printf '%s\t%s\n' "$(pwd -P)" "$last" >>"$NVIM_LOG"
EOF
  cat > "$tmp/bin/gh" << 'EOF'
#!/bin/sh
printf '%s\n' "$*" >>"$GH_LOG"
exit 1
EOF
  chmod +x "$tmp/bin/nvim" "$tmp/bin/gh"
  export NVIM_LOG="$tmp/nvim.log" GH_LOG="$tmp/gh.log"
  export PATH="$tmp/bin:$PATH"

  repo="$tmp/repo"
  jj git init "$repo" > /dev/null 2>&1
  echo base > "$repo/base.txt"
  jj -R "$repo" commit -m base > /dev/null 2>&1
  jj -R "$repo" bookmark create main -r @- > /dev/null 2>&1
  jj -R "$repo" bookmark create feature/x -r @- > /dev/null 2>&1
  echo mine > "$repo/mine.txt"
  jj -R "$repo" status > /dev/null

  jj -R "$repo" workspace add --name other -r main "$tmp/other-ws" > /dev/null 2>&1
  echo other > "$tmp/other-ws/other.txt"
  mkdir -p "$tmp/other-ws/sub/deep"
  jj -R "$tmp/other-ws" status > /dev/null

  jj -R "$repo" workspace add --name team/x -r main "$tmp/slash-ws" > /dev/null 2>&1
  echo slash > "$tmp/slash-ws/slash.txt"
  jj -R "$tmp/slash-ws" status > /dev/null

  jj -R "$repo" workspace add --name spaced -r main "$tmp/my ws" > /dev/null 2>&1
  echo spaced > "$tmp/my ws/spaced.txt"
  jj -R "$tmp/my ws" status > /dev/null

  jj -R "$repo" workspace add --name empty -r main "$tmp/empty-ws" > /dev/null 2>&1
}

teardown() { rm -rf "$tmp"; }

# rv CWD ARGS...: run `review ARGS` from CWD; prints "AFTER=<cwd>" and keeps
# review's exit code.
rv() {
  local cwd=$1
  shift
  cd "$cwd" || return 99
  "$FISH" --no-config -c '
    set -p fish_function_path $argv[1]
    review $argv[2..]
    set -l c $status
    echo "AFTER=$PWD"
    exit $c' "$FISH_DIR/functions" "$@"
}

nvim_cwd() { cut -f1 "$NVIM_LOG"; }
nvim_arg() { cut -f2 "$NVIM_LOG"; }

# 1. PATH and -w PATH review that workspace's arm.

@test "positional path: nvim starts in the workspace root on chain(@)" {
  run rv "$repo" "$tmp/other-ws"
  [ "$status" -eq 0 ]
  [ "$(nvim_cwd)" = "$tmp/other-ws" ]
  [ "$(nvim_arg)" = "+Difft chain(@)" ]
}

@test "-w path: same as the positional path" {
  run rv "$repo" -w "$tmp/other-ws"
  [ "$status" -eq 0 ]
  [ "$(nvim_cwd)" = "$tmp/other-ws" ]
  [ "$(nvim_arg)" = "+Difft chain(@)" ]
}

# 2. What counts as a path.

@test "relative paths: ./x, ../x and ." {
  run rv "$tmp" ./other-ws
  [ "$status" -eq 0 ]
  [ "$(nvim_cwd)" = "$tmp/other-ws" ]
  : > "$NVIM_LOG"
  run rv "$repo" ../other-ws
  [ "$status" -eq 0 ]
  [ "$(nvim_cwd)" = "$tmp/other-ws" ]
  : > "$NVIM_LOG"
  run rv "$tmp/other-ws" .
  [ "$status" -eq 0 ]
  [ "$(nvim_cwd)" = "$tmp/other-ws" ]
}

@test "a bare relative path with a slash is a path when it is a directory" {
  run rv "$tmp" other-ws/sub
  [ "$status" -eq 0 ]
  [ "$(nvim_cwd)" = "$tmp/other-ws" ]
}

@test "a literal quoted ~/ path is expanded, for TARGET and for -w" {
  HOME="$tmp" run rv "$repo" '~/other-ws'
  [ "$status" -eq 0 ]
  [ "$(nvim_cwd)" = "$tmp/other-ws" ]
  : > "$NVIM_LOG"
  HOME="$tmp" run rv "$repo" -w '~/other-ws'
  [ "$status" -eq 0 ]
  [ "$(nvim_cwd)" = "$tmp/other-ws" ]
}

@test "revsets stay revsets: main..@, ..@, ::@, bookmark with a slash, @-" {
  for r in 'main..@' '..@' '::@' 'feature/x' '@-'; do
    : > "$NVIM_LOG"
    run rv "$repo" "$r"
    [ "$status" -eq 0 ] || {
      echo "$r: $output"
      false
    }
    [ "$(nvim_cwd)" = "$repo" ]
    [ "$(nvim_arg)" = "+Difft $r" ]
  done
}

@test "a positional that is not a directory stays a revset (and fails as one)" {
  run rv "$repo" ./nope
  [ "$status" -eq 1 ]
  [ ! -s "$NVIM_LOG" ]
}

@test "-w with a bare name resolves the workspace name" {
  run rv "$repo" -w other
  [ "$status" -eq 0 ]
  [ "$(nvim_cwd)" = "$tmp/other-ws" ]
}

@test "-w with a real workspace name containing a slash keeps working" {
  run rv "$repo" -w team/x
  [ "$status" -eq 0 ]
  [ "$(nvim_cwd)" = "$tmp/slash-ws" ]
}

@test "-w with a path that does not exist is an error" {
  run rv "$repo" -w ./nope
  [ "$status" -eq 1 ]
  [[ "$output" == *"review: "* ]]
  [ ! -s "$NVIM_LOG" ]
}

# 3. -r, -p, PRs and usage errors keep their meaning.

@test "-r never treats TARGET as a path" {
  run rv "$tmp" -r ./other-ws
  [ "$status" -eq 1 ]
  [ ! -s "$NVIM_LOG" ]
}

@test "-p never treats TARGET as a path" {
  run rv "$repo" -p ./other-ws
  [ "$status" -eq 1 ]
  [ "$(cat "$GH_LOG")" = "pr view ./other-ws --json number,headRefOid,baseRefName,isCrossRepository -q [.number, .headRefOid, .baseRefName, .isCrossRepository] | @tsv" ]
  [ ! -s "$NVIM_LOG" ]
}

@test "PR URL and digits still mean a PR" {
  run rv "$repo" https://github.com/o/r/pull/3
  [ "$status" -eq 1 ]
  [[ "$(head -n1 "$GH_LOG")" == "pr view https://github.com/o/r/pull/3 "* ]]
  : > "$GH_LOG"
  run rv "$repo" 12
  [ "$status" -eq 1 ]
  [[ "$(head -n1 "$GH_LOG")" == "pr view 12 "* ]]
}

@test "-w with a TARGET is still a usage error" {
  run rv "$repo" -w other ./other-ws
  [ "$status" -eq 2 ]
  [[ "$output" == *"-w takes no TARGET"* ]]
}

# 4. Any cwd, including outside a jj repo.

@test "works from a directory that is not a jj repo" {
  run rv "$tmp/plain" "$tmp/other-ws"
  [ "$status" -eq 0 ]
  [ "$(nvim_cwd)" = "$tmp/other-ws" ]
  : > "$NVIM_LOG"
  run rv "$tmp/plain" -w "$tmp/other-ws"
  [ "$status" -eq 0 ]
  [ "$(nvim_cwd)" = "$tmp/other-ws" ]
}

@test "a plain revset outside a jj repo still fails with the jj-repo message" {
  run rv "$tmp/plain" '@-'
  [ "$status" -eq 1 ]
  [[ "$output" == *"review: not inside a jj repo"* ]]
}

# 5. Subdirectories, spaces, bad paths.

@test "a subdirectory of a workspace resolves to its root" {
  run rv "$tmp/plain" "$tmp/other-ws/sub/deep"
  [ "$status" -eq 0 ]
  [ "$(nvim_cwd)" = "$tmp/other-ws" ]
  : > "$NVIM_LOG"
  run rv "$tmp/plain" -w "$tmp/other-ws/sub"
  [ "$status" -eq 0 ]
  [ "$(nvim_cwd)" = "$tmp/other-ws" ]
}

@test "paths with spaces work" {
  run rv "$tmp/plain" "$tmp/my ws"
  [ "$status" -eq 0 ]
  [ "$(nvim_cwd)" = "$tmp/my ws" ]
  : > "$NVIM_LOG"
  run rv "$tmp/plain" -w "$tmp/my ws"
  [ "$status" -eq 0 ]
  [ "$(nvim_cwd)" = "$tmp/my ws" ]
}

@test "a directory that is not in a jj repo: review: ... on stderr, status 1" {
  run rv "$tmp/repo" "$tmp/plain"
  [ "$status" -eq 1 ]
  [[ "$output" == *"review: "* ]]
  [ ! -s "$NVIM_LOG" ]
  run rv "$tmp/repo" -w "$tmp/plain"
  [ "$status" -eq 1 ]
  [[ "$output" == *"review: "* ]]
}

@test "a missing path: review: ... on stderr, status 1" {
  run rv "$repo" -w "$tmp/missing"
  [ "$status" -eq 1 ]
  [[ "$output" == *"review: "* ]]
}

# 6. The caller's cwd comes back on every exit path.

@test "cwd is restored after success" {
  run rv "$tmp/plain" "$tmp/other-ws"
  [[ "$output" == *"AFTER=$tmp/plain"* ]]
}

@test "cwd is restored after each failure" {
  run rv "$tmp/plain" "$tmp/empty-ws" # nothing to review
  [ "$status" -eq 1 ]
  [[ "$output" == *"AFTER=$tmp/plain"* ]]
  run rv "$tmp/plain" -w "$tmp/missing"
  [ "$status" -eq 1 ]
  [[ "$output" == *"AFTER=$tmp/plain"* ]]
  run rv "$repo" "$tmp/plain" # not a jj repo
  [ "$status" -eq 1 ]
  [[ "$output" == *"AFTER=$repo"* ]]
  run rv "$repo" -w other
  [[ "$output" == *"AFTER=$repo"* ]]
}

# Help and completions.

@test "help documents PATH" {
  run rv "$tmp" --help
  [ "$status" -eq 0 ]
  [[ "$output" == *"PATH"* ]]
}

@test "completion offers directories for a path-like word" {
  mkdir "$tmp/plain/adir"
  cd "$tmp/plain"
  run "$FISH" --no-config -c '
    set -p fish_function_path $argv[1]/functions
    set -p fish_complete_path $argv[1]/completions
    complete -C "review ./a"' "$FISH_DIR"
  [[ "$output" == *"./adir/"* ]]
}
