#!/usr/bin/env bats
# Up-arrow recalls fuzzy matches from the atuin history on the command line.

setup() {
  load 'helpers/setup'
  RENDERED="$BATS_TEST_TMPDIR/config.fish"
}

render_config() {
  H=$(mk_fake_home)
  seed_chezmoi_config "$H" "$1"
  chezmoi_render "$H" dot_config/fish/config.fish.tmpl > "$RENDERED"
}

# Runs fish code with the real functions, a one-line command line holding $1, and
# an atuin that serves one page of three rows, out of time order.
with_history() {
  command -v fish > /dev/null 2>&1 || skip "fish not available"
  BUFFER="$1" FUNCTIONS="$REPO_ROOT/dot_config/fish/functions" fish --no-config -c '
    set -p fish_function_path $FUNCTIONS
    set -g buffer $BUFFER
    function commandline
        switch "$argv[1]"
            case --search-mode --paging-mode
                return 1
            case -b
                echo -- $buffer
            case -L
                echo 1
            case -r
                set -g buffer $argv[3]
            case -f
                echo native $argv[2]
        end
    end
    function atuin
        contains -- 0 $argv; or return 1
        printf "%s\x1f%s\0" "2026-01-02 00:00:00" "git log" \
            "2026-01-03 00:00:00" "git push" "2026-01-01 00:00:00" "git add"
    end
    '"$2"
}

@test "the arrows are bound in default and insert mode with atuin" {
  render_config '{"modules":["atuin"]}'
  grep -qE "^    bind up '__atuin_up_search'" "$RENDERED"
  grep -qE "^    bind down '__atuin_down_search'" "$RENDERED"
  grep -qE "^        bind -M insert up '__atuin_up_search'" "$RENDERED"
  grep -qE "^        bind -M insert down '__atuin_down_search'" "$RENDERED"
}

@test "the arrow bindings are absent without the atuin module" {
  render_config '{"modules":[]}'
  if grep -qE '__atuin_(up|down)_search' "$RENDERED"; then return 1; fi
}

@test "up recalls matches from newest to oldest and stays on the oldest" {
  run with_history git 'for i in 1 2 3 4; __atuin_up_search; echo $buffer; end'
  [ "$output" = $'git push\ngit log\ngit add\ngit add' ]
}

@test "down goes back to the typed text, then keeps its native meaning" {
  run with_history git '__atuin_up_search; __atuin_up_search
    for i in 1 2; __atuin_down_search; echo $buffer; end; __atuin_down_search'
  [ "$output" = $'git push\ngit\nnative down-or-search' ]
}

@test "clearing a recalled command starts a new search" {
  run with_history git '__atuin_up_search; set buffer ""; __atuin_up_search
    echo "[$__atuin_up_query] $buffer"'
  [ "$output" = "[] git push" ]
}

@test "editing a recalled command starts a new search from it" {
  run with_history git '__atuin_up_search; set buffer "git p"; __atuin_up_search
    echo $__atuin_up_query'
  [ "$output" = "git p" ]
}
