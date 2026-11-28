function deploy --description 'Rebuild the local wip from the arms that pass their gate, push it as the remote-named bookmark'
    # Single source of truth; the jj `deploy` alias delegates here (see
    # ~/.config/jj/config.toml). The only command that rewires wip.
    # Usage: deploy [--all] [--strict] [--no-push] [--remote NAME] [--drop NAME]... [WORKSPACE...]
    #   wip stays local. A push points the bookmark named like the remote at wip, tracks it on
    #   that remote and pushes it alone; a failed push puts it back. --no-push moves no bookmark
    #   but wip. Remote: --remote, else $JJ_DEPLOY_REMOTE, else the only git remote other than
    #   origin; origin, git, main and wip are refused.
    # Deploys are additive. The deployed set is what the remote's bookmark holds: the arms that
    # extend it, at their current tips. To it a bare `deploy` adds the arm of the workspace it
    # runs from (none from the repo root or an empty workspace), and WORKSPACE names add those
    # workspaces' arms (an unknown name is an error).
    #   --drop NAME takes that workspace's arm out of the set (repeatable); the only way an arm
    #               leaves.
    #   --all       also adds every other arm; a new one that fails mm_arm_violations() or does
    #               not merge is left out and named with its reason.
    # The deploy is refused, leaving wip and the bookmark as they were, when a deployed arm or
    # the caller's own arm would be left out, and without --all when any arm considered would be.
    # --strict also refuses on any left-out arm and requires the flat wip gate.
    # "behind" also covers a wip that differs from the remote's copy of its bookmark (an amend
    # rebased it, or a --no-push rebuild is not pushed yet): the deploy that pushes re-syncs it.
    argparse no-push strict all 'remote=' 'drop=+' -- $argv; or return
    set -l repo_args
    test -n "$JJ_WORKSPACE_ROOT"; and set repo_args -R "$JJ_WORKSPACE_ROOT"

    set -l remote
    if set -q _flag_remote
        set remote $_flag_remote
    else if test -n "$JJ_DEPLOY_REMOTE"
        set remote $JJ_DEPLOY_REMOTE
    else
        set -l listed (jj $repo_args git remote list); or return
        set -l others (string replace -r '\s.*' '' -- $listed | string match -v -r '^(origin|git)?$')
        if test (count $others) -ne 1
            set -q others[1]; or set others none
            echo "deploy: no default remote: need exactly one git remote other than origin (found: $others). Pass --remote NAME or set JJ_DEPLOY_REMOTE." >&2
            return 1
        end
        set remote $others[1]
    end
    if contains -- "$remote" '' origin git main wip
        echo "deploy: '$remote' cannot be the deploy remote (origin, git, main and wip are refused)." >&2
        return 1
    end

    # Two deploys at once would each rebuild wip from a different graph and push over each
    # other, so they take turns. mkdir is atomic: exactly one racer creates the directory.
    # The lock sits next to the shared repo store (every workspace resolves to the same one).
    # Stale lock: a deploy killed hard (SIGKILL, power loss) never ran its cleanup, so the
    # owner's pid is stored inside and a lock whose pid is dead is reclaimed. A lock with no
    # pid (killed between mkdir and the write) is treated as held: remove it by hand.
    set -l ws_root (jj $repo_args workspace root); or return
    set -l store $ws_root/.jj/repo
    test -f $store; and set store (path resolve $ws_root/.jj/(string trim -- (cat $store)))
    set -l lock (path dirname $store)/deploy.lock
    set -l got 0
    for attempt in 1 2
        if mkdir $lock 2> /dev/null
            set got 1
            break
        end
        set -l owner (cat $lock/pid 2> /dev/null)
        if test -n "$owner"; and not kill -0 $owner 2> /dev/null
            rm -rf $lock
            continue
        end
        break
    end
    if test $got -eq 0
        echo "deploy: another deploy is running (lock $lock, pid "(cat $lock/pid 2> /dev/null)"); retry when it ends." >&2
        return 1
    end
    echo $fish_pid > $lock/pid
    set -g __deploy_lock $lock
    set -g __deploy_lock_pid $fish_pid

    if set -q _flag_all; and begin
            set -q argv[1]
        end
        echo "deploy: --all takes every arm; it cannot be combined with WORKSPACE names." >&2
        __deploy_unlock
        return 1
    end
    set -g __deploy_drop $_flag_drop
    set -g __deploy_all 0
    set -q _flag_all; and set __deploy_all 1
    __deploy_run $remote (set -q _flag_strict; and echo 1; or echo 0) (set -q _flag_no_push; and echo 1; or echo 0) $argv
    set -l code $status
    __deploy_unlock
    set -e __deploy_drop __deploy_all
    return $code
