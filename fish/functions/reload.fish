function reload
    if contains -- "$argv" -h --help
        printf 'Usage: %s\nReload Fish configuration and merge history outside private mode.\n' "$(status function)"
        return 0
    end
    for path in $compgen_paths
        complete -e -p "$path"
        set -eg "__compgen_cache_$(string escape --style=var -- "$path")"
    end
    set -eg compgen_paths; or true
    source "$__fish_config_dir/config.fish"; or return
    if not set -q fish_private_mode
        history merge
    end
end
