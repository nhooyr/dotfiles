#!/bin/sh
set -eu

case "$#:${1-}" in
0:) cd -- "$(dirname "$0")/.." ;;
1:-h | 1:--help)
	printf 'Usage: %s\nPrint the pinned shfmt directory, downloading it if needed.\n' "${0##*/}"
	exit 0
	;;
*)
	printf 'Usage: %s\n' "${0##*/}" >&2
	exit 2
	;;
esac

version=v3.15.0
platform=$(uname -sm)
case "$platform" in
'Darwin arm64') platform=darwin_arm64 ;;
'Darwin x86_64') platform=darwin_amd64 ;;
'Linux x86_64') platform=linux_amd64 ;;
'Linux aarch64') platform=linux_arm64 ;;
*)
	printf 'shfmt: Unsupported platform %s\n' "$platform" >&2
	exit 1
	;;
esac

asset_suffix="${version}_$platform"
directory="$PWD/.build/shfmt-$asset_suffix"
if [ ! -x "$directory/shfmt" ]; then
	mkdir -p -- "$directory"
	download=$(mktemp "$directory/download.XXXXXXXX")
	trap 'rm -f -- "$download"' 0
	curl --fail --location --silent --show-error --output "$download" \
		"https://github.com/mvdan/sh/releases/download/$version/shfmt_$asset_suffix"
	chmod +x "$download"
	mv -f -- "$download" "$directory/shfmt"
fi
printf '%s\n' "$directory"
