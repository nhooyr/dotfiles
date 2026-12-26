function gbigfiles --description 'Show the largest Git-tracked files by disk usage'
    if contains -- "$argv[1]" -h --help
        printf 'Usage: %s
Show the 16 largest Git-tracked files by disk usage under the current directory.\n' "$(status function)"
        return
    end
    git rev-parse --show-toplevel >/dev/null; or return
    git ls-files --recurse-submodules --deduplicate -z |
        perl -0ne 'chomp; print "./$_\0" if -f || -l' |
        gdu -B1 --files0-from=- |
        sort -k1,1nr -k2 |
        head -n 16 |
        gnumfmt --delimiter=\t --field=1 --to=iec
    for code in $pipestatus[1 3 -1]
        test "$code" -eq 0; or return "$code"
    end
end
