function gg --wraps 'git grep -IE --untracked'
    set -l ignore_case
    __grep_smart_case $argv; and set ignore_case -i
    git grep -IE --untracked $ignore_case $argv
end
