#!/usr/bin/env bats
# Render-correctness regression guards.
#
# Motivated by a real regression: dropping the .tmpl extension on a file
# that uses chezmoi:template:left-delimiter directives (here, nvim's
# init.lua.tmpl with `-- [[ ... ]] --`) silently turns the OS-conditional
# blocks into literal Lua comments. Tests that only check tests still pass
# don't catch this — only render-correctness checks do.

setup() {
  load 'helpers/setup'
}

# Common Go-template keywords that appear inside chezmoi-recognized
# delimiters. Any rendered output containing one of these wrapped in `{{ }}`
# or `[[ ]]` (with optional `#` / `--` / `//` comment-style padding before
# the open delimiter and after the close) is a leftover directive — the
# file was treated as a plain copy, not a template.
_TEMPLATE_KEYWORD_RE='([-#/]+[[:space:]])?(\{\{|\[\[)[[:space:]-]*(if|else|end|range|with|define|block|template)\b'

@test "non-.tmpl source files contain no chezmoi:template directives" {
  fail=0
  while IFS= read -r f; do
    rel=${f#"$REPO_ROOT"/}
    # .claude/ is never installed (chezmoi skips source entries starting with
    # a dot), and its skill quotes template syntax as documentation. AGENTS.md
    # documents that syntax for agents.
    case "$rel" in
      .git/* | .workspaces/* | tests/* | .claude/* | AGENTS.md) continue ;;
    esac
    if grep -q 'chezmoi:template:' "$f" 2> /dev/null; then
      echo "$rel: contains chezmoi:template directive but is not a .tmpl file" >&2
      fail=1
    fi
  done < <(find "$REPO_ROOT" -type f -not -name '*.tmpl' \
    -not -path "$REPO_ROOT/.git/*" \
    -not -path "$REPO_ROOT/.workspaces/*" \
    -not -path "$REPO_ROOT/tests/*")
  [ $fail = 0 ]
}

@test "non-.tmpl source files contain no template-directive syntax" {
  # The actual regression-finder: a file with go-template keywords inside
  # chezmoi-recognized delimiters but no .tmpl extension is being copied
  # verbatim. Catches the #95 nvim regression where init.lua.tmpl was
  # demoted to init.lua but kept its `-- [[ if eq .chezmoi.os ... ]] --`
  # blocks.
  # .chezmoiignore and .chezmoiremove are exempt: chezmoi always
  # template-renders them regardless of extension, so their directives are
  # never "leftover". Files in
  # .chezmoitemplates are exempt for the same reason: they are templates by location.
  fail=0
  while IFS= read -r f; do
    rel=${f#"$REPO_ROOT"/}
    case "$rel" in
      .git/* | .workspaces/* | tests/* | CHEATSHEET.md | README.md | CHANGELOG.md | CLAUDE.md | .claude/* | .chezmoiignore | .chezmoiremove | .chezmoitemplates/*) continue ;;
    esac
    # A modify_ script marked chezmoi:modify-template is a template by its marker.
    grep -q 'chezmoi:modify-template' "$f" 2> /dev/null && continue
    # Skip binary-encoded files
    file --mime-encoding "$f" 2> /dev/null | grep -q binary && continue
    if grep -qE "$_TEMPLATE_KEYWORD_RE" "$f" 2> /dev/null; then
      echo "$rel: contains template directive but lacks .tmpl extension" >&2
      grep -nE "$_TEMPLATE_KEYWORD_RE" "$f" | head -2 >&2
      fail=1
    fi
  done < <(find "$REPO_ROOT" -type f -not -name '*.tmpl' \
    -not -path "$REPO_ROOT/.git/*" \
    -not -path "$REPO_ROOT/.workspaces/*" \
    -not -path "$REPO_ROOT/tests/*")
  [ $fail = 0 ]
}
