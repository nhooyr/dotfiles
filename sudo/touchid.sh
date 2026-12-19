#!/bin/sh
set -eu
cd -- "$(dirname "$0")"

if [ -f .sudo_pam_tid_installed ]; then
	printf 'dotfiles: sudo: %s: already installed.\n' "${0##*/}" >&2
	exit 0
fi
printf 'dotfiles: sudo: %s: installing.\n' "${0##*/}" >&2

if [ "$(id -u)" -ne 0 ]; then
	exec sudo ./touchid.sh "$@"
fi

if [ ! -f /etc/pam.d/sudo_local ]; then
	cp /etc/pam.d/sudo_local.template /etc/pam.d/sudo_local
fi

perl -pi -e 's/^#(auth\s+sufficient\s+pam_tid\.so)$/$1/' /etc/pam.d/sudo_local
touch .sudo_pam_tid_installed
