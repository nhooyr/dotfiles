#!/bin/sh
set -eu

if ! command -v brew >/dev/null; then
	printf 'dotfiles: brew: %s: installing Homebrew\n' "${0##*/}" >&2
	/bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)"
	eval "$(/opt/homebrew/bin/brew shellenv sh)"
else
	printf 'dotfiles: brew: %s: skipping Homebrew install.\n' "${0##*/}" >&2
fi

brew install --quiet --formula \
	node \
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
	typescript \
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
	python \
	perl \
	openjdk \
	fswatch \
	exiftool \
	gnu-sed \
	grep \
	jq \
	rsync \
	bfs \
	bun \
	git-credential-oauth \
	imagemagick \
	oath-toolkit \
	pngpaste \
	qrencode \
	tmux \
	yt-dlp \
	ffmpeg \
	awscli \
	fastlane \
	rust-analyzer \
	lua-language-server \
	perlnavigator \
	ruff \
	bash-language-server \
	yaml-language-server \
	hashicorp/tap/terraform \
	terraform-ls \
	shfmt \
	clang-format \
	swift-format \
	ktfmt \
	cpanminus \
	sql-language-server \
	pyright \
	vscode-langservers-extracted

brew install --quiet --cask \
	airfoil \
	alfred \
	chatgpt \
	codex \
	discord \
	fastrawviewer \
	google-chrome \
	spotify \
	visual-studio-code \
	slack \
	zoom \
	android-studio \
	mactex \
	session-manager-plugin \
	gcloud-cli \
	claude \
	signal \
	telegram \
	whatsapp

npm install --silent -g --ignore-scripts \
	@olrtg/emmet-language-server \
	vim-language-server