end

function __deploy_unlock --on-event fish_exit --description 'Release the deploy lock this shell holds'
    # Also runs on exit, so an interrupted deploy does not leave the lock behind.
    set -q __deploy_lock; or return 0
    test "$(cat $__deploy_lock/pid 2> /dev/null)" = "$__deploy_lock_pid"; and rm -rf $__deploy_lock
    set -e __deploy_lock __deploy_lock_pid
end

function __deploy_run --argument-names remote strict no_push
    set -l names $argv[4..-1]
    set -l repo_args
    test -n "$JJ_WORKSPACE_ROOT"; and set repo_args -R "$JJ_WORKSPACE_ROOT"
    set -l line 'change_id.short() ++ " " ++ description.first_line() ++ "\n"'

    # Trial merges are throwaway. One a killed deploy left behind is abandoned here, before
    # anything is computed from the graph.
    jj $repo_args abandon --quiet -r 'description(exact:"wip: trial merge\n") & mutable() ~ ::bookmarks() ~ working_copies()' 2> /dev/null

    set -l wip (jj $repo_args log --no-graph -r 'bookmarks(exact:"wip")' -T 'commit_id ++ "\n"'); or return
    if test (count $wip) -eq 0
        echo "deploy: no wip bookmark. Create it once:" >&2
        echo "  jj new --no-edit -m 'chore: wip megamerge' main" >&2
        echo "  jj bookmark create wip -r <that commit>" >&2
        return 1
    else if test (count $wip) -gt 1
        echo "deploy: the wip bookmark is conflicted; pick one: jj bookmark set wip -r <commit>" >&2
        return 1
    end

    # Nothing with content sits above wip: arms branch from main, never from wip. wip itself
    # is checked after the rebuild, because a stale wip may be conflicted, and on a
    # conflicted merge (or a commit on top of one) the `empty()` revset can disagree with
    # the commit's real emptiness; the `empty` template keyword does not, so it is used here.
    set -l with_content 'if(!empty, ' $line ')'
    set -l bad (jj $repo_args log --no-graph -r 'wip:: ~ wip' -T (string join '' $with_content))
    if set -q bad[1]
        echo "deploy: commits above wip carry content. Move them into an arm off main:" >&2
        printf '    %s\n' $bad >&2
        return 1
    end

    # Two visible copies of one change are both arm tips, so the rebuild would merge both into
    # wip and the deploy remote would run the change twice. Same rule as the guard's wip push gate.
    set -l copies (jj $repo_args log --no-graph -r 'divergent() & mutable()' \
        -T 'change_id.short() ++ " " ++ commit_id.short() ++ " " ++ description.first_line() ++ "\n"')
    if set -q copies[1]
        echo "deploy: divergent copies; keep one per change (jj abandon <commit id> of the others), then deploy again:" >&2
        printf '    %s\n' $copies >&2
        return 1
    end

    # The arms already deployed, read from what the remote's bookmark holds (the local one, which
    # follows rewrites; the remote's copy in a clone that has none): whatever shape that commit
    # has, a merge of arms or one arm's commit.
    set -l held "coalesce(bookmarks(exact:\"$remote\"), remote_bookmarks(exact:\"$remote\", exact:\"$remote\"))"
    set -l seed "heads((::$held ~ ::main) ~ description(exact:\"chore: wip megamerge\n\"))"
    set -l was (jj $repo_args log --no-graph --reversed -r "arm_tips() & ($seed)::" -T 'commit_id ++ "\n"'); or return
    set -l gone
    set -l tips
    set -l subset 0
    if set -q names[1]; or set -q __deploy_drop[1]
        set subset 1
        # A workspace's arm is the arm tip below its working copy. A working copy on or above
        # wip (the legacy root) sees every arm, so it names none.
        set -l known (jj $repo_args workspace list -T 'name ++ "\n"')
        for n in $names $__deploy_drop
            if not contains -- $n $known
                echo "deploy: unknown workspace '$n'. Workspaces: "(string join ' ' $known) >&2
                return 1
            end
        end
        # Names add to the deployed set; --drop then removes arms.
        # With --all the set starts from every arm instead.
        set tips $was
        test $__deploy_all = 1; and set tips (jj $repo_args log --no-graph --reversed -r 'arm_tips()' -T 'commit_id ++ "\n"')
        for n in $names
            set -l t (__deploy_ws_tips $n)
            if not set -q t[1]
                echo "deploy: workspace '$n' has no arm to deploy." >&2
                return 1
            end
            for x in $t
                contains -- $x $tips; or set -a tips $x
            end
        end
        for n in $__deploy_drop
            set -a gone (__deploy_ws_tips $n)
        end
        set -l keep
        for x in $tips
            contains -- $x $gone; or set -a keep $x
        end
        set tips $keep
    else if test $__deploy_all = 1
        set tips (jj $repo_args log --no-graph --reversed -r 'arm_tips()' -T 'commit_id ++ "\n"')
    else
        # Bare: the deployed set plus my own arm. Arms outside it are checked at their own deploy.
        set subset 1
        set tips $was
        for x in (__deploy_caller_tips)
            contains -- $x $tips; or set -a tips $x
        end
    end
    # Oldest-first by the arm's first commit (graph order on equal times), so that when two
    # arms collide the one that has been waiting longer stays in wip.
    set -l keyed
    for tip in $tips
        set -l ts (jj $repo_args log --no-graph --limit 1 -r "roots(chain($tip))" -T 'author.timestamp().format("%s")')
        set -a keyed "$ts $tip"
    end
    set -q keyed[1]; and set tips (printf '%s\n' $keyed | sort -s -n -k1,1 | string replace -r '^\S+ ' '')
    # Deployed arms merge first, so a conflict is blamed on the newcomer.
    set tips (for t in $tips; contains -- $t $was; and echo $t; end) (for t in $tips; contains -- $t $was; or echo $t; end)

    # Per-arm gate. mm_stale is not part of it (land rebases a stale arm onto main; deploy only
    # needs the arm to merge), so a main that moved never blocks the deploy.
    set -l included
    set -l excluded
    set -l ex_tip # parallel to $excluded: the arm's tip commit, and why it was left out
    set -l ex_why
    for tip in $tips
        set -l hits (jj $repo_args log --no-graph -r "mm_arm_violations($tip)" -T $line)
        if set -q hits[1]
            set -a excluded (string join \n -- "arm "(jj $repo_args log --no-graph -r $tip -T $line | string trim)" breaks the megamerge rules at:" \
                (string replace -r '^' '        ' -- $hits) | string collect)
            set -a ex_tip $tip
            set -a ex_why (__deploy_kind $tip $was)"|breaks the megamerge rules at: "(string join '; ' -- (string trim -- $hits))
        else
            set -a included $tip
        end
    end
    if set -q excluded[1]; and test $strict = 1
        for e in $excluded
            echo "deploy: $e" >&2
        end
        echo "deploy: see which rule each commit breaks: jj -R <ws> log -r 'mm_arm_violations(@)' (the guard names the rule on commit)" >&2
        return 1
    end

    # Which of the passing arms merge cleanly with main and the ones before them. Each arm is
    # added to the merge so far (which starts from main, so a stale arm that conflicts with the
    # current main is caught too) in a throwaway commit (`jj new --no-edit`: a merge that conflicts is
    # recorded, not refused); the arm whose addition conflicts is left out. The throwaway
    # commits are abandoned before anything else runs; the real wip is rebuilt flat below.
    # Strict mode skips this: the flat wip below conflicts, and the gate reports it.
    if test $strict = 0; and test (count $included) -gt 0
        set -l trials
        set -l kept
        set -l acc main
        for tip in $included
            set -l out (jj $repo_args new --no-edit -m 'wip: trial merge' $acc $tip 2>&1)
            set -l trial (string match -r 'Created new commit \S+ (\S+)' -- $out)[2]
            if test -z "$trial"
                echo "deploy: could not try merging an arm into wip: $out" >&2
                set -q trials[1]; and jj $repo_args abandon --quiet $trials 2> /dev/null
                return 1
            end
            set -a trials $trial
            if test -n "$(jj $repo_args log --no-graph -r "$trial & conflicts()" -T commit_id)"
                set -l files (jj $repo_args resolve --list -r $trial 2> /dev/null | string replace -r '\s.*' '')
                set -a excluded (string join '' "arm "(jj $repo_args log --no-graph -r $tip -T $line | string trim)" conflicts with main or the arms before it in wip, in: "(string join ', ' $files) | string collect)
                set -a ex_tip $tip
                set -a ex_why (__deploy_kind $tip $was)"|conflicts with main or the arms before it in wip, in: "(string join ', ' $files)
            else
                set -a kept $tip
                set acc $trial
            end
        end
        jj $repo_args abandon --quiet $trials; or return
        set included $kept
    end

    # Never lose an arm: only --drop takes one out. A deployed arm that is not in the new set, or the
    # caller's own arm being left out, refuses the deploy before wip or any bookmark moves.
    set -l kept_revs $included $gone
    set -l lost "($seed) ~ ::main"
    set -q kept_revs[1]; and set lost "$lost ~ ::("(string join ' | ' -- $kept_revs)")"
    set -l missing (jj $repo_args log --no-graph -r "$lost" -T $line); or return
    set -l own_out 0
    for tip in (__deploy_caller_tips)
        contains -- $tip $ex_tip; and set own_out 1
    end
    if set -q missing[1]; or test $own_out = 1; or begin
            test $__deploy_all = 0; and set -q excluded[1]
        end
        for e in $excluded
            echo "deploy: $e" >&2
        end
        if set -q missing[1]
            echo "deploy: deployed on $remote and missing from the new set:" >&2
            printf '    %s\n' $missing >&2
        end
        echo "deploy: REFUSED, $remote is unchanged. Fix the arm (stack it on the one it conflicts with), or remove one with --drop." >&2
        return 1
    end

    # wip carries the included tips and the current main (unless a tip already contains it), so
    # the deploy remote runs main plus those arms; with no arm it sits on main alone.
    set -l onto main
    if set -q included[1]
        set -l inc (string join ' | ' -- $included)
        set onto "($inc) | (main ~ ::($inc))"
    end
    # A rebase carries every bookmark on the rewritten commit. A deploy bookmark must keep naming
    # what its remote holds, so a wip that shares its commit (or is immutable through an untracked
    # remote bookmark) first moves to a new commit on the same parents.
    set -l shared (jj $repo_args log --no-graph -r wip -T 'local_bookmarks.map(|b| b.name() ++ "\n").join("")' | string match -v wip | string match -v '')
    set -l frozen (jj $repo_args log --no-graph -r 'bookmarks(exact:"wip") & untracked_remote_bookmarks()' -T 'commit_id')
    if set -q shared[1]; or test -n "$frozen"
        set -l old (jj $repo_args log --no-graph -r wip -T (string join '' $with_content))
        if set -q old[1]
            echo "deploy: wip carries content of its own; move it into an arm off main:" >&2
            printf '    %s\n' $old >&2
            return 1
        end
        set -l out (jj $repo_args new --no-edit -m 'chore: wip megamerge' "$wip[1]-" 2>&1)
        set -l fresh (string match -r 'Created new commit \S+ (\S+)' -- $out)[2]
        if test -z "$fresh"
            echo "deploy: could not create the new wip commit: $out" >&2
            return 1
        end
        jj $repo_args bookmark set wip -r $fresh --allow-backwards; or return
    end
    jj $repo_args rebase -s wip -o "$onto"; or return

    # Strict with every arm: wip's parents must be exactly the arm tips. Otherwise the deployed
    # set is checked (no conflict, no divergent copy, parents are included tips or main) plus no
    # other merge in wip's ancestry; arms outside it are not deployed, so not checked. "Behind"
    # is not a deploy failure: the rebuild just took the tips, and an arm stacked on an included
    # one that was left out is reported in the summary.
    set -l gate 'mm_wip_violations()'
    if test $strict = 0; or test $subset = 1
        set gate 'mm_deploy_broken(wip) | ((main..wip & merges()) ~ wip)'
    end
    set -l hits (jj $repo_args log --no-graph -r $gate -T $line)
    if set -q hits[1]
        echo "deploy: wip fails its gate (parents must be included arm tips or main, no other merge, no conflict, no divergent copy):" >&2
        printf '    %s\n' $hits >&2
        if test -n "$(jj $repo_args log --no-graph -r 'wip & conflicts()' -T commit_id)"
            echo "deploy: two arms change the same lines. Conflicted files:" >&2
            jj $repo_args resolve --list -r wip >&2
            echo "deploy: stack one arm on the other (jj new <tip>), or split the shared change into its own arm." >&2
        end
        return 1
    end
    set -l own (jj $repo_args log --no-graph -r wip -T (string join '' $with_content))
    if set -q own[1]
        echo "deploy: wip carries content of its own; move it into an arm off main:" >&2
        printf '    %s\n' $own >&2
        return 1
    end

    echo "deploy: wip = main + "(count $included)" arm(s), conflict-free" >&2
    if set -q excluded[1]
        echo "deploy: LEFT OUT of wip ("(count $excluded)"); fix them in their own workspaces:" >&2
        for e in $excluded
            echo "    $e" >&2
        end
    end
    # Undescribed work cannot be pushed, so it is not deployed: say so, with its workspace.
    set -l left (jj $repo_args log --no-graph -r 'left_out()' -T 'change_id.short() ++ " " ++ coalesce(working_copies, "(no workspace)") ++ " on " ++ coalesce(parents.map(|p| p.description().first_line()).join(", "), "-") ++ "\n"')
    if set -q left[1]
        echo "deploy: NOT deployed, undescribed work (describe it, then deploy again):" >&2
        printf '    %s\n' $left >&2
    end
    set -l code 0
    if test $no_push = 0
        __deploy_push $remote
        set code $status
    end
    __deploy_summary $remote $ex_tip -- $ex_why
    return $code
