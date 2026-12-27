# Installed only where chezmoi's `remote` answer is true (see .chezmoiignore):
# starship's [hostname] module shows the host when IS_REMOTE is set.
set -gx IS_REMOTE 1

# Rex panes use the ssh agent of the Mac, published at this path by its launchd
# job dev.rex.obelix-ssh-agent. The path stays the same across reconnections, so
# a running shell never needs a new value. An ssh login keeps its own agent.
if set -q REX_BLOCK; and test -L $HOME/.ssh/rex-agent.sock
    set -gx SSH_AUTH_SOCK $HOME/.ssh/rex-agent.sock
end
