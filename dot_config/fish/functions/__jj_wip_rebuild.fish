function __jj_wip_rebuild --description 'Rewire the local wip onto every arm tip and main; the caller holds the deploy lock'
    # wip is the merge every arm ends in: its parents are arm_tips() plus main (unless a tip
    # already contains it). Arms that change the same lines leave wip conflicted, which is
    # allowed and reported: wip is never pushed. Fails, changing nothing, when wip is missing
    # or conflicted as a bookmark, or when wip, a deploy merge or a commit above them
    # carries content of its own.
    set -l repo_args
    test -n "$JJ_WORKSPACE_ROOT"; and set repo_args -R "$JJ_WORKSPACE_ROOT"
    set -l line 'change_id.short() ++ " " ++ description.first_line() ++ "\n"'

    set -l wip (jj $repo_args log --no-graph -r 'bookmarks(exact:"wip")' -T 'commit_id ++ "\n"'); or return
    if test (count $wip) -eq 0
        echo "wip: no wip bookmark. Create it once:" >&2
        echo "  jj new --no-edit -m 'chore: wip megamerge' main" >&2
        echo "  jj bookmark create wip -r <that commit>" >&2
        return 1
    else if test (count $wip) -gt 1
        echo "wip: the wip bookmark is conflicted; pick one: jj bookmark set wip -r <commit>" >&2
        return 1
    end

    # On a conflicted merge (or a commit on top of one) the `empty()` revset can disagree
    # with the commit's real emptiness; the `empty` template keyword does not.
    set -l bad (jj $repo_args log --no-graph -r 'wip_area() ~ ::main' -T "if(!empty, $line)"); or return
    if set -q bad[1]
        echo "wip: wip, a deploy merge or a commit above them carries content. Move it into an arm off main:" >&2
        printf '    %s\n' $bad >&2
        return 1
    end

    # wip never shares its commit with another bookmark: a rebase carries every bookmark on
    # the rewritten commit, and a deploy bookmark must keep naming its own deploy merge. A
    # shared wip (or one made immutable by an untracked remote bookmark) moves to a new commit.
    set -l shared (jj $repo_args log --no-graph -r wip -T 'local_bookmarks.map(|b| b.name() ++ "\n").join("")' | string match -v wip | string match -v '')
    set -l frozen (jj $repo_args log --no-graph -r 'bookmarks(exact:"wip") & untracked_remote_bookmarks()' -T commit_id)
    if set -q shared[1]; or test -n "$frozen"
        set -l out (jj $repo_args new --no-edit -m 'chore: wip megamerge' "$wip[1]-" 2>&1)
        set -l fresh (string match -r 'Created new commit \S+ (\S+)' -- $out)[2]
        if test -z "$fresh"
            echo "wip: could not create the new wip commit: $out" >&2
            return 1
        end
        jj $repo_args bookmark set wip -r $fresh --allow-backwards; or return
    end
    if test -n "$(jj $repo_args log --no-graph -r 'mm_wip_violations()' -T commit_id)"
        jj $repo_args rebase -s wip -o 'arm_tips() | (main ~ ::arm_tips())'; or return
    end

    set -l left (jj $repo_args log --no-graph -r 'mm_wip_violations()' -T $line)
    if set -q left[1]
        echo "wip: not the merge of every arm tip (parents must be arm tips or main, no other merge):" >&2
        printf '    %s\n' $left >&2
        return 1
    end
    if test -n "$(jj $repo_args log --no-graph -r 'wip & conflicts()' -T commit_id)"
        echo "wip: arms change the same lines; wip holds the conflict in:" >&2
        jj $repo_args resolve --list -r wip >&2
    end
    return 0
end
