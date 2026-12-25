function jj-megamerge-guard --description 'Claude Code PreToolUse hook: block jj commands that break the megamerge workflow'
    # Exit 2 + stderr blocks; silence allows. The arm rules are revset aliases (mm_*) in
    # ~/.config/jj/config.toml; jj itself refuses to rewrite main (immutable_heads()).
    __jj_mm_scan (jq -r '.tool_input.command // ""' | string collect); or return 2
end

function __jj_mm_scan --argument-names cmd
    string match -qr '\bjj\b' -- $cmd; or return 0
    set cmd (__jj_mm_strip_heredocs $cmd | string collect)
    printf '%s' $cmd | read -lzat tokens
    set -l seg
    set -l skip 0
    for tok in $tokens ';'
        if test $skip -eq 1
            set skip 0 # the target of a bare redirection: `2>&` then `1`, `>` then a file
        else if string match -qr -- '^\d*[<>]{1,2}&?$' $tok
            set skip 1
        else if string match -qr -- '^\d*[<>]' $tok
            # redirection with its target attached: `2>/dev/null`
        else if contains -- $tok '&&' '||' ';' '|' '&' \n
            __jj_mm_check $seg; or return 1
            set seg
        else
            set -a seg $tok
        end
    end
end

function __jj_mm_strip_heredocs --argument-names cmd
    # Prints $cmd without the bodies of heredocs fed to a data tool (cat, tee, ...): their lines
    # are text, and splitting on newlines would check a body line starting with `jj` as a command.
    # The `<<TAG` line itself stays. A body fed to anything else (bash, ssh, sudo, ...), a line
    # with two heredocs, or an unterminated body stays and is scanned: a false block is safe,
    # a false allow is not.
    set -l lines (string split -- \n $cmd)
    set -l n (count $lines)
    set -l out
    set -l i 1
    while test $i -le $n
        set -l line $lines[$i]
        set -a out $line
        set i (math $i + 1)
        test (count (string match -ar -- '(?<!<)<<(?!<)' $line)) -eq 1; or continue # `<<<` is a herestring
        string match -qr -- '^(?<pre>.*?)(?<!<)<<(?<dash>-?)\s*(?<q>[\'"]?)(?<tag>[A-Za-z_]\w*)\k<q>(?<post>.*)$' $line
        or continue
        # A pipe after the tag (`cat <<EOF | bash`), a substitution around it (`bash -c "$(cat <<EOF`)
        # or an odd quote before it (`<<` inside a string) can make the body commands.
        string match -qr -- '[|(`]' "$post"; and continue
        string match -qr -- '[(`]' "$pre"; and continue
        test (math (string length -- (string replace -ra -- '[^\'"]' '' $pre)) % 2) -eq 0; or continue
        set -l words (string split -n ' ' -- (string replace -r -- '.*(&&|\|\||;)' '' $pre))
        while string match -qr '^[A-Za-z_]\w*=' -- "$words[1]"
            set -e words[1]
        end
        contains -- "$(path basename -- "$words[1]")" cat tee jq python python3 sed awk; or continue
        set -l j $i
        while test $j -le $n
            set -l l $lines[$j]
            test "$dash" = -; and set l (string replace -r -- '^\t+' '' $l)
            test "$l" = "$tag"; and break
            set j (math $j + 1)
        end
        test $j -le $n; or continue
        set i (math $j + 1)
    end
    string join \n -- $out
end

function __jj_mm_block
    printf '%s\n' 'megamerge guard blocked this jj command:' $argv >&2
    return 1
end

function __jj_mm_revs --argument-names repo revset
    jj -R $repo --ignore-working-copy --no-pager --color never log --no-graph -r $revset \
        -T 'change_id.short() ++ " " ++ description.first_line() ++ "\n"' 2>&1
end

