function gcd
    if contains -- "$argv" -h --help
        printf 'Usage: %s
Change to the current Git working-tree root.\n' "$(status function)"
        return
    end
    set -l git_root "$(git rev-parse --show-toplevel)"; or return 1
    if test "$(count $argv)" -gt 0
        cdc "$git_root" $argv
    else
        cd -- "$git_root"
    end
end
