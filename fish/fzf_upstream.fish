# Upstream helpers from fzf 0.75.0 (MIT):
# https://github.com/junegunn/fzf/blob/v0.75.0/shell/key-bindings.fish
# https://github.com/junegunn/fzf/blob/v0.75.0/shell/completion.fish
# The MIT License (MIT)
#
# Copyright (c) 2013-2026 Junegunn Choi
#
# Permission is hereby granted, free of charge, to any person obtaining a copy
# of this software and associated documentation files (the "Software"), to deal
# in the Software without restriction, including without limitation the rights
# to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
# copies of the Software, and to permit persons to whom the Software is
# furnished to do so, subject to the following conditions:
#
# The above copyright notice and this permission notice shall be included in
# all copies or substantial portions of the Software.
#
# THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
# IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
# FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
# AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
# LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
# OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN
# THE SOFTWARE.

function __fzf_defaults
    # $argv[1]: Prepend to FZF_DEFAULT_OPTS_FILE and FZF_DEFAULT_OPTS
    # $argv[2..]: Append to FZF_DEFAULT_OPTS_FILE and FZF_DEFAULT_OPTS
    test -n "$FZF_TMUX_HEIGHT"; or set -l FZF_TMUX_HEIGHT 40%
    string join ' ' -- \
        "--height $FZF_TMUX_HEIGHT --min-height=20+ --bind=ctrl-z:ignore" $argv[1] \
        (test -r "$FZF_DEFAULT_OPTS_FILE"; and string join -- ' ' <$FZF_DEFAULT_OPTS_FILE) \
        $FZF_DEFAULT_OPTS $argv[2..]
end

function __fzfcmd
    test -n "$FZF_TMUX_HEIGHT"; or set -l FZF_TMUX_HEIGHT 40%
    if test -n "$FZF_TMUX_OPTS"
        echo "fzf-tmux $FZF_TMUX_OPTS -- "
    else if test "$FZF_TMUX" = 1
        echo "fzf-tmux -d$FZF_TMUX_HEIGHT -- "
    else
        echo fzf
    end
end

function __fzf_parse_commandline -d 'Return the directory, query and option prefix as NUL-separated fields'
    set -l fzf_query ''
    set -l prefix ''
    set -l dir '.'

    set -l -- match_regex '(?<fzf_query>.*)$'
    set -l -- prefix_regex '^-[^\\s=]+=|^-(?!-)\\S'

    # Don't use an option prefix after a standalone -- token.
    not commandline -xpc | string match -q -- --
    and set -- match_regex "(?<prefix>$prefix_regex)?$match_regex"

    # Split any option prefix from the expanded token.
    string match -q -r -- "$match_regex" "$(commandline --current-token --tokens-expanded)"

    if test -n "$fzf_query"
        # Keep link/.. intact while finding the longest existing directory.
        set -- dir "$fzf_query"
        while not path is -d -- "$dir"
            set -l parent $(path dirname -Z -- "$dir" | string split0)
            test "$parent" = "$dir"; and break
            set -- dir "$parent"
        end

        if test "$dir" != .; or string match -qr -- '^\\.(/|$)' "$fzf_query"
            string match -q -r -- '^'$(string escape --style=regex -- "$dir")'/*(?<fzf_query>.*)' "$fzf_query"
        end
    end

    printf '%s\0' "$dir" "$fzf_query" "$prefix"
end

