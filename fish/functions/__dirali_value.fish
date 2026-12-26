# Look up the alias outside the caller's scope so its locals can't hide the path.
function __dirali_value
    if contains -- "$argv" -h --help
        printf 'Usage: %s NAME\nPrint the path stored in directory alias NAME.\n' "$(status function)"
        return 0
    end
    printf '%s\n' "$$argv[1]"
end
