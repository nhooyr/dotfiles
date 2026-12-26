function dirali --argument-names target
    if contains -- "$argv" -h --help
        printf 'Usage: %s PATH\nPrint PATH using directory aliases.\n' "$(status function)"
        return 0
    end
    set -l aliased "$target"
    set -l longest 0
    for name in $diralis
        set -l source "$(__dirali_value "$name")"
        test -n "$source"; or continue
        if not string match -q '/*' -- "$source"
            printf 'dirali: alias %s requires an absolute path: %s\n' "$name" "$source" >&2
            return 1
        end
        set -l cache __dirali_$name
        set -l patterns $$cache
        # Registration also clears the cache after an alias is retargeted.
        if not set -q patterns[1]; or test "$patterns[1]" != "$source"
            test -d "$source"; or continue
            set -l directory "$(path dirname -- "$source/.")"
            set -l resolved "$(path resolve -- "$directory")"; or continue
            set -l paths "$directory"
            test "$resolved" = "$directory"; or set -a paths "$resolved"
            # Capture the directory and suffix together, respecting path boundaries.
            set patterns "$source"
            for path in $paths
                if test "$path" = /
                    set -a patterns '^(/)(.*)$'
                else
                    set -a patterns '^('$(string escape --style=regex -- "$path")')(/.*)?$'
                end
            end
            set -g "$cache" $patterns
        end
        for pattern in $patterns[2..]
            set -l match $(string match -rg -- "$pattern" "$target"); or continue
            set -l length $(string length -- "$match[1]")
            test "$length" -gt "$longest"; or continue
            set -l direnv '$'$name
            test "$name" = HOME; and set direnv '~'
            set -l suffix "$match[2]"
            if test "$match[1]" = /; and test -n "$suffix"
                set suffix "/$suffix"
            end
            set aliased "$direnv$suffix"
            set longest "$length"
        end
    end
    printf '%s\n' "$aliased"
end
