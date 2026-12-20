#!/bin/sh
set -eu

usage() {
	printf 'Usage: aqblu-down.sh\nDisconnect aqblu from Bluetooth.\n'
}

case "${1-}" in
-h | --help)
	usage
	exit 0
	;;
esac
if [ "$#" -gt 0 ]; then
	usage >&2
	exit 2
fi

script=$(realpath "$0")
. "${script%/*}/lib.sh"
exec blueutil --disconnect "$aqblu_id"
