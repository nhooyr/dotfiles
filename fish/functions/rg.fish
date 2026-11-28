function rg
    command rg -LSn --search-zip --no-heading --hidden -g '!.git' --no-require-git \
        --colors=path:fg:cyan \
        --colors=line:fg:magenta \
        --colors=match:none \
        --colors=match:fg:black \
        --colors=match:bg:11 \
        $argv
end
