#!/usr/bin/env bats
# The manual steps in README.md and CHEATSHEET.md are Runme cells
# (https://docs.runme.dev): a fenced block with a JSON annotation after the
# language. Runme scans every Markdown file of the project and cell names are
# global, so names must be unique across both files. `runme run --all` runs
# every cell not marked excludeFromRunAll, so cells that install or destroy
# must be excluded.

setup() {
  load 'helpers/setup'
  DOCS=("$REPO_ROOT/README.md" "$REPO_ROOT/CHEATSHEET.md")
}

# annotations — the JSON annotation of every annotated fence, one per line.
annotations() {
  sed -nE 's/^[[:space:]]*```[a-z]+ +(\{.*\})[[:space:]]*$/\1/p' "${DOCS[@]}"
}

# cell_body NAME — the lines of the cell named NAME. Fences may be indented
# (a block inside a list item).
cell_body() {
  awk -v n="\"name\":\"$1\"" '
    /^[[:space:]]*```/ && on { exit }
    on { sub(/^[[:space:]]+/, ""); print }
    /^[[:space:]]*```[a-z]+ +\{/ && index($0, n) { on = 1 }
  ' "${DOCS[@]}"
}

# each_named_cell — "name<TAB>annotation" for every named cell.
each_named_cell() {
  annotations | jq -r 'select(.name) | [.name, tojson] | @tsv'
}

# Adding a file chezmoi already manages replaces its source, so accepting the
# default of a `chezmoi add` cell would overwrite a template with its output.
@test "chezmoi add cells default to a file the repo does not manage" {
  H=$(mk_fake_home)
  seed_chezmoi_config "$H" "{\"modules\":$(all_modules_json)}"
  managed=$(chezmoi_managed "$H" --include=files --path-style=absolute)
  # A wrong flag or an empty render would make every target look unmanaged.
  printf '%s\n' "$managed" | grep -qxF "$H/.config/fish/config.fish"
  checked=0
  while IFS=$'\t' read -r name _; do
    body=$(cell_body "$name")
    printf '%s\n' "$body" | grep -qE '^chezmoi add ' || continue
    # shellcheck disable=SC2016 # matches a literal $HOME in the cell
    target=$(printf '%s\n' "$body" | sed -nE 's|^export FILE="\$HOME/(.*)"$|\1|p')
    [ -n "$target" ] || { echo "no FILE default under \$HOME in $name" >&2; return 1; }
    if printf '%s\n' "$managed" | grep -qxF "$H/$target"; then
      echo "$name defaults to a managed file: ~/$target" >&2
      return 1
    fi
    checked=$((checked + 1))
  done < <(each_named_cell)
  [ "$checked" -gt 0 ]
}

@test "runme is an optional module, not a core package, and not selected by default" {
  yq -r '.packages.darwin.modules.runme.brews[]' "$REPO_ROOT/.chezmoidata/packages.yaml" | grep -qxF runme
  if yq -r '.packages.darwin.core.brews[]' "$REPO_ROOT/.chezmoidata/packages.yaml" | grep -qxF runme; then
    echo "runme is a core package" >&2
    return 1
  fi
  grep -qF '"runme | ' "$REPO_ROOT/.chezmoi.toml.tmpl"
  # shellcheck disable=SC2016 # matches a literal $defaults in the template
  if grep -E '^# \[\[ \$defaults := ' "$REPO_ROOT/.chezmoi.toml.tmpl" | grep -qF '"runme"'; then
    echo "runme is selected by default" >&2
    return 1
  fi
}
