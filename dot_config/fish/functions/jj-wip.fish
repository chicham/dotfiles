function jj-wip --description 'Local only: rebuild wip as the merge of every arm tip and main'
    # Single source of truth for `jj wip` (alias in ~/.config/jj/config.toml). Moves wip (and
    # what sits above it) alone: no arm, no other bookmark, no remote.
    __jj_deploy_lock; or return
    __jj_wip_rebuild
    set -l code $status
    __jj_deploy_unlock
    return $code
end
