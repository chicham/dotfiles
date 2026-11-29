function __jj_deploy_lock --description 'Take the lock serializing wip rebuilds and deploys; status 1 when another process holds it'
    # Two rebuilds at once would each rewire a merge from a different graph, so they take
    # turns. mkdir is atomic: exactly one racer creates the directory. The lock sits next to
    # the shared repo store (every workspace resolves to the same one). A lock whose owner
    # pid is dead is reclaimed; one with no pid is treated as held: remove it by hand.
    set -l repo_args
    test -n "$JJ_WORKSPACE_ROOT"; and set repo_args -R "$JJ_WORKSPACE_ROOT"
    set -l ws_root (jj $repo_args workspace root); or return
    set -l store $ws_root/.jj/repo
    test -f $store; and set store (path resolve $ws_root/.jj/(string trim -- (cat $store)))
    set -l lock (path dirname $store)/deploy.lock
    for attempt in 1 2
        if mkdir $lock 2>/dev/null
            echo $fish_pid >$lock/pid
            set -g __deploy_lock $lock
            set -g __deploy_lock_pid $fish_pid
            return 0
        end
        set -l owner (cat $lock/pid 2> /dev/null)
        if test -n "$owner"; and not kill -0 $owner 2>/dev/null
            rm -rf $lock
            continue
        end
        break
    end
    echo "jj: another deploy is running or wip is being rebuilt (lock $lock, pid "(cat $lock/pid 2> /dev/null)"); retry when it ends." >&2
    return 1
end

# Defined beside the lock so that autoloading the lock also registers the exit handler.
function __jj_deploy_unlock --on-event fish_exit --description 'Release the deploy lock this shell holds'
    # Also runs on exit, so an interrupted run does not leave the lock behind.
    set -q __deploy_lock; or return 0
    test "$(cat $__deploy_lock/pid 2> /dev/null)" = "$__deploy_lock_pid"; and rm -rf $__deploy_lock
    set -e __deploy_lock __deploy_lock_pid
end
