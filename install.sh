#!/bin/sh
set -eu
usage() {
	printf 'Usage: %s\nInstall dotfiles on macOS.\n' "${0##*/}"
}
case "$#:${1-}" in
0:) ;;
1:-h | 1:--help)
	usage
	exit 0
	;;
*)
	usage >&2
	exit 2
	;;
esac
cd -- "$(dirname "$0")"
PATH="$PWD/bin:$PATH"

./brew/install.sh
eval "$(/opt/homebrew/bin/brew shellenv sh)"
git lfs pull

dotln ./bin ~/.local/bin/dotfiles
dotln ./less/lesskey ~/.config/lesskey
dotln ./tmux/tmux.conf ~/.tmux.conf

./ssh/install.sh
./git/install.sh
./fzfp/install.sh
./fish/install.sh
./nvim/install.sh
./codex/install.sh
./vscode/install.sh
./bat/install.sh
./airfoil/install.sh
./term/install.sh

./sudo/touchid.sh

mkdir -p ~/.parallel
touch ~/.parallel/will-cite
