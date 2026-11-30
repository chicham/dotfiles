#!/usr/bin/env bats
# install.sh logs in to github.com, the host its login check reads.

setup() {
  load 'helpers/setup'
}

@test "every gh auth login targets github.com, the host the check reads" {
  # A login to another host (GH_HOST, or gh's host prompt) would leave the
  # github.com check failing and ask again on the next run.
  # Prints the number of login commands, then how many lack --hostname github.com.
  run awk '/gh auth login/ { in_login = 1; cmd = "" }
    in_login { cmd = cmd $0 }
    in_login && /--web/ { n++; if (cmd !~ /--hostname github\.com/) bad++; in_login = 0 }
    END { print n + 0, bad + 0 }' "$REPO_ROOT/install.sh"
  [ "$output" = "2 0" ]
}
