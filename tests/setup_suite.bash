#!/usr/bin/env bash
# Environment shared by every test file.

# No test needs the 1Password CLI or an account: `op` is hidden from PATH, so
# templates take their "op is not installed" branch on every machine. A PATH
# directory holding `op` is replaced by a directory of links to its other
# entries.
setup_suite() {
  local dir entry shadow path='' n=0
  local -a dirs
  IFS=: read -r -a dirs <<< "$PATH"
  for dir in "${dirs[@]}"; do
    if [ -e "$dir/op" ]; then
      n=$((n + 1))
      shadow="$BATS_SUITE_TMPDIR/path-$n"
      mkdir -p "$shadow"
      for entry in "$dir"/*; do
        [ "${entry##*/}" = op ] || ln -s "$entry" "$shadow/${entry##*/}"
      done
      dir=$shadow
    fi
    path="${path:+$path:}$dir"
  done
  PATH=$path
  export PATH
}
