#!/usr/bin/env bash
# Stop: before Claude ends a turn, check the workspace this session last changed (recorded by
# jj-graph-post.sh):
#   - undescribed work in the arm (left_out()) and commits without an issue footer (no_issue()),
#   - prek on the files the arm changes,
#   - banned constructs (isinstance, getattr, pathlib, `object` hints) on ADDED Python lines only:
#     the codebase holds ~1000 older uses, so whole-file checks would fail every touched file.
# Blocks the stop once (Claude continues and fixes); on the retry (stop_hook_active) it only warns.
set -u
input=$(cat)
session=$(jq -r '.session_id // "unknown"' <<< "$input")
retry=$(jq -r '.stop_hook_active // false' <<< "$input")
state=${XDG_STATE_HOME:-$HOME/.local/state}/claude-jj/$session
[[ -f $state ]] || exit 0
ws=$(< "$state")
[[ -d $ws/.jj ]] || exit 0
cd "$ws" || exit 0 # jj prints paths relative to the cwd

jj() { command jj -R "$ws" --no-pager "$@"; }
problems=()

lo=$(jj log --no-graph -r 'left_out() & (chain(@) | @)' -T 'change_id.short() ++ " "' 2> /dev/null)
[[ -n $lo ]] && problems+=("undescribed work in $ws: $lo (describe it with its Closes/Issue footer)")
ni=$(jj log --no-graph -r 'no_issue() & chain(@)' -T 'change_id.short() ++ " "' 2> /dev/null)
[[ -n $ni ]] && problems+=("commits without a Closes:/Issue: footer: $ni (find or create the issue or org task)")

base='fork_point(main | @)'
mapfile -t files < <(jj diff --name-only --from "$base" --to @ 2> /dev/null)
existing=()
for f in "${files[@]}"; do [[ -f $ws/$f ]] && existing+=("$f"); done

if ((${#existing[@]})) && [[ -f $ws/.pre-commit-config.yaml || -f $ws/prek.toml ]]; then
  # A workspace that is a git worktree has its own .git: prek checks (and fixes) its files.
  # An older workspace has none, so a plain prek would walk up to the root checkout's files:
  # `jj prek` checks the content of @ in a scratch checkout instead (no in-place fixes).
  if [[ -e $ws/.git ]]; then
    prek_cmd=(prek run --files "${existing[@]}")
  else
    prek_cmd=(command jj -R "$ws" prek @)
  fi
  if ! out=$("${prek_cmd[@]}" 2>&1); then
    problems+=("prek failed on the arm's files (it may have fixed some in place; re-run to confirm):
$(grep -vE 'Passed$|Skipped$' <<< "$out" | tail -n 30)")
  fi
fi

py=()
for f in "${existing[@]}"; do [[ $f == *.py ]] && py+=("$f"); done
if ((${#py[@]})); then
  banned=$(jj diff --git --from "$base" --to @ -- "${py[@]}" 2> /dev/null \
    | awk '/^\+\+\+ b\//{f=substr($0,7)} /^@@/{split($3,a,/[+,]/); n=a[2]-1} /^[ +]/&&!/^\+\+\+/{n++} /^\+/&&!/^\+\+\+/{print f":"n":"substr($0,2)}' \
    | grep -E '\bisinstance\(|\bgetattr\(|\bpathlib\b|(:|->)[[:space:]]*object\b|\[object\]' \
    | grep -vE '#.*(noqa|allow-banned)' | head -n 20)
  [[ -n $banned ]] && problems+=("banned constructs on added lines (use @beartype/singledispatch, toolz.get_in or direct access, etils.epath, Protocol/Any):
$banned")
fi

((${#problems[@]})) || exit 0
msg="Stop check for $ws:
$(printf -- '- %s\n' "${problems[@]}")"
if [[ $retry == true ]]; then
  jq -n --arg m "$msg" '{systemMessage: $m}'
else
  jq -n --arg m "$msg" '{decision: "block", reason: $m}'
fi
exit 0
