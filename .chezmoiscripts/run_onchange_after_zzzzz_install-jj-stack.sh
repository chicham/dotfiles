#!/bin/sh

# This script installs jj-stack, which `pr` uses to create and update stacked
# GitHub pull requests from jj, as a uv tool.
# https://github.com/keanemind/jj-stack

# -e: exit on error
# -u: exit on unset variables
set -eu

UV_CMD=uv
if ! command -v uv > /dev/null 2>&1; then
  UV_CMD="${HOME}/.local/bin/uv"
fi

# --upgrade also moves an existing install to the latest release.
"$UV_CMD" tool install --upgrade jj-stack
