#!/bin/sh
set -eu

if ! command -v brew >/dev/null; then
	printf 'dotfiles: brew: %s: installing Homebrew\n' "${0##*/}" >&2
	/bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)"
	eval "$(/opt/homebrew/bin/brew shellenv zsh)"
else
	printf 'dotfiles: brew: %s: skipping Homebrew install.\n' "${0##*/}" >&2
fi

brew install --quiet \
	bat \
	duti \
	fish \
	fish-lsp \
	fzf \
	git \
	git-lfs \
	git-filter-repo \
	neovim \
	ripgrep \
	rust \
	tree-sitter-cli \
	vsce \
	yq \
	perltidy \
	coreutils \
	parallel \
	fd \
	blueutil \
	switchaudio-osx \
	gh \
	go \
	borgbackup \
	gopls \
	gcloud-cli \
	python \
	uv \
	perl \
	openjdk \
	fswatch \
	exiftool \
	gnu-sed \
	grep \
	jq \
	rsync

brew install --quiet \
	airfoil \
	alfred \
	chatgpt \
	discord \
	fastrawviewer \
	google-chrome \
	spotify \
	visual-studio-code \
	slack \
	zoom

npm install -g --ignore-scripts \
	@olrtg/emmet-language-server \
	vscode-langservers-extracted \
	pyright \
	typescript-language-server \
	vim-language-server
