function compgen
    if contains -- "$argv" -h --help
        printf 'Usage: compgen\nRegister cached flag completions for the current local script.\n'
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
    set -l stamp "$(command /usr/bin/stat -Lf '%d:%i:%z:%.9Fm:%.9Fc' -- "$script" 2>/dev/null)"
    if test -n "$stamp"; and test "$script" = "$compgen_last[1]"; and test "$stamp" = "$compgen_last[2]"
        printf '%s\n' $compgen_last[3..]
        return
    end
    set -l flags $(command "$probe" "$script"); or return
    if set -q flags[1]
        test -n "$stamp"; and set -g compgen_last "$script" "$stamp" $flags
        printf '%s\n' $flags
    end
end
