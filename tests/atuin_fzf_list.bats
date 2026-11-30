#!/usr/bin/env bats
# atuin searches the whole history on every keystroke; fzf only displays the result.

@test "the picker re-queries atuin when the query changes" {
  f="$BATS_TEST_DIRNAME/../dot_config/fish/functions/__atuin_fzf_search.fish"
  grep -q -- '--disabled' "$f"
  grep -q 'change:reload' "$f"
}

@test "the list script does not cap the history atuin searches" {
  f="$BATS_TEST_DIRNAME/../dot_config/fish/scripts/executable_atuin_fzf_list.sh"
  if grep -q -- '--limit' "$f"; then return 1; fi
}
