function gby
    argparse --max-args 0 h/help f/force -- $argv; or return
    if set -ql _flag_help
        printf 'Usage: %s [-f|--force]
Fetch and prune all remotes, then delete branches whose upstream is gone.
Use --force to delete branches even when they are not merged.\n' "$(status function)"
        return
    end
    set -l delete_flag -d
    set -ql _flag_force; and set delete_flag -D
    for branch in main master
        if git show-ref --verify --quiet "refs/heads/$branch"
            if test "$(git symbolic-ref --quiet HEAD)" != "refs/heads/$branch"
                git switch "$branch"; or return
            end
            break
        end
    end
    git fetch --prune --all
    and LC_ALL=C git for-each-ref --format='%(refname:lstrip=2)%09%(upstream:track)%09%(worktreepath)' refs/heads |
        awk -F '\t' '$2 == "[gone]" && $3 == "" {printf "%s%c", $1, 0}' |
        xargs -0 -r git branch "$delete_flag" --
end
