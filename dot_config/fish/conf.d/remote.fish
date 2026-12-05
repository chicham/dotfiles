# Installed only where chezmoi's `remote` answer is true (see .chezmoiignore):
# starship's [hostname] module shows the host when IS_REMOTE is set.
set -gx IS_REMOTE 1

# op has no desktop app here: it runs as a 1Password service account whose token
# is kept in a file outside the repo (mode 600, one line), put there once. The
# file is the one secret that cannot come from 1Password itself, since it is
# what unlocks op.
set -l op_token_file $HOME/.config/op/service-account-token
if test -r $op_token_file
    set -gx OP_SERVICE_ACCOUNT_TOKEN (string trim < $op_token_file)
end
