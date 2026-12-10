function git
    command git $argv
    set -l code "$status"
    # Quitting the pager may close the pipe before Git finishes.
    test "$code" -eq 141; and isatty stdout; and return 0
    return "$code"
end
