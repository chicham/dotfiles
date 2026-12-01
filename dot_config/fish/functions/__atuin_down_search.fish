function __atuin_down_search --description 'down-arrow: go back to newer up-arrow matches, then to the typed text'
    if commandline --search-mode; or commandline --paging-mode; or not __atuin_up_active
        commandline -f down-or-search
        return
    end
    set -g __atuin_up_index (math $__atuin_up_index - 1)
    if test $__atuin_up_index -gt 0
        set -g __atuin_up_shown $__atuin_up_matches[$__atuin_up_index]
    else
        set -g __atuin_up_shown $__atuin_up_query
    end
    commandline -r -- $__atuin_up_shown
end
