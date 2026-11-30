# Label the Rex pane of an interactive fish with the project it is in: the name
# of the enclosing jj or git repository, "<repo>:<name>" inside a jj workspace at
# <repo>/.workspaces/<name>, else the directory's own name, "~" for home.
#
# Active only inside a Rex pane (REX_BLOCK set) with `rex` on PATH. Renames the
# pane at startup and on each directory change that changes the label, replacing
# any label it had. A failed or slow (over 1s) rename is silent and retried on
# the next directory change.

status is-interactive; and set -q REX_BLOCK; and type -q rex; or exit

function __rex_label --argument-names path --description 'Project label of a directory'
    set -l dir $path
    while test -n "$dir" -a "$dir" != /
        if test -e $dir/.jj/working_copy/checkout -o -e $dir/.git
            set -l parts (string match -r '^(.*)/\.workspaces/([^/]+)$' -- $dir)
            and echo (path basename -- $parts[2]):$parts[3]
            or path basename -- $dir
            return
        end
        set dir (string replace -r '/[^/]*$' '' -- $dir)
    end
    if test "$path" = "$HOME"
        echo '~'
    else
        path basename -- $path
    end
end

function __rex_label_pane --on-variable PWD --description 'Rename the Rex pane after PWD'
    set -l label (__rex_label $PWD)
    test "$label" = "$__rex_last_label"; and return
    command rex block rename --autostart=false --timeout 1s $REX_BLOCK $label >/dev/null 2>&1
    and set -g __rex_last_label $label
end

__rex_label_pane
