function __atuin_fzf_up --description 'up-arrow: fzf picker of the commands starting with the typed text, newest first'
    # Same guard as atuin's own up binding: inside the completion pager or a
    # history search the arrow keeps its native meaning.
    if commandline --search-mode; or commandline --paging-mode
        up-or-search
        return
    end
    # In a multi-line command line the arrow must still move the cursor.
    if test (commandline -L) -gt 1
        up-or-search
    else
        __atuin_fzf_search global prefix
    end
end
