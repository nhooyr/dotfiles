# Shared cache operations, sourced by the Fish prompt and Neovim when needed.
function git_prompt_directory --argument-names root
    test -n "$root"; or return
    set -l directory "$root/.git"
    if test -f "$directory"
        read -l target <"$directory"; or return
        set directory "$(string match -rg '^gitdir: (.+)$' -- "$target")"; or return
        if not string match -q '/*' -- "$directory"
            set directory "$root/$directory"
        end
    end
    test -d "$directory"; and printf '%s\n' "$directory"
end

function git_prompt_identity --argument-names root
    set -l directory "$(git_prompt_directory "$root")"; or return
    command perl -e '
        my @s = stat $ARGV[0];
        print "$s[0]:$s[1]" if @s;
    ' "$directory"
end

function git_prompt_cache --argument-names root value identity
    set -l directory "$(git_prompt_directory "$root")"; or return 75
    set -l cache "$directory/fish_prompt"
    set -l saved
    if test -r "$cache"
        set saved "$(string collect < "$cache")"
    end
    set -l temporary
    set -l ready 0
    if test "$saved" != "$value"; and test -w "$directory"
        set temporary "$(command mktemp "$directory/fish_prompt.XXXXXX")"
        if test -n "$temporary"; and printf '%s' "$value" >"$temporary"
            set ready 1
        end
    end
    set -l code 0
    if test -n "$identity"; and test "$identity" != "$(git_prompt_identity "$root")"
        set code 75
    else if test "$ready" -eq 1
        command mv -f -- "$temporary" "$cache"
    end
    if test -n "$temporary"
        command rm -f -- "$temporary"
    end
    return "$code"
end