function __jj_mm_check
    set -l seg $argv
    while string match -qr '^[A-Za-z_]\w*=' -- "$seg[1]"
        set -e seg[1] # VAR=value prefix
    end
    set -q seg[1]; or return 0
    switch (path basename -- $seg[1])
        case bash sh zsh fish
            test "$seg[2]" = -c; or return 0
            __jj_mm_scan "$seg[3]"
            return
        case jj
        case '*'
            return 0
    end

    # A version query reads no repo, so it needs no workspace and runs at the root too.
    set -l first $seg[2]
    test "$seg[2]" = -R; and set first $seg[4]
    contains -- "$first" --version -V; and return 0

    # cwd drifts between tool calls, so the workspace is always explicit.
    if test "$seg[2]" != -R; or not set -q seg[3]
        __jj_mm_block "start with jj -R /abs/workspace <command>"
        return 1
    end
    set -l repo $seg[3]
    set -l args $seg[4..-1]
    while contains -- "$args[1]" --no-pager --ignore-working-copy --color
        test "$args[1]" = --color; and set -e args[1]
        set -e args[1]
    end
    set -l sub $args[1]
    contains -- --help $args; or contains -- -h $args; or test "$sub" = help; and return 0
    # A read needs no workspace check, so its path may be a shell variable.
    if contains -- "$sub" log diff show status st evolog interdiff issues
        or contains -- "$args[1..2]" 'op log' 'op show' 'file show' 'file list' \
            'workspace list' 'workspace root' 'bookmark list' 'config list' 'config get'
        return 0
    end
    if not string match -q -- '/*' "$seg[3]"
        __jj_mm_block "jj $sub needs a literal absolute path after -R: the guard cannot expand variables, so it cannot check which workspace this changes"
        return 1
    end
    test -z "$sub"; or test "$args[1..2]" = 'workspace add'; and return 0

    # Mutations below.
    if string match -qr -- '^(-A|-B|--insert-after|--insert-before|--after|--before|-i|--interactive|--tool|--ignore-immutable|--allow-backwards)($|=)|^-[AB].' $args
        __jj_mm_block "no -A/-B (on main it rebases every arm), -i/--tool (interactive) or --ignore-immutable/--allow-backwards"
        return 1
    end
    set -l root (jj -R $repo --ignore-working-copy workspace root 2>&1)
    or begin
        __jj_mm_block "no jj workspace at $repo:" $root
        return 1
    end
    if test -d $root/.jj/repo
        __jj_mm_root_ok $repo $args
        switch $status
            case 0
                return 0
            case 2
                return 1 # the command is allowed at the root, a rule refused it (already explained)
        end
        __jj_mm_block "$root is the repo root, a read-only reference checkout. Work in your own workspace:
  jj -R $root workspace add $root/.workspaces/<name> -r main
