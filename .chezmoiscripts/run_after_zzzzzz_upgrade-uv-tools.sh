#!/bin/sh
# Upgrades nbdime and prek on every apply, when uv already has them installed.
# Installing them is the job of the module-gated onchange scripts.

set -eu

PATH="$HOME/.local/bin:$PATH"
export PATH

command -v uv > /dev/null 2>&1 || exit 0

installed=$(uv tool list 2> /dev/null) || exit 0
for tool in nbdime prek; do
  if printf '%s\n' "$installed" | grep -q "^$tool "; then
    uv tool upgrade "$tool" || echo "Error: Failed to upgrade $tool" >&2
  fi
done
