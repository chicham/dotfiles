#!/usr/bin/env -S fish --no-config
# Preview for fzf's Ctrl+T and Alt+Shift+C pickers: a two-level tree for a
# directory, else the file by type. fzf runs previews in $SHELL, which cannot
# see fish functions, hence a script.
set -p fish_function_path (path dirname (status dirname))/functions
set -l target $argv[1]
if test -d "$target"
    if command -q eza
        eza --tree --level=2 --color=always --group-directories-first -- $target
    else
        ls -1A -- $target
    end
else
    _fuzzy_complete_preview_file $target
end
