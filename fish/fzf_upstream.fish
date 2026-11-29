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
    string join ' ' -- \
        --bind=ctrl-z:ignore $argv[1] \
        (test -r "$FZF_DEFAULT_OPTS_FILE"; and string join -- ' ' <$FZF_DEFAULT_OPTS_FILE) \
        $FZF_DEFAULT_OPTS $argv[2..]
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
    set -l -- fzf_query "$command_line[$current_line]"
    # Pass the current colors to the preview's fish_indent builtin.
    set -l -- color_init "$(for name in $(set --names | string match -- 'fish_color_*')
        string join ' ' -- set -g -- "$name" $(string escape -- $$name)
    end)"
    set -l -- fzf_shell $(string join ' ' -- $(string escape -- $(status fish-path) -C "$color_init" -c))

    set -l history_command "builtin history -z --color=always --show-time=(set_color $fish_color_comment 2>/dev/null; or set_color normal)\"%F %a %T%t%s%t\"(set_color normal)"

    set -lx -- FZF_DEFAULT_OPTS (__fzf_defaults '' \
    '--nth=2..,.. --scheme=history --multi --no-multi-line' \
    '--no-wrap --wrap-sign="\t\t\t↳ " --preview-wrap-sign="↳ " --freeze-left=1' \
    "--bind='shift-delete:execute-silent(eval builtin history delete -Ce -- (string escape -n -- (string split0 -- <{+sf3..})))+reload($history_command)'" \
    "--bind=ctrl-r:toggle-sort,alt-r:toggle-raw --highlight-line $FZF_CTRL_R_OPTS" \
    '--accept-nth=3.. --delimiter="\t" --tabstop=4 --ansi --read0 --print0 --with-shell='$(string escape -n -- "$fzf_shell"))

    # Add dynamic preview options if preview command isn't already set by user
    if string match -qvr -- '--preview[= ]' "$FZF_DEFAULT_OPTS"
        # Prepend the options to allow user overrides
        set -p -- FZF_DEFAULT_OPTS \
            '--bind="focus,multi,resize:bg-transform:if test \\"$FZF_COLUMNS\\" -gt 100 -a \\\\( \\"$FZF_SELECT_COUNT\\" -gt 0 -o \\\\( -z \\"$FZF_WRAP\\" -a (string join0 -- <{f3..} | string length) -gt (math $FZF_COLUMNS - (switch $FZF_WITH_NTH; case 2..; echo 13; case 1,3..; echo 25; case 3..; echo 1; end)) \\\\) -o (string split0 -- <{sf3..} | fish_indent | count) -gt 1 \\\\); echo show-preview; else; echo hide-preview; end"' \
            '--preview="test \\"$FZF_SELECT_COUNT\\" -gt 0; and string split0 -- <{+sf3..} | fish_indent --only-indent --ansi; and echo -n \\\\n; string collect -- \\\\#\\\\ {1} (string split0 -- <{sf3..}) | fish_indent --ansi"' \
            '--preview-window="right,50%,wrap-word,follow,info,hidden"'
    end

    set -lx FZF_DEFAULT_OPTS_FILE

    # Merge history from other sessions before searching
    test -z "$fish_private_mode"; and builtin history merge

    set -l widget fzf-history-widget
    test "$argv[1]" = --first; and set widget fzf-history-first-widget
    set -l result $(eval "$history_command" | _fzf_select "$widget" "$fzf_query" | string split0)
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

    set -l opts "$FZF_COMPLETION_OPTS"
    test -z "$glob_pattern"; or set opts "$FZF_EXPANSION_OPTS"
    set -lx FZF_DEFAULT_OPTS $(__fzf_defaults '' \
        '--bind=alt-r:toggle-raw --multi --wrap=word --reverse' \
        "$opts --with-shell=$(string escape -- "$(status fish-path) -c")")

    set -lx FZF_DEFAULT_OPTS_FILE
    set -l result

    if test -n "$glob_pattern"
        # Set the command to be run by fzf, so there is a visual indicator and an
        # easy way to abort on long recursive searches.
        set -lx -- FZF_DEFAULT_COMMAND "for i in $glob_pattern;" \
            'test -d "$i"; and string match -qv -- "*/" $i; and set -- i $i/;' \
            'string join0 -- $i; end'

        set result $(string escape -n -- $(_fzf_exec --read0 --print0 --scheme=path --no-multi-line | string split0))

    else
        # Workaround for complete not having newlines in results
        if string match -qr -- '\\n' $token
            set -- token (string replace -ra -- '(?<!\\\\)(?:\\\\\\\\)*\\K\\\\\$' '\\\\\\\\\$' $token | string collect)
            set -- token (string unescape -- $token | string collect)
            set -- token (string replace -ra -- '\\n' '\\\\n' $token | string collect)
        end

        set -l prefix_tokens $(string escape -n -- $(commandline -pc --tokens-expanded))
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

            set result $(string collect -- $list | _fzf_exec --delimiter="\t" --tabstop="$tabstop" --wrap-sign=\t"↳ " --accept-nth=1)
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
