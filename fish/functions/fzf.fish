function fzf
    # Always disable bracketed paste queries. https://github.com/junegunn/fzf/issues/4963
    TERM_PROGRAM=Apple_Terminal command fzf $argv
end

# Use the monochrome base with ANSI input colors enabled.
set -gx FZF_DEFAULT_OPTS "--style=minimal --layout=reverse --height=~50% --min-height=0 --cycle \
    --bind=ctrl-/:toggle-preview --bind=ctrl-s:toggle-sort --no-mouse --scroll-off=0 --info=inline-right \
    --color=bw --color \
    --color=query:regular,info:italic,pointer:black,\
fg+:black:regular:strip,bg+:bright-yellow,hl+:black:regular:underline:strip"
