set -g fish_color_user --bold
set -g fish_color_host_remote magenta
set -g fish_color_cwd "$(set_color blue)"
set -g fish_color_suffix "$(set_color --bold)"
if set -q SSH_TTY
    set -g fish_suffix_symbol '@'
    set -g fish_color_suffix_symbol "$(set_color --bold magenta)"
    if fish_is_root_user
        set -g fish_suffix_symbol '#'
    end
    function prompt_hostname
        printf '%s' "$hostname"
    end
else
    set -g fish_color_suffix_symbol "$(set_color --bold)"
    if fish_is_root_user
        set -g fish_suffix_symbol '#'
    else
        set -g fish_suffix_symbol '$'
    end
end
set -g normal "$(set_color --reset)"

function fish_prompt
    set -l last_status "$status"
    set -g __git_prompt_active 1
    git_prompt_ensure

    test "$last_status" -ne 0; and \
        set -l prompt_status " =$(set_color --underline --italics yellow)$last_status$normal"

    printf '%s %s%s%s\n' "$(prompt_login)" "$fish_color_cwd$(prompt_dirali)$normal" \
        "$__git_prompt" "$prompt_status"
    printf '%s[%s%s%s]%s ' "$fish_color_suffix" \
        "$normal$fish_color_suffix_symbol" "$fish_suffix_symbol" "$normal$fish_color_suffix" \
        "$normal"
end
set -g fish_prompt_pwd_dir_length 0
function prompt_dirali
    dirali "$PWD" | string split0
end
function fish_title
    set -l ssh
    if set -q SSH_TTY
        set ssh "[$(prompt_hostname | string sub -l 10)] "
    end
    if set -q argv[1]
        printf '%s%s %s' "$ssh" "$(string sub -l 20 -- "$argv[1]")" "$(prompt_dirali)"
    else
        set -l command "$(status current-command | string sub -l 20) "
        if test "$command" = 'fish '
            set command
        end
        printf '%s%s%s' "$ssh" "$command" "$(prompt_dirali)"
    end
end
function fish_mode_prompt
    if not contains -- "$fish_key_bindings" fish_vi_key_bindings fish_hybrid_key_bindings
        return
    end
    set_color --bold
    printf [
    switch $fish_bind_mode
        case default
            set_color blue
            printf N
        case insert
            set_color green
            printf I
        case replace replace_one
            set_color cyan
            printf R
        case visual
            set_color magenta
            printf V
        case operator f F t T
            set_color cyan
            printf N
    end
    set_color --reset --bold
    printf ']'
    set_color --reset
    printf ' '
end
