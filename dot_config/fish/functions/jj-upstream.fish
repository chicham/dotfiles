function jj-upstream --description 'Merge the main of the remote upstream into my arm'
    # Fetches `main` from the remote `upstream`, then makes @ the merge of main and
    # main@upstream, or rebases the merge the arm already holds onto both. A new merge needs
    # an arm without work. Conflicts go through automerge; the rest stay in the merge and the
    # status is 1. Writes nothing to any remote. Logic behind `jj upstream`.
    set -l repo_args
    test -n "$JJ_WORKSPACE_ROOT"; and set repo_args -R "$JJ_WORKSPACE_ROOT"
    set -l up 'main@upstream'
    set -l line 'change_id.short() ++ " " ++ description.first_line() ++ "\n"'

    jj $repo_args git fetch --remote upstream --branch main
    or return
    set -l new (jj $repo_args log --no-graph -r "$up ~ ::main" -T 'commit_id ++ "\n"')
    or return
    if not set -q new[1]
        echo "upstream: main already contains $up" >&2
        return 0
    end

    set -l merge (jj $repo_args log --no-graph -r 'chain(@) & merges()' -T 'change_id ++ "\n"')
    or return
    if test (count $merge) -gt 1
        echo "upstream: the arm holds several merges; keep one" >&2
        return 1
    else if set -q merge[1]
        jj $repo_args rebase -s $merge -o main -o $up
        or return
    else
        set -l busy (jj $repo_args log --no-graph -r 'chain(@) ~ (empty() & description(exact:""))' -T $line)
        or return
        if set -q busy[1]
            echo "upstream: the merge starts an arm, and this one has work; run it from an empty one (jj new main):" >&2
            printf '    %s\n' $busy >&2
            return 1
        end
        jj $repo_args new main $up -m 'chore: merge upstream main'
        or return
        set merge (jj $repo_args log --no-graph -r @ -T 'change_id ++ "\n"')
    end

    set -l left (jj $repo_args log --no-graph -r 'chain(@) & conflicts()' -T $line)
    set -q left[1]; or return 0
    automerge $repo_args -- 'chain(@)'
    and return 0
    echo "upstream: resolve these conflicts in the merge:" >&2
    jj $repo_args resolve --list -r $merge >&2
    return 1
end
