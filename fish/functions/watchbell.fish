function watchbell --argument-names pattern
    if contains -- "$argv" -h --help
        printf 'Usage: %s [PATTERN]\nWatch the current directory recursively, printing matching changes and ringing the bell.\n' "$(status function)"
        return 0
    end
    if test -z "$pattern"
        set pattern '.*'
    end
    set -l last_path
    fswatch -r0 --batch-marker='' -e '.*' -i "$pattern" . | while read -zl path
        if test -z "$path"
            if test -n "$last_path"
                printf '\a'
                set last_path ''
            end
        else
            set path "$(string replace "$PWD/" '' "$path")"
            if test "$path" = "$last_path"
                continue
            end
            if test "$(path basename -- "$path")" = 4913
                continue
            end
            set last_path "$path"
            printf '+%s %s\n' "$(date '+%X')" "$path"
        end
    end
    return "$pipestatus[1]"
end
