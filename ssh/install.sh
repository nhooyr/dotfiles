#!/bin/sh
set -eu

usage() {
	printf 'Usage: %s [-h | --help]\n' "${0##*/}"
	printf '%s\n' 'Links ~/.ssh/config and ~/.ssh/allowed_signers.' \
		'Uses sudo to add an sshd_config override requiring public key authentication.'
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
PATH="$PWD/../bin:$PATH"

dotln ./config ~/.ssh/config
dotln ./allowed_signers ~/.ssh/allowed_signers
mkdir -p ~/.ssh/sockets
chmod 700 ~/.ssh
chmod 600 ./config
sudo cp ./00-sshd-publickey.conf /etc/ssh/sshd_config.d/
