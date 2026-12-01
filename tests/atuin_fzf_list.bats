#!/usr/bin/env bats
# atuin searches the whole history on every keystroke; fzf only displays the result.

@test "the picker re-queries atuin when the query changes" {
  f="$BATS_TEST_DIRNAME/../dot_config/fish/functions/__atuin_fzf_search.fish"
  grep -q -- '--disabled' "$f"
  grep -q 'change:reload' "$f"
}

# Runs the list script with an atuin that prints its arguments.
atuin_args() {
  mkdir -p "$BATS_TEST_TMPDIR/bin"
  printf '#!/bin/sh\necho "$*" >&2\n' > "$BATS_TEST_TMPDIR/bin/atuin"
  chmod +x "$BATS_TEST_TMPDIR/bin/atuin"
  sed 's|2> /dev/null|2> "$ATUIN_ARGS"|' \
    "$BATS_TEST_DIRNAME/../dot_config/fish/scripts/executable_atuin_fzf_list.sh" > "$BATS_TEST_TMPDIR/list.sh"
  ATUIN_ARGS="$BATS_TEST_TMPDIR/args" PATH="$BATS_TEST_TMPDIR/bin:$PATH" \
    bash "$BATS_TEST_TMPDIR/list.sh" "$@"
  cat "$BATS_TEST_TMPDIR/args"
}

@test "the picker passes its search mode to every reload" {
  f="$BATS_TEST_DIRNAME/../dot_config/fish/functions/__atuin_fzf_search.fish"
  [ "$(grep -c 'reload:$script {q} $filter_mode $search_mode"' "$f")" -eq 2 ]
}

@test "an empty prefix search loads the newest rows only" {
  [[ "$(atuin_args "" global prefix)" == *"--search-mode prefix --limit 5000 --"* ]]
}

@test "a typed prefix searches the whole history" {
  out=$(atuin_args git global prefix)
  [[ "$out" == *"--search-mode prefix -- git"* ]]
  [[ "$out" != *--limit* ]]
}

@test "without a search mode atuin keeps its own, uncapped" {
  out=$(atuin_args "" directory)
  [[ "$out" != *--search-mode* && "$out" != *--limit* ]]
}

@test "the mode shown in the prompt wins over the opening mode" {
  [[ "$(FZF_PROMPT='global> ' atuin_args git directory)" == *"--filter-mode global"* ]]
  [[ "$(FZF_PROMPT='directory> ' atuin_args git global)" == *"--filter-mode directory"* ]]
}

@test "an unrelated prompt keeps the opening mode" {
  [[ "$(FZF_PROMPT='> ' atuin_args git global)" == *"--filter-mode global"* ]]
}
