function __jj_wip_refresh --description 'Rebuild wip after the graph moved, in repos that have one; never fails the caller'
    set -l repo_args
    test -n "$JJ_WORKSPACE_ROOT"; and set repo_args -R "$JJ_WORKSPACE_ROOT"
    test -n "$(jj $repo_args log --no-graph -r 'bookmarks(exact:"wip")' -T commit_id)"; or return 0
    jj-wip; or echo "jj: wip was not rebuilt; run jj wip once the cause above is fixed" >&2
    return 0
end