end

function __deploy_push --argument-names remote --description 'Point the remote-named bookmark at wip and push it; put it back when the push fails'
    set -l repo_args
    test -n "$JJ_WORKSPACE_ROOT"; and set repo_args -R "$JJ_WORKSPACE_ROOT"
    set -l desc 'description(exact:"chore: wip megamerge\n")'
    # The description is what keeps a superseded deploy merge from counting as an arm.
    if test -z "$(jj $repo_args log --no-graph -r "wip & $desc" -T commit_id)"
        jj $repo_args describe --quiet -r wip -m 'chore: wip megamerge'; or return
    end
    # An untracked remote bookmark is an immutable head: it would freeze every arm below it.
    set -l ref "remote_bookmarks(exact:\"$remote\", exact:\"$remote\")"
    if test -n "$(jj $repo_args log --no-graph -r "untracked_$ref" -T commit_id)"
        jj $repo_args bookmark track $remote --remote $remote; or return
    end
    set -l before (jj $repo_args log --no-graph -r "bookmarks(exact:\"$remote\")" -T 'commit_id ++ "\n"')
    # A conflicted bookmark has no single old target: fall back to what the remote holds.
    test (count $before) -gt 1; and set before (jj $repo_args log --no-graph -r $ref -T 'commit_id ++ "\n"')
    jj $repo_args bookmark set $remote -r wip --allow-backwards; or return
    jj $repo_args git push --bookmark $remote --remote $remote
    set -l code $status
    if test $code -ne 0
        if set -q before[1]
            jj $repo_args bookmark set $remote -r $before[1] --allow-backwards
        else
            jj $repo_args bookmark delete $remote
        end
        return $code
    end
    # Superseded deploy merges that no bookmark or working copy still reaches.
    jj $repo_args abandon --quiet -r "$desc & visible_heads() & mutable() ~ ::(bookmarks() | remote_bookmarks() | working_copies())" 2> /dev/null
    return 0