Only these run at the root, because they touch no working copy: rebase/abandon of orphan arms,
bookmark create/set/delete (not main, wip or a deploy bookmark), workspace forget of an idle workspace."
        return 1
    end

    if contains -- $sub new edit
        __jj_mm_not_wip $repo $sub $args[2..-1]; or return 1
    end

    switch $sub
        # `new` is never checked against the arm rules: it only adds an empty commit, undone by
        # `jj abandon @`, and `commit`, `jj deploy` and `jj land` check the arm before it ships.
        # Blocking it also blocked recovery (`jj new <conflicted>`) and work on a stale arm.
        case commit ci describe desc
            set -l revs
            set -l rest $args[2..-1]
            while set -q rest[1]
                switch $rest[1]
                    case -r --revision
                        set -a revs $rest[2]
                        set -e rest[1..2]
                    case -m --message
                        set -e rest[1..2]
                    case '-*'
                        set -e rest[1]
                    case '*'
                        # commit always acts on @: its positionals are filesets, not revisions
                        contains -- $sub commit ci; or set -a revs $rest[1]
                        set -e rest[1]
                end
            end
            set -q revs[1]; or set revs @
            set -l rules mm_on_wip mm_merges mm_stale mm_conflicts mm_stacked_on mm_forked
            # describe-then-new is the everyday loop, so describe carries the arm rules that `new`
            # does not, except mm_stale and mm_forked: a message changes no parent, `jj land` rebases
            # a stale arm and `jj deploy` refuses a forked one. mm_stacked_on stays: describe rewrites
            # every commit above, so it would stale the workspaces of the arms stacked there. An arm
            # outside the deployed set, or one that grew since the deploy, is not a rule here: the
            # push gate (mm_deploy_gate) and `jj deploy` check the set.
            if contains -- $sub describe desc
                set rules mm_not_mine mm_on_wip mm_merges mm_conflicts mm_stacked_on
            end
            __jj_mm_rules $repo $revs[1] $rules
        case absorb rebase abandon squash edit split restore metaedit parallelize diffedit fix resolve sign unsign simplify-parents converge run
            __jj_mm_own_only $repo $args
        case file
            test "$args[2]" = chmod; or return 0
            __jj_mm_own_only $repo chmod $args[3..-1]
        case arrange
            __jj_mm_block "arrange is an interactive editor over the whole graph; use rebase/squash/split on my own arm"
            return 1
        case git
            test "$args[2]" = push; or return 0
            set -l names
            set -l remotes
            set -l rest $args[3..-1]
            while set -q rest[1]
                switch $rest[1]
                    case -b --bookmark
                        set -a names $rest[2]
                        set -e rest[1..2]
                    case '--bookmark=*' '-b*'
                        set -a names (string replace -r -- '^(--bookmark=|-b=?)' '' $rest[1])
                        set -e rest[1]
                    case --remote
                        set -a remotes $rest[2]
                        set -e rest[1..2]
                    case '--remote=*'
                        set -a remotes (string replace -- '--remote=' '' $rest[1])
                        set -e rest[1]
                    case --all --tracked --deleted '--revisions*' '--change*' '--named*' '-r*' '-c*'
                        __jj_mm_block "push named bookmarks only, not $rest[1]: it can carry wip or a deploy bookmark"
                        return 1
                    case '*'
                        set -e rest[1]
                end
            end
            if not set -q names[1]
                __jj_mm_block "push named bookmarks only: jj -R <ws> git push -b NAME"
                return 1
            end
            set -l deploy_names (__jj_mm_deploy_names $repo)
            or begin
                __jj_mm_block "could not list the git remotes:" $deploy_names
                return 1
            end
            for n in $names
                if string match -qr -- '[*?\[\]:|&~() ]' $n
                    __jj_mm_block "push bookmarks by exact name, not a pattern: $n"
                    return 1
                end
                if test "$n" = wip
                    __jj_mm_block "wip is local and never pushed. jj -R $repo deploy ships it as the bookmark named like the remote"
                    return 1
                end
                contains -- $n $deploy_names; or continue
                if test (count $remotes) -ne 1; or test "$remotes[1]" != "$n"
                    __jj_mm_block "deploy bookmark $n goes to the remote $n only: --remote $n"
                    return 1
                end
                # A push that leaves an arm out never runs it. The unions of the gate misbehave
                # with a remote bookmark (see config.toml), so each is its own query.
                set -l bad
                # The bookmark must name a deploy merge of its own: never wip, which holds
                # every arm, and never an arm commit.
                set -l b "bookmarks(exact:\"$n\")"
                for q in "mm_deploy_gate($b)" "mm_deploy_unpushed(\"$n\")" "$b & present(wip)" \
                    "$b ~ description(exact:\"chore: wip megamerge\n\")" "(main..$b & merges()) ~ $b"
                    set -l hits (__jj_mm_revs $repo "$q")
                    or begin
                        __jj_mm_block "could not evaluate the deploy gate:" $hits
                        return 1
                    end
                    set -a bad $hits
                end
                if set -q bad[1]
                    __jj_mm_block "$n is not what the remote $n must run (not a deploy merge of its own, an included arm grew since the deploy, it differs from the copy the remote holds, or the set holds a conflict, a merge, a divergent copy, a stale parent or undescribed work):" \
                        (string replace -r '^' '    ' -- $bad) "  fix: jj -R $repo deploy --remote $n (it merges what $n holds plus your arm, then pushes; it refuses rather than lose an arm)"
                    return 1
                end
            end
            contains -- main $names; or return 0
            set -l hits (__jj_mm_revs $repo 'mm_unpushed_forks()')
            or begin
                __jj_mm_block "could not evaluate mm_unpushed_forks():" $hits
                return 1
            end
            if set -q hits[1]
                __jj_mm_block "arms fork from unpushed main commits; pushing main leaves them on old copies:" \
                    (string replace -r '^' '    ' -- $hits) "  fix: jj -R <ws> sync in each owning workspace"
                return 1
            end
    end
end

