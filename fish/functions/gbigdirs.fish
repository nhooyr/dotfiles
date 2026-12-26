function gbigdirs --description 'Show the largest directories using Git-tracked files'
    if contains -- "$argv" -h --help
        printf 'Usage: %s
Show the largest top-level directories using files tracked by Git.\n' "$(status function)"
        return
    end
    git rev-parse --show-toplevel >/dev/null; or return
    git ls-files --recurse-submodules --deduplicate -z |
        perl -0ne 'print "./$_" if -f $_ || -l $_' |
        gdu -B1 --files0-from=- |
        awk -F '\t' '
            {
                size = $1
                path = substr($0, index($0, "\t") + 1)
                sub(/^\.\//, "", path)
                total += size
                if (sub(/\/.*/, "", path)) sizes[path] += size
            }
            END {
                printf "%.0f\t.\n", total
                for (dir in sizes)
                    printf "%.0f\t./%s\n", sizes[dir], dir
            }
        ' |
        sort -k1,1nr -k2 |
        head -n 16 |
        gnumfmt --delimiter=\t --field=1 --to=iec
    for code in $pipestatus
        contains -- "$code" 0 141; or return "$code"
    end
end
