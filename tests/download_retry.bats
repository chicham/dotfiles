#!/usr/bin/env bats
# Every download of the install retries server errors and fails on them.

RETRY_FLAGS="--retry 5 --retry-delay 2"

setup() {
  load 'helpers/setup'
}

# The non-comment lines of the install's shell code that run curl or wget.
download_lines() {
  grep -nE '(curl|wget) -' "$REPO_ROOT/install.sh" "$REPO_ROOT"/.chezmoiscripts/*.sh* \
    "$REPO_ROOT"/.chezmoiscripts/*/*.sh* | grep -vE '^[^:]+:[0-9]+: *#'
}

@test "every curl of the install retries server errors and fails on them" {
  run download_lines
  [ "$status" -eq 0 ]
  [ -n "$output" ]
  # The network probe of the preflight is the exception: it must answer fast.
  missing=$(printf '%s\n' "$output" | grep 'curl -' | grep -v -- '--max-time' | grep -v -- "$RETRY_FLAGS" || true)
  [ -z "$missing" ] || {
    printf 'curl without "%s":\n%s\n' "$RETRY_FLAGS" "$missing" >&2
    return 1
  }
  # -f keeps an error page out of the output, retried or final.
  unfailing=$(printf '%s\n' "$output" | grep 'curl -' | grep -vE 'curl( [^|)"]*)? -[a-zA-Z]*f' || true)
  [ -z "$unfailing" ] || {
    printf 'curl without -f:\n%s\n' "$unfailing" >&2
    return 1
  }
}