function __jj_mm_root_ok --argument-names repo
    # Commands that may run at the repo root because they touch no working copy. Returns 0
    # (allowed), 1 (not such a command: the caller explains the root rule), 2 (such a
    # command that breaks its rule: already explained here).
    set -l args $argv[2..-1]
    switch "$args[1]"
        case rebase abandon
            set -l revs
            set -l dest 0
            set -l rest $args[2..-1]
            while set -q rest[1]
                switch $rest[1]
                    case -s --source -r --revision --revisions
                        set -q rest[2]; or break
                        set -a revs $rest[2]
                        set -e rest[1..2]
                    case -o --onto -d --destination
                        set dest 1
                        set -e rest[1..2]
                    case -b --branch
                        __jj_mm_block "at the root, rebase takes -s or -r: -b picks its roots implicitly, so they cannot be checked"
                        return 2
                    case '-*'
                        set -e rest[1]
                    case '*'
                        test "$args[1]" = abandon; and set -a revs $rest[1]
                        set -e rest[1]
                end
            end
            if not set -q revs[1]
                __jj_mm_block "name the revisions to $args[1] (-s/-r, or positional for abandon): the default is the root's working copy"
                return 2
            end
            if test "$args[1]" = rebase; and test $dest -eq 0
                __jj_mm_block "rebase needs a destination: -o main"
                return 2
            end
            set -l union (string join ' | ' -- '('$revs')')
            set -l found (__jj_mm_revs $repo "$union")
            or begin
                __jj_mm_block "could not evaluate the revisions; pass literal revsets:" $found
                return 2
            end
            if not set -q found[1]
                __jj_mm_block "no revision matches "(string join ' ' -- $revs)
                return 2
            end
            if test "$args[1]" = rebase
                __jj_mm_keeps_parents $repo "$union" $args[2..-1]; or return 2
            end
            # The named revisions must be orphan arms. Rewriting one also rewrites its
            # descendants; wip and what sits above it carry no content of their own (the next
            # `jj wip` rebuilds them), so only those descendants are exempt.
            set -l hits (__jj_mm_revs $repo "(($union) ~ orphan_arms()) | (($union):: ~ orphan_arms() ~ wip_area())")
            or begin
                __jj_mm_block "could not evaluate orphan_arms():" $hits
                return 2
            end
            if set -q hits[1]
                __jj_mm_block "at the root only orphan arms (no workspace sits on them) may be rewritten; these are not:" \
                    (string replace -r '^' '    ' -- $hits)
                return 2
            end
            return 0
        case bookmark
            contains -- "$args[2]" create set delete; or return 1
            set -l names
            set -l rest $args[3..-1]
            while set -q rest[1]
                switch $rest[1]
                    case -r --revision
                        set -e rest[1..2]
                    case '-*'
                        set -e rest[1]
                    case '*'
                        set -a names $rest[1]
                        set -e rest[1]
                end
            end
            if not set -q names[1]
                __jj_mm_block "name the bookmark"
                return 2
            end
            set -l deploy_names (__jj_mm_deploy_names $repo)
            or begin
                __jj_mm_block "could not list the git remotes:" $deploy_names
                return 2
            end
            for n in $names
                if contains -- $n main wip $deploy_names; or string match -qr -- '[*:?\[]' $n
                    __jj_mm_block "at the root, bookmarks other than main, wip and the deploy bookmarks, by exact name: $n"
                    return 2
                end
            end
            return 0
        case workspace
            test "$args[2]" = forget; or return 1
            set -l names (string match -v -- '-*' $args[3..-1])
            if not set -q names[1]
                __jj_mm_block "name the workspace to forget (the default is the root itself)"
                return 2
            end
            for n in $names
                if test "$n" = default
                    __jj_mm_block "default is the repo root workspace"
                    return 2
                end
                # A workspace with uncommitted edits would lose them.
                set -l idle (__jj_mm_revs $repo "\"$n\"@ & empty()")
                if not set -q idle[1]
                    __jj_mm_block "workspace $n is unknown or has uncommitted edits; commit or discard them there first"
                    return 2
                end
            end
            return 0
    end
    return 1
end

function __jj_mm_keeps_parents --argument-names repo union --description 'Block a rebase of a merge onto a single destination'
    # $argv[3..-1] are the rebase arguments. 0 allowed, 1 blocked (already explained).
    set -l onto (string match -r -- '^(-[od].*|--(onto|destination)(=.*)?)$' $argv[3..-1] | string match -- '-*')
    test (count $onto) -ge 2; and return 0
    set -l hits (__jj_mm_revs $repo "roots($union) & merges() ~ wip_area()")
    or begin
        __jj_mm_block "could not evaluate the revisions rebase rewrites; pass literal revsets:" $hits
        return 1
    end
    set -q hits[1]; or return 0
    __jj_mm_block "rebasing a merge onto one destination drops its other parent:" \
        (string replace -r '^' '    ' -- $hits) "  fix: jj -R $repo upstream"
    return 1
end