function fzf-history-widget -d "Show command history"
    set -q fish_history; and set --function --export fish_history "$fish_history"
    set -l -- command_line (commandline)
    set -l -- current_line (commandline -L)
    set -l -- total_lines (count $command_line)
    set -l -- fzf_query (string escape -- $command_line[$current_line])
    # Pass the current colors to the preview's fish_indent builtin.
    set -l -- color_init "$(for name in $(set --names | string match -- 'fish_color_*')
        string join ' ' -- set -g -- "$name" $(string escape -- $$name)
    end)"
    set -l -- fzf_shell $(string join ' ' -- $(string escape -- $(status fish-path) -C "$color_init" -c))

    set -lx -- FZF_DEFAULT_COMMAND "builtin history -z --show-time=(set_color $fish_color_comment 2>/dev/null; or set_color normal)\"%F %a %T%t%s%t\"(set_color normal)"

    # Enable syntax highlighting colors on fish v4.3.3 and newer
    if string match -qr -- '^\\d\\d+|^4\\.[4-9]|^4\\.3\\.[3-9]' $version
        set -a -- FZF_DEFAULT_COMMAND "--color=always"
    end

    set -lx -- FZF_DEFAULT_OPTS (__fzf_defaults '' \
    '--with-nth=2.. --nth=2..,.. --scheme=history --multi --no-multi-line' \
    '--no-wrap --wrap-sign="\t\t\t↳ " --preview-wrap-sign="↳ " --freeze-left=1' \
    '--bind="alt-enter:become(set -g fzf_temp {+sf3..}; string join0 -- (string split0 -- <$fzf_temp | fish_indent -i); unlink $fzf_temp &>/dev/null)"' \
    '--bind="alt-t:change-with-nth(1,3..|3..|2..)"' \
    "--bind='shift-delete:execute-silent(eval builtin history delete -Ce -- (string escape -n -- (string split0 -- <{+sf3..})))+reload($FZF_DEFAULT_COMMAND)'" \
    "--bind=ctrl-r:toggle-sort,alt-r:toggle-raw --highlight-line $FZF_CTRL_R_OPTS" \
    '--accept-nth=3.. --delimiter="\t" --tabstop=4 --ansi --read0 --print0 --with-shell='$(string escape -n -- "$fzf_shell"))

    # Add dynamic preview options if preview command isn't already set by user
    if string match -qvr -- '--preview[= ]' "$FZF_DEFAULT_OPTS"
        # Prepend the options to allow user overrides
        set -p -- FZF_DEFAULT_OPTS \
            '--bind="focus,multi,resize:bg-transform:if test \\"$FZF_COLUMNS\\" -gt 100 -a \\\\( \\"$FZF_SELECT_COUNT\\" -gt 0 -o \\\\( -z \\"$FZF_WRAP\\" -a (string join0 -- <{f3..} | string length) -gt (math $FZF_COLUMNS - (switch $FZF_WITH_NTH; case 2..; echo 13; case 1,3..; echo 25; case 3..; echo 1; end)) \\\\) -o (string split0 -- <{sf3..} | fish_indent | count) -gt 1 \\\\); echo show-preview; else; echo hide-preview; end"' \
            '--preview="test \\"$FZF_SELECT_COUNT\\" -gt 0; and string split0 -- <{+sf3..} | fish_indent (string match -q -- 3.\\\\* $version; or echo -- --only-indent) --ansi; and echo -n \\\\n; string collect -- \\\\#\\\\ {1} (string split0 -- <{sf3..}) | fish_indent --ansi"' \
            '--preview-window="right,50%,wrap-word,follow,info,hidden"'
    end

    set -lx FZF_DEFAULT_OPTS_FILE

    # Merge history from other sessions before searching
    test -z "$fish_private_mode"; and builtin history merge

    set -l finder "_fzf_exec $(__fzfcmd) --query=$fzf_query"
    if test "$argv[1]" = --first
        set finder "_fzf_select fzf-history-first-widget $fzf_query"
    end
    set -l result $(eval $FZF_DEFAULT_COMMAND \| "$finder" | string split0)
    set -q __fzf_error[1]; and return 1
    if set -q result[1]
        if test "$total_lines" -eq 1
            commandline -- $result
        else
            set -l a (math $current_line - 1)
            set -l b (math $current_line + 1)
            if test "$a" -eq 0
                commandline -- $result
            else
                commandline -- $command_line[1..$a] $result
            end
            commandline -a -- '' $command_line[$b..-1]
        end
    end

    commandline -f repaint
    set -q result[1]
end