end

function __deploy_kind --argument-names tip --description 'dropped when the arm was in wip before this deploy, else excluded'
    contains -- $tip $argv[2..-1]; and echo dropped; or echo excluded
end

function __deploy_ws_tips --argument-names n --description 'Arm tips below the working copy of workspace n (none for a working copy on or above wip)'
    set -l repo_args
    test -n "$JJ_WORKSPACE_ROOT"; and set repo_args -R "$JJ_WORKSPACE_ROOT"
    set -l above (jj $repo_args log --no-graph -r "\"$n\"@ & wip_area()" -T 'commit_id ++ "\n"')
    set -q above[1]; and return 0
    jj $repo_args log --no-graph -r "arm_tips() & ::\"$n\"@" -T 'commit_id ++ "\n"'
end

function __deploy_caller_tips --description 'Arm tips below the working copy of the workspace deploy runs from (none on or above wip, or on main)'
    set -l repo_args
    test -n "$JJ_WORKSPACE_ROOT"; and set repo_args -R "$JJ_WORKSPACE_ROOT"
    set -l above (jj $repo_args log --no-graph -r '@ & wip_area()' -T 'commit_id ++ "\n"')
    set -q above[1]; and return 0
    jj $repo_args log --no-graph -r 'arm_tips() & ::@' -T 'commit_id ++ "\n"'
