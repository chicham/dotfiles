#!/usr/bin/env bats
# Every template renders for macOS and Linux, with no module and with all of
# them, and every config file or script (rendered or plain) parses.
#
# The templates are rendered once for the whole file, without network.
# .chezmoi.toml.tmpl and .chezmoiexternal.toml.tmpl have their own tests.

setup_file() {
  load 'helpers/setup'
  export RENDERED="$BATS_FILE_TMPDIR/rendered"
  export RENDER_ERRORS="$BATS_FILE_TMPDIR/render-errors"
  : > "$RENDER_ERRORS"
  local os set modules h tmpl rel out
  for set in none all; do
    modules='[]'
    [ "$set" = none ] || modules=$(all_modules_json)
    h=$(mk_fake_home "$BATS_FILE_TMPDIR/home-$set")
    seed_chezmoi_config "$h" "$(jq -nc --argjson m "$modules" '{modules:$m}')"
    for os in darwin linux; do
      while IFS= read -r tmpl; do
        rel=${tmpl#"$REPO_ROOT"/}
        out="$RENDERED/$os-$set/${rel%.tmpl}"
        mkdir -p "$(dirname "$out")"
        render_os "$os" "$h" "$tmpl" \
          > "$out" 2> "$BATS_FILE_TMPDIR/err" || printf '%s (%s, %s modules): %s\n' \
            "$rel" "$os" "$set" "$(cat "$BATS_FILE_TMPDIR/err")" >> "$RENDER_ERRORS"
      done < <(source_files -name '*.tmpl' \
        -not -name '.chezmoi.toml.tmpl' -not -name '.chezmoiexternal.toml.tmpl' \
        -not -path "$REPO_ROOT/.chezmoitemplates/*")
    done
  done
}

setup() {
  load 'helpers/setup'
}

# source_files [find tests] — every file of the checkout that belongs to the
# source: VCS and agent directories and the tests are left out.
source_files() {
  find "$REPO_ROOT" \( -name .git -o -name .jj -o -name .workspaces \
    -o -name .claude -o -path "$REPO_ROOT/tests" \) -prune -o -type f "$@" -print
}

# candidates — the plain files and every rendered one.
# Files in .chezmoitemplates and modify_ templates (chezmoi:modify-template) are
# templates without the .tmpl suffix: chezmoi renders them, so only their output
# has to parse.
candidates() {
  source_files -not -name '*.tmpl' -not -path '*/.chezmoitemplates/*' \
    | while IFS= read -r f; do grep -q 'chezmoi:modify-template' "$f" || printf '%s\n' "$f"; done
  find "$RENDERED" -type f -size +0
}

# check_each COMMAND... — read paths on stdin, run COMMAND on each, report every
# failure, and fail when there was one or no path at all.
check_each() {
  local f n=0 bad=0
  while IFS= read -r f; do
    n=$((n + 1))
    if ! "$@" "$f" < /dev/null > "$BATS_TEST_TMPDIR/out" 2>&1; then
      printf '%s:\n%s\n' "$f" "$(cat "$BATS_TEST_TMPDIR/out")" >&2
      bad=1
    fi
  done
  [ "$n" -gt 0 ] || {
    echo "no file to check" >&2
    return 1
  }
  [ "$bad" = 0 ]
}

# with_shebang REGEX — the candidates whose first line matches REGEX.
with_shebang() {
  local f line
  candidates | while IFS= read -r f; do
    line=
    IFS= read -r line 2> /dev/null < "$f" || true
    if [[ $line =~ $1 ]]; then printf '%s\n' "$f"; fi
  done
}

parse_toml() {
  HOME="$BATS_FILE_TMPDIR/home-none" XDG_CONFIG_HOME="$BATS_FILE_TMPDIR/home-none/.config" \
    chezmoi execute-template --with-stdin '{{ .chezmoi.stdin | fromToml | len }}' < "$1"
}
parse_json() { jq empty "$1"; }
parse_yaml() { yq '.' "$1"; }
parse_gitconfig() { git config --file "$1" --list; }

@test "every template renders for macOS and Linux" {
  [ -n "$(find "$RENDERED" -type f -size +0)" ]
  if [ -s "$RENDER_ERRORS" ]; then
    cat "$RENDER_ERRORS" >&2
    return 1
  fi
}

@test "no rendered template keeps a template directive" {
  run grep -rnE '(\{\{|^[[:space:]]*(#|--|//) \[\[)[[:space:]-]*(if|else|end|range|with|define|block|template)\b' "$RENDERED"
  [ "$status" -eq 1 ] || {
    printf '%s\n' "$output" >&2
    return 1
  }
}

@test "every bash script parses" {
  with_shebang '^#!.*[/ ]bash' | check_each bash -n
}

@test "every POSIX sh script parses" {
  with_shebang '^#!(/usr)?/bin/(env )?sh( |$)' | check_each sh -n
}

@test "every fish file parses" {
  command -v fish > /dev/null || skip "fish is not installed"
  { candidates | grep -E '\.fish$'; with_shebang '^#!.*fish'; } | sort -u \
    | check_each fish --no-config --no-execute
}

@test "every TOML file parses" {
  candidates | grep -E '\.toml$' | check_each parse_toml
}

@test "every JSON file parses" {
  candidates | grep -E '\.json$' | check_each parse_json
}

@test "every YAML file parses" {
  candidates | grep -E '\.ya?ml$' | check_each parse_yaml
}

@test "every rendered gitconfig parses" {
  find "$RENDERED" -type f -name dot_gitconfig | check_each parse_gitconfig
}

@test "every Lua file compiles" {
  command -v nvim > /dev/null || skip "nvim is not installed"
  local script="$BATS_TEST_TMPDIR/compile.lua"
  printf 'local ok, err = loadfile(arg[1])\nif not ok then print(err) os.exit(1) end\n' > "$script"
  candidates | grep -E '\.lua$' | check_each nvim --headless -u NONE -i NONE -l "$script"
}