function __jj_mm_deploy_names --argument-names repo --description 'Deploy bookmark names: every git remote but origin and upstream'
    set -l listed (jj -R $repo --ignore-working-copy --no-pager --color never git remote list 2>&1)
    or begin
        printf '%s\n' $listed
        return 1
    end
    string replace -r '\s.*' '' -- $listed | string match -v -r '^(origin|upstream|git)?$'
    return 0
end

function __jj_mm_rules --argument-names repo rev
    set -l failed
    for rule in $argv[3..-1]
        set -l expr "$rule($rev)"
        # My own arm tip sits above my mid-arm commits; only tips outside ::@ are other arms.
        # Left out of the alias: deploy evaluates it with no meaningful @.
        test $rule = mm_stacked_on; and set expr "mm_stacked_on($rev) ~ ::@"
        set -l hits (__jj_mm_revs $repo "$expr")
        or begin
            __jj_mm_block "could not evaluate $rule($rev); pass literal revisions:" $hits
            return 1
        end
        set -q hits[1]; and set -a failed "- $rule: "(__jj_mm_explain $rule $repo | string collect) \
            (string replace -r '^' '    ' -- $hits)
    end
    set -q failed[1]; or return 0
    __jj_mm_block "$rev breaks the megamerge rules:" $failed
end

function __jj_mm_explain --argument-names rule repo
    switch $rule
        case mm_on_wip
            echo "on or above wip. Nothing sits there: wip is rebuilt by jj wip, sync and land. Move any edit into my arm
  (jj -R $repo squash --into <my tip>), then jj -R $repo new <my tip>.
  New arms start from main: jj -R $repo new main"
        case mm_merges
            echo "a merge inside the arm. An arm is one linear chain off main; its only merge may be its root,
  of the current main and upstream. fix: jj -R $repo upstream"
        case mm_stale
            echo "the arm does not start on the current main. fix: jj -R $repo sync"
        case mm_conflicts
            echo "conflicted commits in the arm. Resolve them in the arm first."
        case mm_stacked_on
            echo "other arms' tips sit above this commit. Continue on the arm tip (jj new <tip>) or start a new arm (jj new main)."
        case mm_forked
            echo "the arm shares commits with another arm that is not its base. A deliberate stack sits on the other arm's TIP (jj new <tip>)."
        case mm_not_mine
            echo "not a commit of my arm. Describe only your own commits: @ or chain(@)."
    end
end

function __jj_mm_not_wip --argument-names repo sub
    # `new`/`edit` whose revision resolves to wip put @ on or above wip. wip is rebuilt from
    # any workspace, so such an @ goes stale each time and cannot absorb into peer
    # arms (absorb/rebase/squash only rewrite my own arm). Read-only commands on wip are fine.
    set -l rest $argv[3..-1]
    set -l revs
    while set -q rest[1]
        switch $rest[1]
            case -m --message
                set -e rest[1..2]
            case -r --revision -o --onto -d --destination
                set -a revs $rest[2]
                set -e rest[1..2]
            case '-*'
                set -e rest[1]
            case '*'
                set -a revs $rest[1]
                set -e rest[1]
        end
    end
    set -q revs[1]; or return 0
    # A revset jj rejects makes the command itself fail, so an evaluation error is no block.
    set -l hits (__jj_mm_revs $repo "(("(string join ') | (' -- $revs)")) & wip_area()"); or return 0
    set -q hits[1]; or return 0
    __jj_mm_block "jj $sub $revs puts @ on wip. Scratch work on wip goes stale on every rebuild (any peer's jj wip, sync or land), and it can no longer be absorbed into peer arms: absorb, rebase and squash only rewrite my own arm." \
        "  fix: to resolve a conflict with another arm, rebase my own arm onto that arm's tip in my workspace:" \
        "    jj -R $repo rebase -s 'roots(chain(@))' -o <other arm tip>, resolve, then commit." \
        "  read-only is fine: jj -R $repo log -r wip, jj -R $repo diff -r wip"
    return 1
end

