function fish_prompt
    set -l last_status "$status"
    set -g __git_prompt_active 1
    git_prompt_ensure
    set -l normal "$(set_color --reset)"
    set -l cwd_color "$(set_color $fish_color_cwd)"
    set -l suffix_color "$(set_color --bold)"
    set -l prompt_color "$(set_color $fish_color_prompt)"
    if test -z "$prompt_color"
        set prompt_color "$(set_color --bold)"
    end

    set -l suffix "$fish_prompt_suffix"
    if test -z "$suffix"
        set suffix '$'
    end
    if fish_is_root_user
        if test "$suffix" != '@'
            set suffix '#'
        end
        set prompt_color "$(set_color --bold red)"
    end

    set -l prompt_status
    if test "$last_status" -ne 0
        set -l prompt_status_color "$(set_color --underline --italics yellow)"
        set prompt_status " =$prompt_status_color$last_status$normal"
    end

    printf '%s %s%s%s\n' "$(prompt_login)" "$cwd_color$(prompt_dirali)$normal" \
        "$__git_prompt" "$prompt_status"
    printf '%s[%s%s%s]%s ' "$suffix_color" "$normal$prompt_color" "$suffix" "$normal$suffix_color" "$normal"
end
set -g fish_prompt_pwd_dir_length 0
function prompt_dirali
    prompt_pwd "$(dirali "$PWD" | string split0)"
end
set -g fish_color_user --bold
if set -q SSH_TTY
    set -g fish_color_user --bold magenta
    set -g fish_color_prompt --bold magenta
    set -g fish_prompt_suffix '@'
end
set -g fish_color_cwd blue
set -g fish_color_host_remote magenta
function prompt_hostname
    if set -q SSH_TTY
        printf '%s' "$hostname"
    else
        string replace -r -- '\..*' '' "$hostname"
    end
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
