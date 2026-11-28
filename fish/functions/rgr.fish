function rgr --description 'Replace text in files found by ripgrep' --argument-names pattern replacement
    set -l usage 'Usage: rgr PATTERN REPLACEMENT [PATH ...]
Replace extended regular expression matches using sed replacement syntax.
Lowercase patterns ignore case. Original files are saved with a .bak suffix.'
    if contains -- "$pattern" -h --help
        printf '%s\n' "$usage"
        return 0
    end
    if not set -q argv[2]
        printf '%s\n' "$usage" >&2
        return 2
    end

    set -l flags g
    __grep_smart_case -- "$pattern"; and set flags gi
    set -l paths $argv[3..]
    set -q paths[1]; or set paths .
    rg -l0 -e "$pattern" -- $paths |
        path resolve -zZ | path sort -uzZ |
        xargs -0 -r sed -i.bak -Ee 's'\x1F"$pattern"\x1F"$replacement"\x1F"$flags" --
end
