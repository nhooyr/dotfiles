function compgen
    if contains -- "$argv" -h --help
        printf 'Usage: %s\nRegister cached flag completions for the current local script.\n' "$(status function)"
        return 0
    end
    set -l token "$(commandline -ct)"
    test -z "$token"; or string match -q -- '-*' "$token"; or return
    set -l tokens $(commandline -xpc)
    contains -- -- $tokens; and return
    set -l path "$tokens[1]"
    string match -q '*/*' -- "$path"; or return
    test -f "$path"; and test -x "$path"; or return
    if not string match -q '/*' -- "$path"
        set path "$(path resolve -- "$path")"; or return
    end
    test -n "$(complete -c "$path")"; and return
    set -l name "$(path basename -- "$path")"
    set -l arguments "$(string join ' ' -- $(string escape -- "$dotfiles/fish/compgen.pl" "$path"))"
    # Fish autoloads native completions before evaluating this condition.
    complete -p "$path" -n 'test -z "$(commandline -ct)"; or string match -q -- "-*" "$(commandline -ct)"; and not contains -- -- $(commandline -xpc)' \
        -n "not complete -c $(string escape -- "$name") | string length -q" \
        -a "\$(__compgen_flags $arguments)"
    set -ga compgen_paths "$path"
end

function __compgen_flags --argument-names probe script
    set -l cache "__compgen_cache_$(string escape --style=var -- "$script")"
    set -l cached $$cache
    if set -q cached[1]
        set -l fields $(command /usr/bin/stat -Lf '%d:%i:%z:%.9Fm:%.9Fc' -- "$script" 2>/dev/null | string split :)
        # Format the timestamps with the same floating-point precision as Perl.
        if set -q fields[5]; and test "$cached[1]" = "$(LC_ALL=C printf '%s:%s:%s:%.9f:%.9f' $fields)"
            printf '%s\n' $cached[2..]
            return
        end
    end
    set -l result $(COMPGEN_STAMP=1 command "$probe" "$script"); or return
    set -q result[2]; or return
    set -g "$cache" $result
    printf '%s\n' $result[2..]
end
