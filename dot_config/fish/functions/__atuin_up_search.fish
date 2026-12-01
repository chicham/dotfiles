# Like fish's up arrow, with atuin's fuzzy search over the global history: the
# command line is the query, and each press replaces it with the next older
# match, without opening a picker.
function __atuin_up_search --description 'up-arrow: recall the next older fuzzy match from the atuin history'
    # Inside the completion pager or a history search the arrow keeps its
    # native meaning.
    if commandline --search-mode; or commandline --paging-mode
        commandline -f up-or-search
        return
    end
    if not __atuin_up_active
        # In a multi-line command being edited the arrow moves the cursor.
        if test (commandline -L) -gt 1
            commandline -f up-or-search
            return
        end
        set -l buffer (commandline -b | string collect)
        set -g __atuin_up_query "$buffer"
        set -g __atuin_up_matches
        set -g __atuin_up_offset 0
        set -g __atuin_up_index 0
    end

    set -l next (math $__atuin_up_index + 1)
    while test $next -gt (count $__atuin_up_matches)
        # atuin pages from the newest rows but ranks a fuzzy page by match
        # quality, so each page is put back in time order.
        set -l page (atuin search --search-mode fuzzy --filter-mode global \
            --limit 100 --offset $__atuin_up_offset --print0 \
            --format '{time}'\x1f'{command}' -- "$__atuin_up_query" 2>/dev/null \
            | env LC_ALL=C sort -z -r | perl -0 -pe 's/^[^\x1f]*\x1f//' | string split0)
        # No older row: stay on the oldest match.
        test (count $page) -gt 0; or return
        set -g __atuin_up_offset (math $__atuin_up_offset + (count $page))
        for match in $page
            if test "$match" != "$__atuin_up_query"; and not contains -- "$match" $__atuin_up_matches
                set -g -a __atuin_up_matches $match
            end
        end
    end
    set -g __atuin_up_index $next
    set -g __atuin_up_shown $__atuin_up_matches[$next]
    commandline -r -- $__atuin_up_shown
end
