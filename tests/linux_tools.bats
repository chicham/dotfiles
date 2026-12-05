#!/usr/bin/env bats
# Every Linux release binary of .chezmoidata/tools.yaml is verified on install:
# by the SHA-256 file its release publishes (`checksum`) or by a hash pinned in
# the table (`sha256`).

setup() {
  load 'helpers/setup'
  TOOLS="$REPO_ROOT/.chezmoidata/tools.yaml"
}

# One line per row: name, then the keys that verify it.
rows() {
  awk '
    /^  - name: / { if (name != "") print name, verified; name = $3; verified = "" ; next }
    /^    checksum: https:\/\// { verified = verified " checksum" }
    /^    sha256: / && length($2) == 64 && $2 ~ /^[0-9a-f]+$/ { verified = verified " sha256" }
    END { if (name != "") print name, verified }
  ' "$TOOLS"
}

@test "every Linux tool row has a checksum URL or a pinned sha256" {
  run rows
  [ "$status" -eq 0 ]
  [ -n "$output" ]
  unverified=$(printf '%s\n' "$output" | awk 'NF < 2 { print $1 }')
  [ -z "$unverified" ] || {
    printf 'no checksum or valid sha256 for: %s\n' "$unverified" >&2
    return 1
  }
}

@test "the installer verifies the pinned hash before it unpacks" {
  script="$REPO_ROOT/.chezmoiscripts/linux/run_onchange_install-cli-tools.sh.tmpl"
  grep -q 'pin=\$6' "$script"
  grep -q 'get . "sha256"' "$script"
  # The check comes before the archive is opened.
  pin_line=$(grep -n 'pinned sha256 mismatch' "$script" | head -1 | cut -d: -f1)
  case_line=$(grep -n 'case "\$url" in' "$script" | head -1 | cut -d: -f1)
  [ "$pin_line" -lt "$case_line" ]
}
