function __jj_fzf --argument-names kind --description 'fzf picker of jj revisions or bookmarks, inserted at the cursor'
    # Usage: __jj_fzf revisions|bookmarks
    # Replaces the current token with the selected change ids or bookmark names
    # (Tab selects several), keeping a revset prefix such as `main..` or `::`.
    # Reads the repository without snapshotting the working copy. Outside a jj
    # repository it prints a message and leaves the command line unchanged.
    set -l jj jj --ignore-working-copy --color=always
    if not $jj root >/dev/null 2>&1
        __fish_echo echo 'not in a jj repository'
        commandline -f repaint
        return 1
    end

    set -l list
    set -l preview
    switch "$kind"
        case revisions
            set list log --no-graph -r 'all()' -n 2000 -T 'if(divergent, commit_id.shortest(8), change_id.shortest(8)) ++ "\t" ++ committer.timestamp().ago() ++ "  " ++ if(bookmarks, bookmarks.join(" ") ++ " ") ++ if(description, description.first_line(), "(no description)") ++ "\n"'
            set preview 'jj --ignore-working-copy --color=always show --stat -r {1}'
        case bookmarks
            set list bookmark list --all-remotes -T 'if(remote != "git", name ++ if(remote, "@" ++ remote) ++ "\t" ++ if(normal_target, normal_target.description().first_line()) ++ "\n")'
            set preview 'jj --ignore-working-copy --color=always log -n 20 -r ::{1}'
        case '*'
            echo "__jj_fzf: unknown kind: $kind" >&2
            return 2
    end

    set -l token (commandline -t)
    set -l parts (string match -r '^(.*(?:\.\.|::|[|&~(=]))?(.*)$' -- "$token")
    set -l prefix $parts[2]
    set -l query $parts[-1]
    if test (count $parts) -lt 3
        set prefix ''
    end

    set -l selection ($jj $list 2>/dev/null | fzf --ansi --multi --no-sort --delimiter \t \
        --query "$query" --prompt "$kind> " \
        --preview "$preview" --preview-window 'right,50%,<100(hidden)')
    if set -q selection[1]
        set -l names
        for row in $selection
            set -a names (string split -f1 \t -- $row)
        end
        commandline -rt -- "$prefix"(string join ' ' -- (string escape -n -- $names))' '
    end
    commandline -f repaint
end
