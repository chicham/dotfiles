#!/bin/sh

# Install the Claude Code skills with `gh skill`, at user scope, from the repo
# each one lives in: the author's own skills repo, and the third-party repos the
# Mac installed theirs from. A third-party skill is pinned to the tag the Mac
# runs when it has one, so a new machine does not pull a different release.
#
# Each row is: repo | skill | pin ("-" for the default branch) | flag.
# The flag is the frontmatter line to add to the installed copy: "model-only"
# hides the skill from the / menu, "user-only" keeps its description out of the
# model's context. A third-party repo cannot carry that flag itself, so it is
# added after the install, and again after each update.
#
# A plain run_after_ script: a failed install is retried on the next apply. It
# never fails the apply, because the skills are an extra, not the configuration.

set -eu

PATH="$HOME/.local/bin:$PATH"

if ! command -v gh > /dev/null 2>&1 || ! gh skill --help > /dev/null 2>&1; then
  echo "Claude skills: need gh 2.93 or later with 'gh skill'; upgrade gh and run 'chezmoi apply' again." >&2
  exit 0
fi
if ! gh auth status > /dev/null 2>&1; then
  echo "Claude skills: run 'gh auth login', then 'chezmoi apply' again." >&2
  exit 0
fi

skills_dir="$HOME/.claude/skills"

# add_flag SKILL LINE: put LINE in SKILL's frontmatter unless a line with the
# same key is already there.
add_flag() {
  file="$skills_dir/$1/SKILL.md"
  key=${2%%:*}
  [ -f "$file" ] || return 0
  grep -q "^${key}:" "$file" && return 0
  tmp=$(mktemp)
  awk -v line="$2" 'NR == 1 && $0 == "---" { print; next } !done && $0 == "---" { print line; done = 1 } { print }' "$file" > "$tmp"
  cat "$tmp" > "$file"
  rm -f "$tmp"
}

log=$(mktemp)
trap 'rm -f "$log"' EXIT

# A row's skill is a name, or a path inside the repo ("gating/SKILL.md") for a
# repo whose skill folder gh cannot find by name; the installed folder is the
# first path segment either way.
while IFS='|' read -r repo skill pin flag; do
  [ -n "$repo" ] || continue
  name=${skill%%/*}
  set -- "$repo" "$skill" --agent claude-code --scope user --force
  [ "$pin" = "-" ] || set -- "$@" --pin "$pin"
  if gh skill install "$@" > "$log" 2>&1; then
    case "$flag" in
      model-only) add_flag "$name" "user-invocable: false" ;;
      user-only) add_flag "$name" "disable-model-invocation: true" ;;
    esac
  else
    echo "Claude skills: could not install $name from $repo; it is retried on the next apply." >&2
    sed 's/^/  /' "$log" >&2
  fi
done << 'ROWS'
chicham/skills|jj|-|-
chicham/skills|org|-|model-only
chicham/skills|local-review|-|-
chicham/skills|machine-learning|-|-
chicham/skills|data|-|model-only
chicham/skills|context-hygiene|-|model-only
chicham/skills|experiment-methodology|-|model-only
chicham/skills|scout|-|model-only
chicham/skills|gh-issues|-|user-only
chicham/skills|debug|-|user-only
chicham/skills|youplot|-|user-only
tristanmanchester/agent-skills|jax-development|-|-
oaustegard/claude-skills|gating/SKILL.md|flowing-v1.6.0|model-only
j178/prek|prek|v0.5.10|-
code-yeongyu/lazycodex|ast-grep|v5.1.70|user-only
wandb/skills|wandb-primary|-|user-only
duckdb/duckdb-skills|duckdb-docs|-|user-only
mohitagw15856/pm-claude-skills|architecture-decision-record|v84.0.0|user-only
anthropics/claude-plugins-official|claude-md-improver|-|user-only
Master-cai/Research-Paper-Writing-Skills|research-paper-writing|-|user-only
ROWS

# Skills a machine may still hold from an earlier setup: the old agent_skills
# module of the upstream dotfiles, and skills dropped from the table above. They
# are removed by name, so a skill the user adds by hand is never touched. Not
# listed: artitrack, which has no source here and stays where it is.
while read -r old; do
  [ -n "$old" ] || continue
  [ -d "$skills_dir/$old" ] && rm -rf "${skills_dir:?}/$old"
done << 'RETIRED'
agentic-eval
artefiles
bigquery-pipeline-audit
build-review-interface
codebase-memory-mcp
code-review-and-quality
colgrep
context-map
conventional-commit
create-implementation-plan
create-readme
debugging-and-error-recovery
documentation-and-adrs
error-analysis
eval-audit
eval-driven-dev
evaluate-rag
generate-synthetic-data
git-workflow-and-versioning
global-rules
hf-cli
huggingface-papers
metrics-store
planning-and-task-breakdown
pr-dashboard
pytest-coverage
security-and-hardening
skill-creator
sql-code-review
synced
template
terminal-browser
test-driven-development
tuicr
validate-evaluator
write-judge-prompt
zellij
RETIRED
