function __atuin_up_active --description 'true while the command line shows a match recalled by the up arrow'
    # An empty command line substitutes to nothing: the quotes keep it an argument.
    set -l buffer (commandline -b | string collect)
    set -q __atuin_up_index; and test $__atuin_up_index -gt 0
    and test "$buffer" = "$__atuin_up_shown"
end
