function ejall --description "Eject all external drives"
    diskutil list external physical |
        string match -r "^/dev/disk[0-9]+" |
        xargs -n 1 -P 0 diskutil eject
end
