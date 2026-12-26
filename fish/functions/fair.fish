function fair --description 'Create empty commits or sort existing commits by date'
    set -l arguments $argv
    argparse --ignore-unknown h/help sort -- $argv; or return
    if set -ql _flag_sort; and not set -ql _flag_help; and not set -q argv[1]
        cd -- "$fair"; or return
    end
    FAIR_COMMAND="$(status function)" fair="$fair" "$dotfiles/fish/functions/fair.pl" $arguments
end
