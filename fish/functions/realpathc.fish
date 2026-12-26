function realpathc --argument-names path --description 'Print and copy an absolute pathname'
    if test -z "$path"
        set path .
    end
    if contains -- "$argv" -h --help
        printf 'Usage: %s PATH\nPrint and copy the resolved path to the clipboard.\n' "$(status function)"
        return 0
    end
    set -l resolved "$(realpath -- "$path")"; or return
    printf '%s\n' "$resolved" | hpath | pbc
end
