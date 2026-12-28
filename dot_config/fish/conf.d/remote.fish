# Installed only where chezmoi's `remote` answer is true (see .chezmoiignore):
# starship's [hostname] module shows the host when IS_REMOTE is set.
set -gx IS_REMOTE 1

# Leave SSH_AUTH_SOCK alone here: Rex gives each pane its own socket, which leads
# to the Mac's agent (rex.service.d/ssh-agent.conf). A value set by the shell
# would hide it.
