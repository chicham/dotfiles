#!/usr/bin/env bats
# `jj upstream` and the revset aliases that allow its merge, on a throwaway repository.

FUNCS="$BATS_TEST_DIRNAME/../dot_config/fish/functions"
TMPL="$BATS_TEST_DIRNAME/../dot_config/jj/config.toml.tmpl"

setup() {
  tmp=$(cd "$(mktemp -d)" && pwd -P)
  export JJ_CONFIG="$tmp/config.toml"
  {
    printf '[user]\nname = "t"\nemail = "t@example.com"\n'
    sed -n '/^\["revset-aliases"\]/,/^\[templates/p' "$TMPL" | sed '/^\[templates/d'
  } > "$JJ_CONFIG"

  git init -q --bare -b main "$tmp/upstream.git"
  jj git clone -q "$tmp/upstream.git" "$tmp/seed"
  commit "$tmp/seed" base base
  jj -R "$tmp/seed" bookmark create -q main -r @-
  jj -R "$tmp/seed" git push -q --bookmark main

  jj git clone -q "$tmp/upstream.git" "$tmp/repo"
  repo="$tmp/repo"
  jj -R "$repo" git remote rename origin upstream
  jj -R "$repo" bookmark set -q main -r main@upstream
  jj -R "$repo" new -q main
  commit "$repo" ours ours
  jj -R "$repo" bookmark set -q main -r @- --ignore-immutable
  jj -R "$repo" new -q main

  commit "$tmp/seed" theirs theirs
  jj -R "$tmp/seed" bookmark set -q main -r @-
  jj -R "$tmp/seed" git push -q --bookmark main
}

teardown() { rm -rf "$tmp"; }

# commit REPO FILE MESSAGE
commit() {
  echo "$2" > "$1/$2"
  jj -R "$1" commit -q -m "$3"
}

upstream() {
  JJ_WORKSPACE_ROOT="$repo" fish --no-config -c "source '$FUNCS/jj-upstream.fish'; jj-upstream"
}

# revs REVSET: the matching descriptions on one line.
revs() { jj -R "$repo" log --no-graph -r "$1" -T 'description.first_line() ++ ";"'; }

@test "merges upstream main as the root of the arm" {
  run upstream
  [ "$status" -eq 0 ]
  [ "$(revs 'chain(@)')" = "chore: merge upstream main;" ]
  [ "$(revs 'mm_merges(@) | mm_stale(@)')" = "" ]
}

@test "rebases the merge onto a moved main with both parents" {
  upstream
  jj -R "$repo" new -q main -m side
  jj -R "$repo" bookmark set -q main -r @ --ignore-immutable
  jj -R "$repo" edit -q 'description(substring:"merge upstream")'
  [ "$(revs 'mm_merges(@)')" = "chore: merge upstream main;" ]
  run upstream
  [ "$status" -eq 0 ]
  [ "$(revs 'mm_merges(@) | mm_stale(@)')" = "" ]
  [ "$(revs 'parents(@) & upstream_trunk()')" = "theirs;" ]
}

@test "refuses to start a merge on an arm with work" {
  commit "$repo" work work
  run upstream
  [ "$status" -eq 1 ]
  [ "$(revs 'chain(@) & merges()')" = "" ]
}

@test "a merge of two arms still breaks mm_merges" {
  commit "$repo" a a
  jj -R "$repo" new -q main -m b
  jj -R "$repo" new -q 'description(substring:"a")' @ -m both
  [[ "$(revs 'mm_merges(@)')" == *"both;"* ]]
}
