function bigfiles --description 'Show the largest files by disk usage'
    if contains -- "$argv[1]" -h --help
        printf '%s\n' 'Usage: bigfiles
Show the 16 largest files by disk usage under the current directory.'
        return
    end
    command find . '(' -type f -o -type l ')' -print0 |
        gdu -B1 --files0-from=- |
        sort -k1,1nr -k2 |
        head -n 16 |
        gnumfmt --delimiter=\t --field=1 --to=iec
    for code in $pipestatus[2 -1]
        test "$code" -eq 0; or return "$code"
    end
end