function __jj_mm_own_only --argument-names repo
    # absorb/rebase/abandon/squash, and edit/split/restore/metaedit/parallelize/diffedit/fix/
    # resolve/sign/unsign/simplify-parents/converge/run/file chmod (the other subcommands of
    # `jj help` that change an existing commit; duplicate and revert only add commits), rewrite
    # the commits they touch and every descendant. Only the
    # workspace that owns an arm may do that: a peer's workspace would go stale under it and its
    # arm would change without its owner knowing. Allowed targets: my arm (chain(@)), orphan arms
    # (nobody to go stale) and wip with what sits above it (rebuilt, not owned).
    # Same contract as __jj_mm_root_ok: 0 allowed, 1 blocked (already explained).
    set -l sub $argv[2]
    set -l rest $argv[3..-1]
    set -l from
    set -l into
    set -l revs
    while set -q rest[1]
        set -l a $rest[1]
        set -l val
        # --opt=value and -tVALUE carry their value; --opt VALUE takes the next word.
        if string match -qr -- '^--[a-z-]+=' $a
            set val (string replace -r '^[^=]*=' '' -- $a)
            set a (string replace -r '=.*' '' -- $a)
            set -e rest[1]
        else if string match -qr -- '^-[fstrbdoRcj].' $a
            set val (string sub -s 3 -- $a)
            set a (string sub -l 2 -- $a)
            set -e rest[1]
        else if contains -- $a -f --from -t --into --to -s --source -r --revision --revisions -b --branch -m --message -o --onto -d --destination -c --changes-in -j --jobs --author --author-timestamp
            set val $rest[2]
            set -e rest[1..2]
        else
            set -e rest[1]
            # abandon, edit, metaedit and parallelize take their revisions positionally; for the
            # others a bare word is a fileset (or the command `run` executes).
            if contains -- $sub abandon edit metaedit parallelize; and not string match -q -- '-*' $a
                set -a revs $a
            end
            continue
        end
        switch $a
            case -f --from
                set -a from $val
            case -t --into --to
                set -a into $val
            case -s --source -r --revision --revisions -c --changes-in
                set -a revs $val
            case -b --branch
                set -a revs "(main..$val ~ upstream_trunk())::"
        end
    end
    # What each command rewrites, by its default source: absorb and squash take @ (squash
    # folds it into @-), rebase takes the branch @, abandon takes @.
    set -l union
    switch $sub
        case absorb
            set -q from[1]; or set from @
            # Only the ancestors of the source that --into names (default: every mutable one).
            set -q into[1]; or set into 'mutable()'
            set union "(("(string join ' | ' -- $into)") & ::("(string join ' | ' -- $from)") & mutable()) | ("(string join ' | ' -- $from)")"
        case squash
            if set -q revs[1]
                set union "(("(string join ' | ' -- $revs)") | ("(string join ' | ' -- $revs)")-) & mutable()"
            else
                set -q from[1]; or set from @
                set -q into[1]; or set into "("(string join ' | ' -- $from)")-"
                set union "(("(string join ' | ' -- $from)") | ("(string join ' | ' -- $into)")) & mutable()"
            end
        case rebase
            set -q revs[1]; or set revs '(main..@ ~ upstream_trunk())::'
            # -s/-r name roots; their descendants move too (-b already carries its own ::).
            set union "("(string join ' | ' -- $revs)")"
        case abandon
            set -q revs[1]; or set revs @
            set union "("(string join ' | ' -- $revs)")"
        case '*'
            # restore and diffedit rewrite their --into/--to side; the other commands their revisions.
            set -a revs $into
            # Without a revision these default to my @, except the ones whose own default revset
            # reaches every mutable commit through wip.
            if not set -q revs[1]
                set revs @
                contains -- $sub sign unsign simplify-parents converge run; and set revs 'mutable()'
            end
            set union "("(string join ' | ' -- $revs)")"
    end
    if test $sub = rebase
        __jj_mm_keeps_parents $repo "$union" $argv[3..-1]; or return 1
    end
    # On a scratch above wip I have no arm of my own: everything below wip is a peer's.
    set -l mine 'chain(@)'
    set -l above (__jj_mm_revs $repo '@ & wip_area()')
    set -q above[1]; and set mine 'none()'
    set -l hits (__jj_mm_revs $repo "(($union)::) ~ ($mine) ~ orphan_arms() ~ wip_area()")
    or begin
        __jj_mm_block "could not evaluate the revisions $sub rewrites; pass literal revsets:" $hits
        return 1
    end
    if set -q hits[1]
        __jj_mm_block "$sub would rewrite commits that are not in my arm (only the owning workspace rewrites an arm; orphan arms are free):" \
            (string replace -r '^' '    ' -- $hits) "  fix: run it in the workspace that owns the arm, or ask that workspace's agent"
        return 1
    end
end
