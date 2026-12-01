#!/usr/bin/env bats
# The jj pickers insert at the cursor what was picked in fzf. jj, fzf and
# commandline are stubs; no repository is needed.

setup() {
  command -v fish > /dev/null || skip "fish not installed"
  FUNC="$BATS_TEST_DIRNAME/../dot_config/fish/functions/__jj_fzf.fish"
}

# pick TOKEN SELECTION...: runs the revisions picker, prints the replaced token.
pick() {
  local token=$1
  shift
  TOKEN="$token" ROWS="$(printf '%s\tdescription\n' "$@")" fish --no-config -c '
    function jj; end
    function fzf; printf "%s\n" $ROWS; end
    function commandline
        if test "$argv" = -t
            echo $TOKEN
        else if test "$argv[1]" = -rt
            echo "[$argv[-1]]"
        end
    end
    set ROWS (string split \n -- $ROWS)
    source $argv[1]
    __jj_fzf revisions' "$FUNC"
}

@test "the picked change id replaces the token" {
  [ "$(pick ab qpzv)" = "[qpzv ]" ]
}

@test "a revset prefix is kept" {
  [ "$(pick main..ab qpzv)" = "[main..qpzv ]" ]
  [ "$(pick :: qpzv)" = "[::qpzv ]" ]
}

@test "several picks are separated by spaces" {
  [ "$(pick '' qpzv kxlm)" = "[qpzv kxlm ]" ]
}