function fzf_complete -w fzf -d 'fzf command completion and wildcard expansion search'
    # Restore the default shift-tab behavior on tab completions
    if commandline --paging-mode
        commandline -f complete-and-search
        return
    end

    # Remove any trailing unescaped backslash from token and update command line
    set -l -- token (string replace -r -- '(?<!\\\\)(?:\\\\\\\\)*\\K\\\\$' '' (commandline -t | string collect) | string collect)
    commandline -rt -- $token

    # Remove any line breaks from token
    set -- token (string replace -ra -- '\\\\\\n' '' $token | string collect)

    # regex: Match token with unescaped/unquoted glob character
    set -l -- r_glob '^(?:[^\'"\\\\*]|\\\\[\\S\\s]|\'(?:\\\\[\\S\\s]|[^\'\\\\])*\'|"(?:\\\\[\\S\\s]|[^"\\\\])*")*\\*[\\S\\s]*$'

    # regex: Match any unbalanced quote character
    set -l -- r_quote '^(?>(?:\\\\[\\s\\S]|"(?:[^"\\\\]|\\\\[\\s\\S])*"|\'(?:[^\'\\\\]|\\\\[\\s\\S])*\'|[^\'"\\\\]+)*)\\K[\'"]'

    # The expansion pattern is the token with any open quote closed, or is empty.
    set -l -- glob_pattern (string match -r -- $r_glob $token | string collect)(string match -r -- $r_quote $token | string collect -a)

    set -l -- cl_tokenize_opt --tokens-expanded
    string match -q -- '3.*' $version
    and set -- cl_tokenize_opt --tokenize

    # Set command line tokens without any leading variable definitions or launcher
    # commands (including their options, but not any option arguments).
    set -l -- r_cmd '^(?:(?:builtin|command|doas|env|sudo|\\w+=\\S*|-\\S+)\\s+)*\\K[\\s\\S]+'
    set -l -- cmd (commandline $cl_tokenize_opt --input=(commandline -pc | string match -r $r_cmd))
    test -z "$token"
    and set -a -- cmd ''

    # Set fzf options
    test -z "$FZF_TMUX_HEIGHT"
    and set -l -- FZF_TMUX_HEIGHT 40%

    set -lax -- FZF_DEFAULT_OPTS \
        "--height=$FZF_TMUX_HEIGHT --min-height=20+ --bind=ctrl-z:ignore" \
        (test -r "$FZF_DEFAULT_OPTS_FILE"; and string join -- ' ' <$FZF_DEFAULT_OPTS_FILE) \
        $FZF_DEFAULT_OPTS '--bind=alt-r:toggle-raw --multi --wrap=word --reverse' \
        (if test -n "$glob_pattern"; string collect -- $FZF_EXPANSION_OPTS; else;
      string collect -- $FZF_COMPLETION_OPTS; end; string escape -n -- $argv) \
        --with-shell=(status fish-path)\\ -c

    set -lx FZF_DEFAULT_OPTS_FILE

    set -l -- fzf_cmd _fzf_exec fzf
    test "$FZF_TMUX" = 1
    and set -- fzf_cmd _fzf_exec fzf-tmux $FZF_TMUX_OPTS -d$FZF_TMUX_HEIGHT --

    set -l result

    # Get the completion list from stdin when it's not a tty
    if not isatty stdin
        set -l -- custom_post_func _fzf_post_complete_$cmd[1]
        functions -q $custom_post_func
        or set -- custom_post_func _fzf_complete_$cmd[1]_post

        if functions -q $custom_post_func
            $fzf_cmd | $custom_post_func $cmd | while read -l r
                set -a -- result $r
            end
        else if string match -q -- '*--print0*' "$FZF_DEFAULT_OPTS"
            $fzf_cmd | while read -lz r
                set -a -- result $r
            end
        else
            $fzf_cmd | while read -l r
                set -a -- result $r
            end
        end

        # Wildcard expansion
    else if test -n "$glob_pattern"
        # Set the command to be run by fzf, so there is a visual indicator and an
        # easy way to abort on long recursive searches.
        set -lx -- FZF_DEFAULT_COMMAND "for i in $glob_pattern;" \
            'test -d "$i"; and string match -qv -- "*/" $i; and set -- i $i/;' \
            'string join0 -- $i; end'

        set -- result (string escape -n -- ($fzf_cmd --read0 --print0 --scheme=path --no-multi-line | string split0))

        # Command completion
    else
        # Call custom function if defined
        set -l -- custom_func _fzf_complete_$cmd[1]
        if functions -q $custom_func; and not set -q __fzf_no_custom_complete
            set -lx __fzf_no_custom_complete
            $custom_func $cmd
            return
        end

        # Workaround for complete not having newlines in results
        if string match -qr -- '\\n' $token
            set -- token (string replace -ra -- '(?<!\\\\)(?:\\\\\\\\)*\\K\\\\\$' '\\\\\\\\\$' $token | string collect)
            set -- token (string unescape -- $token | string collect)
            set -- token (string replace -ra -- '\\n' '\\\\n' $token | string collect)
        end

        set -l -- prefix_tokens $(string escape -n -- $(commandline -pc $cl_tokenize_opt))
        set -l -- list $(complete -C --escape -- "$(string join ' ' -- $prefix_tokens "$token")")
        if test -n "$list"
            # Get the initial tabstop value
            if set -l -- tabstop (string match -rga -- '--tabstop[= ](?:0*)([1-9]\\d+|[4-9])' "$FZF_DEFAULT_OPTS")[-1]
                set -- tabstop (math $tabstop - 4)
            else
                set -- tabstop 4
            end

            # Determine the tabstop length for description alignment
            set -l -- max_columns (math $COLUMNS - 40)
            for len in (string match -r -- '^[^\\t]*(?=\\t)' $list[1..500] | string length -V)
                test "$len" -gt "$tabstop" -a "$len" -lt "$max_columns"
                and set -- tabstop $len
            end
            set -- tabstop (math $tabstop + 4)

            set -- result (string collect -- $list | $fzf_cmd --delimiter="\t" --tabstop=$tabstop --wrap-sign=\t"↳ " --accept-nth=1)
        end
    end

    set -q __fzf_error[1]; and return 1
    # Update command line
    if test -n "$result"
        # No extra space after single selection that ends with path separator
        set -l -- tail ' '
        test (count $result) -eq 1
        and string match -q -- '*/' "$result"
        and set -- tail ''

        commandline -rt -- (string join -- ' ' $result)$tail
    end

    commandline -f repaint
    test -n "$result"
end

function _fzf_complete
    set -l fzf_args
    for i in $argv
        string match -q -- -- $i; and break
        set -a -- fzf_args $i
    end
    fzf_complete $fzf_args
end