end

function __deploy_ws --argument-names tip --description 'Workspaces whose working copy sits on an arm tip'
    set -l repo_args
    test -n "$JJ_WORKSPACE_ROOT"; and set repo_args -R "$JJ_WORKSPACE_ROOT"
    set -l names (jj $repo_args log --no-graph -r "(working_copies() & ($tip | $tip+)) ~ wip_area()" -T 'working_copies ++ "\n"' 2> /dev/null | string replace -a '@' '' | string split ' ' | string match -v '')
    set -q names[1]; or set names -
    string join , -- $names
end

function __deploy_summary --description 'Per target remote: what was deployed, what was left out and why, what is behind'
    # argv: remote, excluded tips..., --, reasons... (parallel). Printed last, so it is the
    # first thing read after a long deploy.
    set -l remote $argv[1]
    set -l sep (contains -i -- -- $argv)
    set -l tips
    test $sep -gt 2; and set tips $argv[2..(math $sep - 1)]
    set -l whys $argv[(math $sep + 1)..-1]
    set -l repo_args
    test -n "$JJ_WORKSPACE_ROOT"; and set repo_args -R "$JJ_WORKSPACE_ROOT"
    set -l row 'commit_id ++ " " ++ change_id.short() ++ " " ++ description.first_line() ++ "\n"'
    echo "deploy: target $remote" >&2
    for r in (jj $repo_args log --no-graph -r "deployed_tips(wip)" -T $row)
        set -l f (string split -m 1 ' ' -- $r)
        echo "deploy: included  "(__deploy_ws $f[1])"  $f[2]" >&2
    end
    set -l i 0
    while test $i -lt (count $tips)
        set i (math $i + 1)
        set -l r (jj $repo_args log --no-graph -r $tips[$i] -T $row | string trim)
        set -l f (string split -m 1 ' ' -- $r)
        set -l kw (string split -m 1 '|' -- $whys[$i])
        set -l label excluded
        test $kw[1] = dropped; and set label 'dropped (was deployed)'
        set -l tail
        test $kw[1] = dropped; and set tail ' (the remote loses it)'
        echo "deploy: $label  "(__deploy_ws $f[1])"  $f[2]: $kw[2]$tail" >&2
    end
    for r in (jj $repo_args log --no-graph -r "mm_deploy_behind(wip)" -T $row)
        set -l f (string split -m 1 ' ' -- $r)
        echo "deploy: behind    "(__deploy_ws $f[1])"  $f[2]  (not in wip: deploy again)" >&2
    end
    # Evaluated on its own, not inside mm_deploy_behind (see config.toml).
    if test -n "$(jj $repo_args log --no-graph -r "mm_deploy_unpushed(\"$remote\")" -T commit_id)"
        echo "deploy: behind    -  wip differs from $remote@$remote (not pushed, or rewritten since: deploy without --no-push)" >&2
    end
end
