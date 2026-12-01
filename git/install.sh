#!/bin/sh
set -eu
cd -- "$(dirname "$0")"
PATH="$PWD/../bin:$PATH"

dotln ./gitconfig ~/.config/git/config
dotln ./gitignore ~/.config/git/ignore
